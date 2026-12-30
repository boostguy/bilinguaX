import 'dart:convert';
import 'package:http/http.dart' as http;
import '../core/logger.dart';
import '../models/bilinguax_config.dart';
import 'translator.dart';

/// Google Translate client targeting the selected [TargetLanguage]
/// (`en`, `zh-CN`, `zh-TW`, `ja`, `ko`, `es`, `fr`, `de`, `pt`, `ar`, or `hi`).
/// Combines multiple segments with a rare Unicode delimiter to cut API calls,
/// falling back with bounded concurrency only if a response splits unevenly.
class GoogleTranslator implements TranslatorService {
  static const String _batchDelimiter = '\n\n⸻\n\n';
  static const int _fallbackConcurrency = 3;
  static const Duration _timeout = Duration(seconds: 8);
  static final RegExp _splitPattern = RegExp(r'\s*⸻\s*');
  static final RegExp _blankLinePattern = RegExp(r'\n[ \t\u00a0]*\n+');

  @override
  TranslateProvider get provider => TranslateProvider.google;

  Future<http.Response> _sendRequest(
    String text, {
    required String sourceLang,
    required TargetLanguage target,
  }) {
    if (text.length > 1800) {
      BilinguaXLogger.info(
        'google',
        'POST translate_a/single [$sourceLang->${target.id}] (${text.length} chars): '
            '"${BilinguaXLogger.snippet(text)}"',
      );
      return http
          .post(
            Uri.https('translate.googleapis.com', '/translate_a/single', {
              'client': 'gtx',
              'sl': sourceLang,
              'tl': target.id,
              'dt': 't',
            }),
            headers: {
              'Content-Type': 'application/x-www-form-urlencoded; charset=UTF-8',
            },
            body: {'q': text},
          )
          .timeout(_timeout);
    }

    final uri = Uri.https('translate.googleapis.com', '/translate_a/single', {
      'client': 'gtx',
      'sl': sourceLang,
      'tl': target.id,
      'dt': 't',
      'q': text,
    });
    BilinguaXLogger.info(
      'google',
      'GET translate_a/single [$sourceLang->${target.id}] (${text.length} chars): '
          '"${BilinguaXLogger.snippet(text)}"',
    );
    return http.get(uri).timeout(_timeout);
  }

  @override
  Future<String> translate(
    String text, {
    TargetLanguage target = TargetLanguage.zhCN,
    String? sourceLang,
  }) async {
    final sl = (sourceLang != null && sourceLang.isNotEmpty)
        ? sourceLang
        : detectGoogleSourceLang(text);
    final watch = Stopwatch()..start();
    final response = await _sendRequest(text, sourceLang: sl, target: target);
    watch.stop();

    BilinguaXLogger.info(
      'google',
      'HTTP ${response.statusCode} in ${watch.elapsedMilliseconds}ms (${response.body.length} bytes)',
    );

    if (response.statusCode != 200) {
      throw StateError('Google Translate returned HTTP ${response.statusCode}');
    }

    final decoded = jsonDecode(response.body);
    if (decoded is! List || decoded.isEmpty || decoded[0] is! List) {
      throw const FormatException('Unexpected Google Translate JSON shape');
    }

    final buffer = StringBuffer();
    for (final segment in decoded[0] as List) {
      if (segment is List && segment.isNotEmpty && segment[0] is String) {
        buffer.write(segment[0] as String);
      }
    }

    final result = buffer.toString().trim();
    if (result.isEmpty) {
      throw const FormatException('Google Translate returned empty text');
    }
    BilinguaXLogger.info('google', 'Result: "${BilinguaXLogger.snippet(result)}"');
    return result;
  }

  Future<List<String>> _translateIndividually(
    List<String> texts, {
    required TargetLanguage target,
    required String sourceLang,
  }) async {
    final resolved = List<String>.filled(texts.length, '');
    for (var start = 0; start < texts.length; start += _fallbackConcurrency) {
      final end = (start + _fallbackConcurrency).clamp(0, texts.length);
      final futures = <Future<void>>[];
      for (var i = start; i < end; i++) {
        final index = i;
        futures.add(
          translate(texts[index], target: target, sourceLang: sourceLang).then((val) {
            resolved[index] = val;
          }),
        );
      }
      await Future.wait(futures);
    }
    return resolved;
  }

