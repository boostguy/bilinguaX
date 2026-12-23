import 'dart:convert';
import 'package:http/http.dart' as http;
import '../models/bilinguax_config.dart';
import 'translator.dart';

/// Bing / Microsoft Translator client targeting Traditional Chinese (`zh-Hant`).
class BingTranslator implements TranslatorService {
  String? _cachedToken;
  DateTime? _tokenExpiry;

  @override
  TranslateProvider get provider => TranslateProvider.bing;

  Future<String> _fetchAuthToken() async {
    final now = DateTime.now();
    if (_cachedToken != null && _tokenExpiry != null && now.isBefore(_tokenExpiry!)) {
      return _cachedToken!;
    }

    final authUri = Uri.parse('https://edge.microsoft.com/translate/auth');
    final response = await http.get(authUri).timeout(const Duration(seconds: 6));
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
  Future<String> translateToTraditionalChinese(String text) async {
    final token = await _fetchAuthToken();
    final uri = Uri.https(
      'api-edge.cognitive.microsofttranslator.com',
      '/translate',
      {'from': 'en', 'to': 'zh-Hant', 'api-version': '3.0'},
    );

    final response = await http
        .post(
          uri,
          headers: {
            'Authorization': 'Bearer $token',
            'Content-Type': 'application/json',
          },
          body: jsonEncode([{'Text': text}]),
        )
        .timeout(const Duration(seconds: 6));

    if (response.statusCode == 401) {
      _cachedToken = null;
      _tokenExpiry = null;
    }

    if (response.statusCode != 200) {
      throw StateError('Bing Translator returned HTTP ${response.statusCode}');
    }

    final decoded = jsonDecode(response.body);
    if (decoded is List && decoded.isNotEmpty) {
      final translations = (decoded.first as Map)['translations'];
      if (translations is List && translations.isNotEmpty) {
        final translated = (translations.first as Map)['text'];
        if (translated is String && translated.trim().isNotEmpty) {
          return translated.trim();
        }
      }
    }

    throw const FormatException('Unexpected Bing Translator response shape');
  }
}
