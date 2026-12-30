import 'dart:convert';

/// Parsed subtitle cue from YouTube timedtext (JSON3 / XML / VTT) or `<track>`.
class YtCaptionCue {
  const YtCaptionCue({
    required this.startTime,
    required this.endTime,
    required this.text,
  });

  final double startTime;
  final double endTime;
  final String text;
}

/// One or more parsed [YtCaptionCue]s corresponding to the currently visible
/// YouTube caption window (single SRT cue or rolling ASR visual lines).
class YtMatchedCues {
  const YtMatchedCues({
    required this.cues,
    required this.indices,
  });

  final List<YtCaptionCue> cues;
  final List<int> indices;
}

final RegExp _wsPattern = RegExp(r'\s+');
final RegExp _xmlTagPattern = RegExp(r'<[^>]+>');
final RegExp _xmlTextNodePattern = RegExp(
  r'<(?:text|p)\b([^>]*)>([\s\S]*?)</(?:text|p)>',
  caseSensitive: false,
);
final RegExp _attrPattern = RegExp(r'([a-zA-Z_:][\w:.-]*)\s*=\s*"([^"]*)"');
final RegExp _numEntityPattern = RegExp(r'&#(\d+);');
final RegExp _hexEntityPattern = RegExp(r'&#x([0-9a-fA-F]+);');
final RegExp _vttTimePattern = RegExp(
  r'^((?:\d{1,2}:)?\d{2}:\d{2}[.,]\d{3})\s*-->\s*((?:\d{1,2}:)?\d{2}:\d{2}[.,]\d{3})',
);

/// Collapses whitespace, trims, and lowercases caption text so timedtext cues
/// and live `.captions-text` DOM snapshots share the same cache key.
String normalizeYouTubeCaptionKey(String raw) {
  return raw.replaceAll(_wsPattern, ' ').trim().toLowerCase();
}

/// Normalizes subtitle display text while preserving single spaces.
String normalizeYouTubeCaptionText(String raw) {
  return raw.replaceAll(_wsPattern, ' ').trim();
}

/// Extracts the active YouTube video ID from watch, shorts, or embed URLs.
String extractYouTubeVideoId(String rawUrl) {
  final uri = Uri.tryParse(rawUrl);
  if (uri == null) return '';

  final v = uri.queryParameters['v'];
  if (v != null && v.trim().isNotEmpty) {
    return v.trim();
  }

  final segments = uri.pathSegments;
  if (segments.length >= 2 &&
      (segments[0] == 'shorts' || segments[0] == 'embed' || segments[0] == 'live')) {
    final id = segments[1].trim();
    if (id.isNotEmpty) return id;
  }

  return '';
}

/// Picks the best (most recent, preferring JSON3) `/api/timedtext` resource URL
/// matching [videoId].
String? pickLatestTimedTextUrl(Iterable<String> resourceUrls, {String videoId = ''}) {
  String? best;
  var bestScore = -1;

  for (final rawUrl in resourceUrls) {
    if (!rawUrl.contains('/api/timedtext')) continue;
    final uri = Uri.tryParse(rawUrl);
    if (uri == null) continue;
    if (!uri.path.contains('/api/timedtext')) continue;

    final urlVideoId = uri.queryParameters['v'] ?? '';
    if (videoId.isNotEmpty && urlVideoId.isNotEmpty && urlVideoId != videoId) {
      continue;
    }

    // Ignore metadata-only probes without a track language or kind.
    final fmt = (uri.queryParameters['fmt'] ?? '').toLowerCase();
    final isJson3 = fmt == 'json3';
    final isVtt = fmt == 'vtt';
    final score = isJson3 ? 3 : (isVtt ? 2 : 1);

    // Prefer higher format fidelity; for equal fidelity, prefer the latest fetch.
    if (score >= bestScore) {
      bestScore = score;
      best = rawUrl;
    }
  }

  return best;
}

String _decodeHtmlEntities(String input) {
  var out = input
      .replaceAll('&nbsp;', ' ')
      .replaceAll('&amp;', '&')
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&quot;', '"')
      .replaceAll('&#39;', "'")
      .replaceAll('&apos;', "'");

  out = out.replaceAllMapped(_numEntityPattern, (m) {
    final code = int.tryParse(m.group(1) ?? '');
    if (code == null || code <= 0 || code > 0x10FFFF) return m.group(0) ?? '';
    return String.fromCharCode(code);
  });

  out = out.replaceAllMapped(_hexEntityPattern, (m) {
    final code = int.tryParse(m.group(1) ?? '', radix: 16);
    if (code == null || code <= 0 || code > 0x10FFFF) return m.group(0) ?? '';
    return String.fromCharCode(code);
  });

  return out;
}