  Future<List<String>> _translateSingleScriptBatch(
    List<String> texts, {
    required TargetLanguage target,
    required String sourceLang,
  }) async {
    if (texts.isEmpty) return const <String>[];
    if (texts.length == 1) {
      return [await translate(texts.first, target: target, sourceLang: sourceLang)];
    }

    final joined = texts.join(_batchDelimiter);
    BilinguaXLogger.info(
      'google',
      'BATCH [$sourceLang->${target.id}] translating ${texts.length} item(s) in 1 request (${joined.length} chars)',
    );

    final translatedJoined = await translate(
      joined,
      target: target,
      sourceLang: sourceLang,
    );
    final parts = translatedJoined
        .split(_splitPattern)
        .map((part) => part.trim())
        .toList();

    List<String> resolved;
    if (parts.length == texts.length && parts.every((part) => part.isNotEmpty)) {
      BilinguaXLogger.info(
        'google',
        'BATCH OK: aligned ${parts.length}/${texts.length} items from 1 API request',
      );
      resolved = parts;
    } else {
      final inputsAreSingleParagraph = texts.every((t) => !_blankLinePattern.hasMatch(t));
      final paraParts = inputsAreSingleParagraph
          ? translatedJoined
              .replaceAll('⸻', '')
              .replaceAll('\r\n', '\n')
              .replaceAll('\r', '\n')
              .split(_blankLinePattern)
              .map((part) => part.trim())
              .where((part) => part.isNotEmpty)
              .toList()
          : const <String>[];

      if (inputsAreSingleParagraph && paraParts.length == texts.length) {
        BilinguaXLogger.info(
          'google',
          'BATCH OK (blank-line fallback): aligned ${paraParts.length}/${texts.length} items from 1 API request',
        );
        resolved = paraParts;
      } else {
        BilinguaXLogger.warn(
          'google',
          'BATCH delimiter mismatch (got ${parts.length} parts for ${texts.length} inputs); falling back with bounded concurrency',
        );
        return _translateIndividually(texts, target: target, sourceLang: sourceLang);
      }
    }

    // Retry any individual item echoed back untranslated in a foreign script.
    for (var i = 0; i < texts.length; i++) {
      if (isUntranslatedEcho(texts[i], resolved[i], target)) {
        final retrySl = detectGoogleSourceLang(texts[i]);
        BilinguaXLogger.warn(
          'google',
          'BATCH item $i echoed source unchanged; retrying individually [$retrySl->${target.id}]',
        );
        resolved[i] = await translate(texts[i], target: target, sourceLang: retrySl);
      }
    }
    return resolved;
  }

  @override
  Future<List<String>> translateBatch(
    List<String> texts, {
    TargetLanguage target = TargetLanguage.zhCN,
  }) async {
    if (texts.isEmpty) return const <String>[];
    if (texts.length == 1) {
      return [await translate(texts.first, target: target)];
    }

    // Partition by dominant script so Chinese/Korean/Japanese/English items
    // on mixed timelines never poison Google's single-string language detection.
    final buckets = <String, List<int>>{};
    for (var i = 0; i < texts.length; i++) {
      final bucket = classifyScriptBucket(texts[i]);
      buckets.putIfAbsent(bucket, () => <int>[]).add(i);
    }

    final results = List<String>.filled(texts.length, '');
    for (final entry in buckets.entries) {
      final indices = entry.value;
      final groupTexts = [for (final idx in indices) texts[idx]];
      final sl = (entry.key == 'ko' || entry.key == 'ja' || entry.key == 'th')
          ? entry.key
          : 'auto';
      final groupResults = await _translateSingleScriptBatch(
        groupTexts,
        target: target,
        sourceLang: sl,
      );
      for (var i = 0; i < indices.length; i++) {
        results[indices[i]] = groupResults[i];
      }
    }
    return results;
  }
}
