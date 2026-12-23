import 'dart:convert';
import 'package:http/http.dart' as http;
import '../models/bilinguax_config.dart';
import 'translator.dart';

/// Google Translate client targeting Traditional Chinese (`zh-TW`).
class GoogleTranslator implements TranslatorService {
  @override
  TranslateProvider get provider => TranslateProvider.google;

  @override
  Future<String> translateToTraditionalChinese(String text) async {
    final uri = Uri.https('translate.googleapis.com', '/translate_a/single', {
      'client': 'gtx',
      'sl': 'en',
      'tl': 'zh-TW',
      'dt': 't',
      'q': text,
    });

    final response = await http.get(uri).timeout(const Duration(seconds: 6));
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
    return result;
  }
}