double _parseVttTimestamp(String raw) {
  final normalized = raw.replaceAll(',', '.');
  final parts = normalized.split(':');
  if (parts.length == 3) {
    final h = double.tryParse(parts[0]) ?? 0;
    final m = double.tryParse(parts[1]) ?? 0;
    final s = double.tryParse(parts[2]) ?? 0;
    return h * 3600 + m * 60 + s;
  }
  if (parts.length == 2) {
    final m = double.tryParse(parts[0]) ?? 0;
    final s = double.tryParse(parts[1]) ?? 0;
    return m * 60 + s;
  }
  return 0;
}

List<YtCaptionCue> _parseJson3(String body) {
  final decoded = jsonDecode(body);
  if (decoded is! Map) return const <YtCaptionCue>[];
  final events = decoded['events'];
  if (events is! List) return const <YtCaptionCue>[];

  final cues = <YtCaptionCue>[];
  for (final event in events) {
    if (event is! Map) continue;
    final segs = event['segs'];
    if (segs is! List || segs.isEmpty) continue;

    final buf = StringBuffer();
    for (final seg in segs) {
      if (seg is Map && seg['utf8'] is String) {
        buf.write(seg['utf8'] as String);
      }
    }

    final text = normalizeYouTubeCaptionText(buf.toString());
    if (text.isEmpty) continue;

    final startMs = (event['tStartMs'] is num) ? (event['tStartMs'] as num).toDouble() : 0.0;
    final durMs = (event['dDurationMs'] is num) ? (event['dDurationMs'] as num).toDouble() : 2500.0;
    final startSec = startMs / 1000.0;
    final endSec = (startMs + (durMs > 0 ? durMs : 2500.0)) / 1000.0;

    // Avoid duplicating identical consecutive rollup events.
    if (cues.isNotEmpty && cues.last.text == text && (startSec - cues.last.startTime).abs() < 0.25) {
      continue;
    }
    cues.add(YtCaptionCue(startTime: startSec, endTime: endSec, text: text));
  }
  return cues;
}

List<YtCaptionCue> _parseXml(String body) {
  final cues = <YtCaptionCue>[];
  for (final match in _xmlTextNodePattern.allMatches(body)) {
    final attrsRaw = match.group(1) ?? '';
    final innerRaw = match.group(2) ?? '';
    final attrs = <String, String>{};
    for (final a in _attrPattern.allMatches(attrsRaw)) {
      final k = a.group(1);
      final v = a.group(2);
      if (k != null && v != null) attrs[k] = v;
    }

    final stripped = _decodeHtmlEntities(innerRaw.replaceAll(_xmlTagPattern, ' '));
    final text = normalizeYouTubeCaptionText(stripped);
    if (text.isEmpty) continue;

    double startSec = 0;
    double durSec = 2.5;
    if (attrs.containsKey('t')) {
      startSec = (double.tryParse(attrs['t']!) ?? 0) / 1000.0;
      if (attrs.containsKey('d')) {
        durSec = (double.tryParse(attrs['d']!) ?? 2500) / 1000.0;
      }
    } else {
      startSec = double.tryParse(attrs['start'] ?? '') ?? 0;
      durSec = double.tryParse(attrs['dur'] ?? '') ?? 2.5;
    }

    cues.add(
      YtCaptionCue(
        startTime: startSec,
        endTime: startSec + (durSec > 0 ? durSec : 2.5),
        text: text,
      ),
    );
  }
  return cues;
}

List<YtCaptionCue> _parseVtt(String body) {
  final lines = body.replaceAll('\r\n', '\n').replaceAll('\r', '\n').split('\n');
  final cues = <YtCaptionCue>[];
  var i = 0;

  while (i < lines.length) {
    final timeMatch = _vttTimePattern.firstMatch(lines[i].trim());
    if (timeMatch == null) {
      i += 1;
      continue;
    }

    final startSec = _parseVttTimestamp(timeMatch.group(1) ?? '0');
    final endSec = _parseVttTimestamp(timeMatch.group(2) ?? '0');
    i += 1;

    final buf = StringBuffer();
    while (i < lines.length && lines[i].trim().isNotEmpty) {
      if (buf.isNotEmpty) buf.write(' ');
      buf.write(lines[i].trim());
      i += 1;
    }

    final text = normalizeYouTubeCaptionText(
      _decodeHtmlEntities(buf.toString().replaceAll(_xmlTagPattern, '')),
    );
    if (text.isNotEmpty) {
      cues.add(YtCaptionCue(startTime: startSec, endTime: endSec, text: text));
    }
  }
  return cues;
}

