import 'dart:convert';
import 'package:http/http.dart' as http;
import '../core/logger.dart';
import '../models/bilinguax_config.dart';
import 'translator.dart';

/// MyMemory free translation client targeting the selected [TargetLanguage]
/// (`en`, `zh-CN`, `zh-TW`, `ja`, `ko`, `es`, `fr`, `de`, `pt`, `ar`, or `hi`).
/// Requires no API key. Prefers neural machine translation matches (`created-by: MT!`)
/// over crowd-sourced public translation memory entries to avoid noisy matches.
class MyMemoryTranslator implements TranslatorService {
  static const int _maxQueryChars = 420;
  static const int _maxConcurrency = 3;

  static final RegExp _sentenceBoundary = RegExp(r'(?<=[.!?。！？\n])\s+');

  @override
  TranslateProvider get provider => TranslateProvider.mymemory;

  /// Splits long text into chunks under [_maxQueryChars] to respect MyMemory's
  /// 500-character per-request limit on the free anonymous endpoint.
  static List<String> splitForQueryLimit(String text, {int maxChars = _maxQueryChars}) {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return const <String>[];
    if (trimmed.length <= maxChars) return [trimmed];

    final chunks = <String>[];
    final current = StringBuffer();

    void flushCurrent() {
      final s = current.toString().trim();
      if (s.isNotEmpty) chunks.add(s);
      current.clear();
    }

    final sentences = trimmed.split(_sentenceBoundary);
    for (final sentence in sentences) {
      final part = sentence.trim();
      if (part.isEmpty) continue;

      if (part.length > maxChars) {
        flushCurrent();
        final words = part.split(RegExp(r'\s+'));
        for (final word in words) {
          if (word.isEmpty) continue;
          if (word.length > maxChars) {
            flushCurrent();
            for (var i = 0; i < word.length; i += maxChars) {
              final end = (i + maxChars) < word.length ? (i + maxChars) : word.length;
              chunks.add(word.substring(i, end));
            }
          } else if (current.isEmpty) {
            current.write(word);
          } else if (current.length + 1 + word.length <= maxChars) {
            current.write(' $word');
          } else {
            flushCurrent();
            current.write(word);
          }
        }
        flushCurrent();
      } else if (current.isEmpty) {
        current.write(part);
      } else if (current.length + 1 + part.length <= maxChars) {
        current.write(' $part');
      } else {
        flushCurrent();
        current.write(part);
      }
    }

    flushCurrent();
    return chunks;
  }

  /// Extracts the cleanest translation from a decoded MyMemory JSON response,
  /// preferring neural MT entries over crowd-sourced public TM rows.
  static String parseResponseBody(String body) {
    final decoded = jsonDecode(body);
    if (decoded is! Map) {
      throw const FormatException('Unexpected MyMemory JSON shape');
    }

    if (decoded['quotaFinished'] == true) {
      throw StateError('MyMemory free daily quota reached');
    }

    final responseStatus = decoded['responseStatus'];
    if (responseStatus is num && responseStatus.toInt() != 200) {
      final details = decoded['responseDetails']?.toString().trim() ?? '';
      throw StateError(
        details.isNotEmpty
            ? 'MyMemory returned status ${responseStatus.toInt()}: $details'
            : 'MyMemory returned status ${responseStatus.toInt()}',
      );
    }

    final matches = decoded['matches'];
    if (matches is List) {
      for (final entry in matches) {
        if (entry is! Map) continue;
        final createdBy = entry['created-by']?.toString().trim().toUpperCase();
        final model = entry['model']?.toString().trim().toLowerCase();
        final rawId = entry['id'];
        final isNeuralMt = createdBy == 'MT!' || model == 'neural' || rawId == 0 || rawId == '0';
        if (!isNeuralMt) continue;
        final candidate = entry['translation']?.toString().trim() ?? '';
        if (candidate.isNotEmpty) {
          return candidate;
        }
      }
    }

    final responseData = decoded['responseData'];
    if (responseData is Map) {
      final translated = responseData['translatedText']?.toString().trim() ?? '';
      if (translated.isNotEmpty) {
        final upper = translated.toUpperCase();
        if (upper.startsWith('MYMEMORY WARNING:')) {
          throw StateError(translated);
        }
        return translated;
      }
    }

    throw const FormatException('MyMemory returned empty text');
  }

  Future<String> _translateChunk(String chunk, TargetLanguage target) async {
    final uri = Uri.https('api.mymemory.translated.net', '/get', {
      'q': chunk,
      'langpair': 'Autodetect|${target.id}',
      'mt': '1',
    });

    final watch = Stopwatch()..start();
    BilinguaXLogger.info(
      'mymemory',
      'GET /get [${target.id}] (${chunk.length} chars): "${BilinguaXLogger.snippet(chunk)}"',
    );
    final response = await http.get(uri).timeout(const Duration(seconds: 10));
    watch.stop();

    BilinguaXLogger.info(
      'mymemory',
      'HTTP ${response.statusCode} in ${watch.elapsedMilliseconds}ms (${response.body.length} bytes)',
    );

    if (response.statusCode == 429) {
      throw StateError('MyMemory rate limit reached (HTTP 429)');
    }
    if (response.statusCode != 200) {
      throw StateError('MyMemory returned HTTP ${response.statusCode}');
    }

    final result = parseResponseBody(response.body);
    BilinguaXLogger.info('mymemory', 'Result: "${BilinguaXLogger.snippet(result)}"');
    return result;
  }

  @override
  Future<String> translate(
    String text, {
    TargetLanguage target = TargetLanguage.zhCN,
  }) async {
    final chunks = splitForQueryLimit(text);
    if (chunks.isEmpty) {
      throw const FormatException('Cannot translate empty text');
    }
    if (chunks.length == 1) {
      return _translateChunk(chunks.first, target);
    }

    final parts = <String>[];
    for (final chunk in chunks) {
      parts.add(await _translateChunk(chunk, target));
    }
    final joiner = (target == TargetLanguage.zhCN ||
            target == TargetLanguage.zhTW ||
            target == TargetLanguage.ja)
        ? ''
        : ' ';
    return parts.join(joiner).trim();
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

    final results = List<String>.filled(texts.length, '');
    for (var start = 0; start < texts.length; start += _maxConcurrency) {
      final end = (start + _maxConcurrency) < texts.length
          ? (start + _maxConcurrency)
          : texts.length;
      final futures = <Future<void>>[];
      for (var i = start; i < end; i++) {
        final index = i;
        futures.add(
          translate(texts[index], target: target).then((value) {
            results[index] = value;
          }),
        );
      }
      await Future.wait(futures);
    }

    BilinguaXLogger.info(
      'mymemory',
      'BATCH OK [${target.id}]: ${results.length} item(s) translated',
    );
    return results;
  }
}
