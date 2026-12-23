import 'dart:convert';
import 'package:http/http.dart' as http;
import '../core/logger.dart';
import '../models/bilinguax_config.dart';
import 'translator.dart';

/// Bing / Microsoft Translator client targeting Traditional (`zh-Hant`) or Simplified (`zh-Hans`) Chinese.
/// Uses Bing's native JSON array endpoint to translate multiple texts per request.
class BingTranslator implements TranslatorService {
  String? _cachedToken;
  DateTime? _tokenExpiry;

  @override
  TranslateProvider get provider => TranslateProvider.bing;

  Future<String> _fetchAuthToken() async {
    final now = DateTime.now();
    if (_cachedToken != null && _tokenExpiry != null && now.isBefore(_tokenExpiry!)) {
      BilinguaXLogger.info('bing', 'Reusing cached Edge auth token');
      return _cachedToken!;
    }

    final watch = Stopwatch()..start();
    final authUri = Uri.parse('https://edge.microsoft.com/translate/auth');
    BilinguaXLogger.info('bing', 'Fetching Edge auth token...');
    final response = await http.get(authUri).timeout(const Duration(seconds: 6));
    watch.stop();

    BilinguaXLogger.info(
      'bing',
      'Auth HTTP ${response.statusCode} in ${watch.elapsedMilliseconds}ms',
    );
    if (response.statusCode != 200) {
      throw StateError('Bing auth returned HTTP ${response.statusCode}');
    }

    final token = response.body.trim();
    if (token.isEmpty) {
      throw const FormatException('Empty Bing auth token');
    }

    _cachedToken = token;
    _tokenExpiry = now.add(const Duration(minutes: 8));
    return token;
  }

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

    final token = await _fetchAuthToken();
    final uri = Uri.https(
      'api-edge.cognitive.microsofttranslator.com',
      '/translate',
      {'to': target.bingCode, 'api-version': '3.0'},
    );

    final totalChars = texts.fold<int>(0, (sum, item) => sum + item.length);
    final payload = texts.map((text) => {'Text': text}).toList();

    final watch = Stopwatch()..start();
    BilinguaXLogger.info(
      'bing',
      'POST /translate [${target.bingCode}] BATCH ${texts.length} item(s) ($totalChars chars)',
    );

    final response = await http
        .post(
          uri,
          headers: {
            'Authorization': 'Bearer $token',
            'Content-Type': 'application/json',
          },
          body: jsonEncode(payload),
        )
        .timeout(const Duration(seconds: 8));
    watch.stop();

    BilinguaXLogger.info(
      'bing',
      'HTTP ${response.statusCode} in ${watch.elapsedMilliseconds}ms (${response.body.length} bytes)',
    );

    if (response.statusCode == 401) {
      BilinguaXLogger.warn('bing', 'Token expired (401); clearing cached auth token');
      _cachedToken = null;
      _tokenExpiry = null;
    }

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