/// Auto-detects and parses YouTube timedtext JSON3, XML (`srv1`/`srv3`), or WebVTT payloads.
List<YtCaptionCue> parseYouTubeTimedText(String rawBody) {
  final trimmed = rawBody.trimLeft();
  if (trimmed.isEmpty) return const <YtCaptionCue>[];

  try {
    if (trimmed.startsWith('{')) {
      return _parseJson3(trimmed);
    }
    if (trimmed.startsWith('<')) {
      return _parseXml(trimmed);
    }
    if (trimmed.startsWith('WEBVTT') || _vttTimePattern.hasMatch(trimmed)) {
      return _parseVtt(trimmed);
    }
  } catch (_) {
    // Gracefully fall back to live DOM translation when caption format is unexpected.
  }
  return const <YtCaptionCue>[];
}

bool _isWordPrefix(String fullNorm, String partialNorm) {
  if (partialNorm.isEmpty || fullNorm.length < partialNorm.length) return false;
  if (fullNorm == partialNorm) return true;
  if (!fullNorm.startsWith(partialNorm)) return false;
  final next = fullNorm.codeUnitAt(partialNorm.length);
  final prev = partialNorm.codeUnitAt(partialNorm.length - 1);
  if (next > 0x7F || prev > 0x7F) return true;
  return next == 0x20 ||
      next == 0x2C ||
      next == 0x2E ||
      next == 0x21 ||
      next == 0x3F ||
      next == 0x3B ||
      next == 0x3A ||
      next == 0x27 ||
      next == 0x2D;
}

/// Finds the best starting cue index in [cues] for lookahead prefetching at
/// [currentTime]. Unlike a naive `endTime >= currentTime` scan, this handles
/// overlapping ASR rollup durations (`dDurationMs` of 5–6s) without getting
/// pinned behind playback.
int findYouTubeActiveCueIndex(
  List<YtCaptionCue> cues,
  double currentTime, {
  String? currentText,
}) {
  if (cues.isEmpty) return -1;

  if (currentTime >= 0) {
    var latestActive = -1;
    for (var i = 0; i < cues.length; i++) {
      final cue = cues[i];
      if (cue.startTime <= currentTime + 0.15 && cue.endTime >= currentTime - 0.15) {
        latestActive = i;
      }
    }
    if (latestActive >= 0) {
      if (latestActive > 0 && cues[latestActive - 1].endTime >= currentTime - 0.15) {
        return latestActive - 1;
      }
      return latestActive;
    }

    for (var i = 0; i < cues.length; i++) {
      if (cues[i].endTime >= currentTime) {
        return i;
      }
    }
  }

  final normCurrent =
      currentText != null ? normalizeYouTubeCaptionKey(currentText) : '';
  if (normCurrent.isNotEmpty) {
    for (var i = 0; i < cues.length; i++) {
      final normCue = normalizeYouTubeCaptionKey(cues[i].text);
      if (normCue == normCurrent ||
          _isWordPrefix(normCue, normCurrent) ||
          (normCue.length >= 6 && normCurrent.contains(normCue)) ||
          (normCurrent.length >= 6 && normCue.contains(normCurrent))) {
        return i;
      }
    }
  }

  return -1;
}

int _pickBestCueIndex(
  List<int> matches,
  List<YtCaptionCue> cues,
  double currentTime, {
  int? preferIndex,
}) {
  if (matches.length == 1) return matches.first;
  if (preferIndex != null && matches.contains(preferIndex)) {
    return preferIndex;
  }
  if (currentTime < 0) return matches.first;

  var bestIdx = matches.first;
  var bestScore = double.infinity;
  for (final idx in matches) {
    final cue = cues[idx];
    final active = cue.startTime - 1.5 <= currentTime && currentTime <= cue.endTime + 1.5;
    final dist = (cue.startTime - currentTime).abs();
    final score = active ? dist : dist + 1000.0;
    if (score < bestScore) {
      bestScore = score;
      bestIdx = idx;
    }
  }
  return bestIdx;
}

