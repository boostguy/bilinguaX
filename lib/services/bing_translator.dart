import 'dart:convert';
import 'package:http/http.dart' as http;
import '../core/logger.dart';
import '../models/bilinguax_config.dart';
import 'translator.dart';

/// Bing / Microsoft Translator client targeting the selected [TargetLanguage]
/// (`en`, `zh-Hans`, `zh-Hant`, `ja`, `ko`, `es`, `fr`, `de`, `pt`, `ar`, or `hi`).
/// Uses Edge's token-free `translatetext` endpoint to translate multiple texts per request.
class BingTranslator implements TranslatorService {
  @override
  TranslateProvider get provider => TranslateProvider.bing;

  @override
  Future<String> translate(
    String text, {
    TargetLanguage target = TargetLanguage.zhCN,
  }) async {
    final batch = await translateBatch([text], target: target);
    return batch.first;
  }

  @override
  Future<List<String>> translateBatch(
    List<String> texts, {
    TargetLanguage target = TargetLanguage.zhCN,
  }) async {
    if (texts.isEmpty) return const <String>[];

    final uri = Uri.https(
      'edge.microsoft.com',
      '/translate/translatetext',
      {'to': target.bingCode, 'isEnterpriseClient': 'false'},
    );

    final totalChars = texts.fold<int>(0, (sum, item) => sum + item.length);

    final watch = Stopwatch()..start();
    BilinguaXLogger.info(
      'bing',
      'POST /translate/translatetext [${target.bingCode}] BATCH ${texts.length} item(s) ($totalChars chars)',
    );

    final response = await http
        .post(
          uri,
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode(texts),
        )
        .timeout(const Duration(seconds: 8));
    watch.stop();

    BilinguaXLogger.info(
      'bing',
      'HTTP ${response.statusCode} in ${watch.elapsedMilliseconds}ms (${response.body.length} bytes)',
    );

    if (response.statusCode != 200) {
      throw StateError('Bing Translator returned HTTP ${response.statusCode}');
    }

    final decoded = jsonDecode(response.body);
    if (decoded is! List || decoded.length != texts.length) {
      throw FormatException(
        'Unexpected Bing Translator batch shape (${decoded is List ? decoded.length : -1}/${texts.length})',
      );
    }

    final results = <String>[];
    for (final entry in decoded) {
      if (entry is Map && entry['translations'] is List) {
        final translations = entry['translations'] as List;
        if (translations.isNotEmpty && translations.first is Map) {
          final translated = (translations.first as Map)['text'];
          if (translated is String && translated.trim().isNotEmpty) {
            results.add(translated.trim());
            continue;
          }
        }
      }
      throw const FormatException('Missing translation item in Bing batch response');
    }

    BilinguaXLogger.info(
      'bing',
      'BATCH OK: ${results.length} items returned from 1 API request',
    );
    return results;
  }
}
