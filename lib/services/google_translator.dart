import 'dart:convert';
import 'package:http/http.dart' as http;
import '../core/logger.dart';
import '../models/bilinguax_config.dart';
import 'translator.dart';

/// Google Translate client targeting the selected [TargetLanguage]
/// (`zh-CN`, `zh-TW`, `ja`, `ko`, `es`, `fr`, `de`, `pt`, `ar`, or `hi`).
/// Combines multiple segments with a rare Unicode delimiter to cut API calls,
/// falling back to individual requests only if a response splits unevenly.
class GoogleTranslator implements TranslatorService {
  static const String _batchDelimiter = '\n\n⸻\n\n';
  static final RegExp _splitPattern = RegExp(r'\s*⸻\s*');
  static final RegExp _blankLinePattern = RegExp(r'\n[ \t\u00a0]*\n+');

  @override
  TranslateProvider get provider => TranslateProvider.google;

  @override
  Future<String> translate(
    String text, {
    TargetLanguage target = TargetLanguage.zhCN,
  }) async {
    final watch = Stopwatch()..start();
    final response = text.length > 1800
        ? await (() {
            BilinguaXLogger.info(
              'google',
              'POST translate_a/single [${target.id}] (${text.length} chars): "${BilinguaXLogger.snippet(text)}"',
            );
            return http
                .post(
                  Uri.https('translate.googleapis.com', '/translate_a/single', {
                    'client': 'gtx',
                    'sl': 'auto',
                    'tl': target.id,
                    'dt': 't',
                  }),
                  headers: {'Content-Type': 'application/x-www-form-urlencoded; charset=UTF-8'},
                  body: {'q': text},
                )
                .timeout(const Duration(seconds: 8));
          })()
        : await (() {
            final uri = Uri.https('translate.googleapis.com', '/translate_a/single', {
              'client': 'gtx',
              'sl': 'auto',
              'tl': target.id,
              'dt': 't',
              'q': text,
            });
            BilinguaXLogger.info(
              'google',
              'GET translate_a/single (${text.length} chars): "${BilinguaXLogger.snippet(text)}"',
            );
            return http.get(uri).timeout(const Duration(seconds: 8));
          })();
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

  @override
  Future<List<String>> translateBatch(
    List<String> texts, {
    TargetLanguage target = TargetLanguage.zhCN,
  }) async {
    if (texts.isEmpty) return const <String>[];
    if (texts.length == 1) {
      return [await translate(texts.first, target: target)];
    }

    final joined = texts.join(_batchDelimiter);
    BilinguaXLogger.info(
      'google',
      'BATCH [${target.id}] translating ${texts.length} item(s) in 1 request (${joined.length} chars)',
    );

    final translatedJoined = await translate(joined, target: target);
    final parts = translatedJoined
        .split(_splitPattern)
        .map((part) => part.trim())
        .toList();

    if (parts.length == texts.length && parts.every((part) => part.isNotEmpty)) {
      BilinguaXLogger.info(
        'google',
        'BATCH OK: aligned ${parts.length}/${texts.length} items from 1 API request',
      );
      return parts;
    }

    // If delimiter markers were altered but every input is a single paragraph,
    // reuse preserved blank-line breaks from this same response before falling back.
    final inputsAreSingleParagraph = texts.every((t) => !_blankLinePattern.hasMatch(t));
    if (inputsAreSingleParagraph) {
      final paraParts = translatedJoined
          .replaceAll('⸻', '')
          .replaceAll('\r\n', '\n')
          .replaceAll('\r', '\n')
          .split(_blankLinePattern)
          .map((part) => part.trim())
          .where((part) => part.isNotEmpty)
          .toList();
      if (paraParts.length == texts.length) {
        BilinguaXLogger.info(
          'google',
          'BATCH OK (blank-line fallback): aligned ${paraParts.length}/${texts.length} items from 1 API request',
        );
        return paraParts;
      }
    }

    BilinguaXLogger.warn(
      'google',
      'BATCH delimiter mismatch (got ${parts.length} parts for ${texts.length} inputs); falling back individually',
    );
    final results = <String>[];
    for (final item in texts) {
      results.add(await translate(item, target: target));
    }
    return results;
  }
}