/// Resolves the live DOM caption window ([visualLines] / [fullText]) back to
/// canonical prefetched [YtCaptionCue]s so both standard SRT captions and
/// word-by-word rolling ASR captions hit the prefetch cache immediately.
YtMatchedCues? matchYouTubeCaptionCues(
  List<YtCaptionCue> cues, {
  required List<String> visualLines,
  required String fullText,
  double currentTime = -1.0,
  int maxRollupLines = 2,
}) {
  if (cues.isEmpty) return null;

  final normFull = normalizeYouTubeCaptionKey(fullText);
  if (normFull.isEmpty) return null;

  final candidates = <int>[];
  if (currentTime >= 0) {
    for (var i = 0; i < cues.length; i++) {
      final cue = cues[i];
      if (cue.startTime <= currentTime + 5.0 && cue.endTime >= currentTime - 8.0) {
        candidates.add(i);
      }
    }
  }
  if (candidates.isEmpty) {
    for (var i = 0; i < cues.length; i++) {
      candidates.add(i);
    }
  }

  final normByIdx = <int, String>{
    for (final i in candidates) i: normalizeYouTubeCaptionKey(cues[i].text),
  };

  // 1. Exact full-text match against a single cue (covers all standard SRTs
  //    and single-line complete ASR cues).
  final exactFull = <int>[];
  for (final i in candidates) {
    if (normByIdx[i] == normFull) exactFull.add(i);
  }
  if (exactFull.isNotEmpty) {
    final chosen = _pickBestCueIndex(exactFull, cues, currentTime);
    return YtMatchedCues(cues: <YtCaptionCue>[cues[chosen]], indices: <int>[chosen]);
  }

  // 2. Single-cue word-boundary prefix match (covers actively typing first ASR
  //    line or a single wrapped cue that is still streaming words).
  final prefixFull = <int>[];
  for (final i in candidates) {
    final cue = cues[i];
    if (currentTime >= 0 &&
        !(cue.startTime - 2.0 <= currentTime && currentTime <= cue.endTime + 2.0)) {
      continue;
    }
    if (_isWordPrefix(normByIdx[i]!, normFull)) {
      prefixFull.add(i);
    }
  }
  if (prefixFull.isNotEmpty) {
    final chosen = _pickBestCueIndex(prefixFull, cues, currentTime);
    return YtMatchedCues(cues: <YtCaptionCue>[cues[chosen]], indices: <int>[chosen]);
  }

  // 3. Multi-line rollup match: align each `.caption-visual-line` chronologically
  //    to its canonical JSON3 cue (allowing the last streaming line to be a
  //    prefix, and allowing wrapped adjacent lines to merge back into one cue).
  final normLines = <String>[];
  for (final line in visualLines) {
    final norm = normalizeYouTubeCaptionKey(line);
    if (norm.isNotEmpty) normLines.add(norm);
  }
  if (normLines.length < 2) return null;

  final matchedIndices = <int>[];
  var minIdx = 0;
  var li = 0;

  while (li < normLines.length) {
    final preferNext = matchedIndices.isNotEmpty ? matchedIndices.last + 1 : null;

    // Check if two adjacent visual lines are a single wrapped cue.
    if (li + 1 < normLines.length) {
      final merged = '${normLines[li]} ${normLines[li + 1]}';
      final isTailPair = li + 1 == normLines.length - 1;
      final pairExact = <int>[];
      final pairPrefix = <int>[];
      for (final i in candidates) {
        if (i < minIdx) continue;
        final nc = normByIdx[i]!;
        if (nc == merged) {
          pairExact.add(i);
        } else if (isTailPair && _isWordPrefix(nc, merged)) {
          pairPrefix.add(i);
        }
      }
      final pairMatches = pairExact.isNotEmpty ? pairExact : pairPrefix;
      if (pairMatches.isNotEmpty) {
        final chosen = _pickBestCueIndex(
          pairMatches,
          cues,
          currentTime,
          preferIndex: preferNext,
        );
        matchedIndices.add(chosen);
        minIdx = chosen + 1;
        li += 2;
        continue;
      }
    }

    final lineNorm = normLines[li];
    final isLastLine = li == normLines.length - 1;
    final exactMatches = <int>[];
    final prefixMatches = <int>[];

    for (final i in candidates) {
      if (i < minIdx) continue;
      final nc = normByIdx[i]!;
      if (nc == lineNorm) {
        exactMatches.add(i);
      } else if (isLastLine && _isWordPrefix(nc, lineNorm)) {
        final cue = cues[i];
        if (currentTime < 0 ||
            (cue.startTime - 2.0 <= currentTime && currentTime <= cue.endTime + 2.0)) {
          prefixMatches.add(i);
        }
      }
    }

    final chosenList = exactMatches.isNotEmpty ? exactMatches : prefixMatches;
    if (chosenList.isEmpty) {
      return null;
    }

    final chosen = _pickBestCueIndex(
      chosenList,
      cues,
      currentTime,
      preferIndex: preferNext,
    );
    matchedIndices.add(chosen);
    minIdx = chosen + 1;
    li += 1;
  }

  if (matchedIndices.isEmpty) return null;

  // During YouTube's brief 3-line rollup scroll-out transition, keep the latest
  // `maxRollupLines` (2) cues so the translated overlay transitions smoothly
  // without jumping to 3 lines and collapsing back.
  final effectiveIndices = matchedIndices.length > maxRollupLines
      ? matchedIndices.sublist(matchedIndices.length - maxRollupLines)
      : matchedIndices;

  return YtMatchedCues(
    cues: <YtCaptionCue>[for (final i in effectiveIndices) cues[i]],
    indices: effectiveIndices,
  );
}
