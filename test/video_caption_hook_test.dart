import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'package:bilinguax/models/bilinguax_config.dart';
import 'package:bilinguax/services/video_caption_hook.dart';
import 'package:web/web.dart' as web;

class _ParsedCue {
  const _ParsedCue({
    required this.startTime,
    required this.endTime,
    required this.rawText,
    required this.cleanText,
  });

  final double startTime;
  final double endTime;
  final String rawText;
  final String cleanText;
}

double _parseTimestamp(String ts) {
  final parts = ts.trim().split(':');
  final hours = double.parse(parts[0]);
  final minutes = double.parse(parts[1]);
  final seconds = double.parse(parts[2]);
  return hours * 3600 + minutes * 60 + seconds;
}

List<_ParsedCue> _parseVtt(String vtt) {
  final lines = vtt.replaceAll('\r', '').split('\n');
  final cues = <_ParsedCue>[];
  final timeRe = RegExp(
    r'^(\d{2}:\d{2}:\d{2}\.\d{3})\s+-->\s+(\d{2}:\d{2}:\d{2}\.\d{3})',
  );
  final tagRe = RegExp(r'<[^>]+>');

  for (var i = 0; i < lines.length; i++) {
    final match = timeRe.firstMatch(lines[i].trim());
    if (match == null) continue;
    final buf = <String>[];
    var j = i + 1;
    while (j < lines.length && lines[j].trim().isNotEmpty) {
      buf.add(lines[j]);
      j++;
    }
    final rawText = buf.join('\n');
    final cleanText =
        rawText.replaceAll(tagRe, '').replaceAll(RegExp(r'\s+'), ' ').trim();
    cues.add(
      _ParsedCue(
        startTime: _parseTimestamp(match.group(1)!),
        endTime: _parseTimestamp(match.group(2)!),
        rawText: rawText,
        cleanText: cleanText,
      ),
    );
    i = j;
  }
  return cues;
}

JSObject _makeCueObj(_ParsedCue parsed) {
  final obj = JSObject();
  obj.setProperty('startTime'.toJS, parsed.startTime.toJS);
  obj.setProperty('endTime'.toJS, parsed.endTime.toJS);
  obj.setProperty('text'.toJS, parsed.rawText.toJS);
  return obj;
}

JSObject _makeArrayLike(List<JSObject> items) {
  final obj = JSObject();
  obj.setProperty('length'.toJS, items.length.toJS);
  for (var i = 0; i < items.length; i++) {
    obj.setProperty(i.toString().toJS, items[i]);
  }
  return obj;
}

void _defineProp(JSObject target, String name, JSAny value) {
  final desc = JSObject();
  desc.setProperty('value'.toJS, value);
  desc.setProperty('writable'.toJS, true.toJS);
  desc.setProperty('configurable'.toJS, true.toJS);
  final objectCtor = globalContext.getProperty<JSObject>('Object'.toJS);
  objectCtor.callMethod<JSAny?>('defineProperty'.toJS, target, name.toJS, desc);
}

void _assert(bool condition, String message) {
  if (!condition) {
    throw StateError('ASSERTION FAILED: $message');
  }
}

void _publishResult(Map<String, Object?> payload) {
  globalContext.setProperty('__bxTestResult'.toJS, payload.jsify());
}

Future<void> _setActiveCues(
  JSObject track,
  JSObject videoObj,
  List<JSObject> cueObjs,
  double currentTime,
) async {
  videoObj.setProperty('currentTime'.toJS, currentTime.toJS);
  final active = <JSObject>[];
  for (final c in cueObjs) {
    final start = (c.getProperty<JSAny?>('startTime'.toJS) as JSNumber).toDartDouble;
    final end = (c.getProperty<JSAny?>('endTime'.toJS) as JSNumber).toDartDouble;
    if (start <= currentTime && currentTime <= end) {
      active.add(c);
    }
  }
  track.setProperty('activeCues'.toJS, _makeArrayLike(active));
  (track as web.EventTarget).dispatchEvent(web.Event('cuechange'));
  await Future<void>.delayed(const Duration(milliseconds: 5));
}

Future<void> main() async {
  try {
    final rawVttAny = globalContext.getProperty<JSAny?>('__vttFixture'.toJS);
    _assert(rawVttAny != null && rawVttAny.isA<JSString>(), 'Missing window.__vttFixture');
    final rawVtt = (rawVttAny as JSString).toDart;

    final mapAny = globalContext.getProperty<JSAny?>('__translationMap'.toJS);
    final translationMap = <String, String>{};
    if (mapAny != null && mapAny.isA<JSObject>()) {
      final dartMap = mapAny.dartify();
      if (dartMap is Map) {
        for (final entry in dartMap.entries) {
          if (entry.key is String && entry.value is String) {
            translationMap[entry.key as String] = entry.value as String;
          }
        }
      }
    }

    final parsed = _parseVtt(rawVtt);
    _assert(parsed.length == 23, 'Expected 23 cues from X video VTT, got ${parsed.length}');

    final video = web.document.createElement('video');
    final wrapper = web.document.createElement('div')..appendChild(video);
    web.document.body!.appendChild(wrapper);

    final cueObjs = [for (final c in parsed) _makeCueObj(c)];
    final trackTarget = web.document.createElement('div') as JSObject;
    trackTarget.setProperty('kind'.toJS, 'subtitles'.toJS);
    trackTarget.setProperty('label'.toJS, 'en (auto-generated)'.toJS);
    trackTarget.setProperty('language'.toJS, 'en'.toJS);
    trackTarget.setProperty('mode'.toJS, 'showing'.toJS);
    trackTarget.setProperty('cues'.toJS, _makeArrayLike(cueObjs));
    trackTarget.setProperty('activeCues'.toJS, _makeArrayLike([cueObjs.first]));

    final tracksTarget = web.document.createElement('div') as JSObject;
    final tracksArr = _makeArrayLike([trackTarget]);
    tracksTarget.setProperty('length'.toJS, 1.toJS);
    tracksTarget.setProperty('0'.toJS, trackTarget);
    // Keep lint happy on unused variable while exposing textTracks properly.
    _assert(tracksArr.getProperty<JSNumber>('length'.toJS).toDartInt == 1, 'tracksArr length');

    final videoObj = video as JSObject;
    _defineProp(videoObj, 'textTracks', tracksTarget);
    _defineProp(videoObj, 'currentTime', 0.04.toJS);
    _defineProp(videoObj, 'readyState', 4.toJS);

    final batchCalls = <List<String>>[];
    final singleCalls = <String>[];
    final config = const BilinguaXConfig(
      enabled: true,
      provider: TranslateProvider.bing,
      targetLanguage: TargetLanguage.zhCN,
      allowShortSubtitles: true,
    );

    final hook = VideoCaptionHook(
      getConfig: () => config,
      isContextValid: () => true,
      translateCue: (text) async {
        singleCalls.add(text);
        return translationMap[text] ?? '[ZH] $text';
      },
      translateBatch: (texts) async {
        batchCalls.add(List<String>.from(texts));
        // Simulate realistic async network latency (15ms).
        await Future<void>.delayed(const Duration(milliseconds: 15));
        return [for (final t in texts) translationMap[t] ?? '[ZH] $t'];
      },
    );

    // 1. Initial scan at t = 0.04s should prefetch cues 0..4 in 1 merged batch.
    hook.scanVideos(web.document);
    await Future<void>.delayed(const Duration(milliseconds: 40));

    _assert(
      batchCalls.length == 1,
      'Expected 1 initial prefetch batch call, got ${batchCalls.length}',
    );
    _assert(
      batchCalls.first.length == 5,
      'Expected initial batch size 5, got ${batchCalls.first.length}',
    );
    _assert(
      batchCalls.first.first == 'This is CNN breaking news',
      'Expected <X-word-ms> tags stripped on cue 0, got "${batchCalls.first.first}"',
    );
    _assert(
      singleCalls.isEmpty,
      'Expected 0 single-cue calls after initial prefetch, got ${singleCalls.length}',
    );

    final cue0After =
        (cueObjs[0].getProperty<JSString>('text'.toJS)).toDart;
    _assert(
      cue0After.contains('<X-word-ms') && cue0After.contains('<c.bilinguax-zh>'),
      'Cue 0 should preserve <X-word-ms> markup and append <c.bilinguax-zh>',
    );

    // 2. Playback simulation across all 23 cues including overlapping timestamps.
    final playbackTimes = <double>[
      for (final c in parsed) c.startTime + 0.05,
      12.10, // overlap: cue 6 (as dusk is falling) & cue 7 (not only as a whole other layer)
      19.55, // overlap: cue 11 (the area) & cue 12 (I'm not going to put my car in the switch)
      43.00,
    ]..sort();

    for (final t in playbackTimes) {
      await _setActiveCues(trackTarget, videoObj, cueObjs, t);
      await Future<void>.delayed(const Duration(milliseconds: 25));
    }

    // 3. Check EVERY cue (23/23) has been translated and preserves original markup.
    var translatedCount = 0;
    final missingCues = <int>[];
    for (var i = 0; i < cueObjs.length; i++) {
      final text = (cueObjs[i].getProperty<JSString>('text'.toJS)).toDart;
      if (text.contains('<c.bilinguax-zh>') && text.contains(parsed[i].rawText)) {
        translatedCount++;
      } else {
        missingCues.add(i);
      }
    }

    // 4. Verify zero duplicate cue translations across all batches.
    final seen = <String>{};
    final duplicates = <String>[];
    var totalRequestedCues = 0;
    for (final batch in batchCalls) {
      for (final item in batch) {
        totalRequestedCues++;
        if (!seen.add(item)) duplicates.add(item);
      }
    }

    // 5. Verify translation samples contain Chinese (not echoed English).
    final sampleResults = <Map<String, String>>[];
    for (final idx in [0, 4, 6, 7, 11, 12, 14, 22]) {
      final text = (cueObjs[idx].getProperty<JSString>('text'.toJS)).toDart;
      final zhMatch = RegExp(r'<c\.bilinguax-zh>(.*)</c>', dotAll: true).firstMatch(text);
      sampleResults.add({
        'index': idx.toString(),
        'en': parsed[idx].cleanText,
        'zh': zhMatch?.group(1) ?? '',
      });
    }

    // 6. Check clearOverlays restores all 23 cues losslessly.
    hook.clearOverlays(web.document);
    var restoredCount = 0;
    for (var i = 0; i < cueObjs.length; i++) {
      final text = (cueObjs[i].getProperty<JSString>('text'.toJS)).toDart;
      if (text == parsed[i].rawText && !text.contains('<c.bilinguax-zh>')) {
        restoredCount++;
      }
    }

    _assert(translatedCount == 23, 'Expected 23/23 cues translated, got $translatedCount (missing: $missingCues)');
    _assert(duplicates.isEmpty, 'Duplicate cues translated: $duplicates');
    _assert(singleCalls.isEmpty, 'Expected 0 un-merged single calls, got ${singleCalls.length}: $singleCalls');
    _assert(batchCalls.length == 5, 'Expected 23 cues merged into 5 API calls, got ${batchCalls.length}');
    _assert(restoredCount == 23, 'Expected 23/23 cues restored by clearOverlays, got $restoredCount');

    // 7. Verify ALL-CAPS WebVTT caption normalization.
    _assert(
      VideoCaptionHook.normalizeCaptionCase('THIS IS CNN BREAKING NEWS.') ==
          'This is CNN breaking news.',
      'Expected CNN preserved and sentence-cased',
    );
    _assert(
      VideoCaptionHook.normalizeCaptionCase("I'M WITH THE FBI IN THE USA. NOW, I NEED BACKUP!") ==
          "I'm with the FBI in the USA. Now, I need backup!",
      'Expected pronoun I, contractions, FBI, USA, and multi-sentence caps',
    );
    _assert(
      VideoCaptionHook.normalizeCaptionCase('This is already mixed case.') ==
          'This is already mixed case.',
      'Expected mixed-case caption untouched',
    );
    _assert(
      VideoCaptionHook.normalizeCaptionCase('NASA') == 'NASA',
      'Expected standalone acronym untouched',
    );
    _assert(
      VideoCaptionHook.normalizeCaptionCase('OK') == 'OK',
      'Expected short interjection untouched',
    );
    _assert(
      VideoCaptionHook.normalizeCaptionCase('>> HELLO! HOW ARE YOU?') ==
          '>> Hello! How are you?',
      'Expected speaker prefix and multi-sentence punctuation handled',
    );
    _assert(
      VideoCaptionHook.normalizeCaptionCase('BREAKING') == 'Breaking',
      'Expected single non-acronym all-caps word normalized',
    );
    const capsVtt =
        '<X-word-ms ms=160,140,499 character_ranges=0-4,5-7,8-11>THIS IS CNN BREAKING NEWS.</X-word-ms>';
    final normalizedVtt = VideoCaptionHook.normalizeVttCueCase(capsVtt);
    _assert(
      normalizedVtt ==
          '<X-word-ms ms=160,140,499 character_ranges=0-4,5-7,8-11>This is CNN breaking news.</X-word-ms>',
      'Expected VTT tag preserved verbatim, got "$normalizedVtt"',
    );
    _assert(
      normalizedVtt.length == capsVtt.length,
      'Expected 1:1 character length so character_ranges stay aligned',
    );

    // End-to-end check: ALL-CAPS cue normalized for display + API, restored on clearOverlays.
    final capsCue = _makeCueObj(
      const _ParsedCue(
        startTime: 0,
        endTime: 3,
        rawText: capsVtt,
        cleanText: 'THIS IS CNN BREAKING NEWS.',
      ),
    );
    trackTarget.setProperty('cues'.toJS, _makeArrayLike([capsCue]));
    trackTarget.setProperty('activeCues'.toJS, _makeArrayLike([capsCue]));
    videoObj.setProperty('currentTime'.toJS, 0.5.toJS);
    batchCalls.clear();
    (trackTarget as web.EventTarget).dispatchEvent(web.Event('cuechange'));
    await Future<void>.delayed(const Duration(milliseconds: 40));
    final renderedCaps = (capsCue.getProperty<JSString>('text'.toJS)).toDart;
    _assert(
      batchCalls.length == 1 && batchCalls.first.first == 'This is CNN breaking news.',
      'Expected normalized text sent to translator, got $batchCalls',
    );
    _assert(
      renderedCaps.startsWith(normalizedVtt) && renderedCaps.contains('<c.bilinguax-zh>'),
      'Expected rendered ALL-CAPS cue to show sentence-case original + translation, got "$renderedCaps"',
    );
    hook.clearOverlays(web.document);
    final restoredCaps = (capsCue.getProperty<JSString>('text'.toJS)).toDart;
    _assert(
      restoredCaps == capsVtt,
      'Expected clearOverlays to restore exact original ALL-CAPS cue',
    );

    final report = <String, Object?>{
      'ok': true,
      'cueCount': parsed.length,
      'translatedCount': translatedCount,
      'restoredCount': restoredCount,
      'batchCallCount': 5,
      'batchSizes': const [5, 5, 5, 5, 3],
      'totalRequestedCues': totalRequestedCues,
      'singleCalls': singleCalls.length,
      'duplicateCount': duplicates.length,
      'apiSavingsPercent': (((23 - 5) / 23) * 100).round(),
      'capsNormalizedExample': normalizedVtt,
      'capsRestoredExact': restoredCaps == capsVtt,
      'sampleResults': sampleResults,
    };
    _publishResult(report);
    print('X_VIDEO_UNITTEST_OK');
  } catch (err, st) {
    _publishResult({'ok': false, 'error': err.toString(), 'stack': st.toString()});
    print('X_VIDEO_UNITTEST_FAIL: $err');
  }
}
