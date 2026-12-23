import '../models/bilinguax_config.dart';
import 'bing_translator.dart';
import 'google_translator.dart';

abstract interface class TranslatorService {
  TranslateProvider get provider;
  Future<String> translateToTraditionalChinese(String text);
  Future<List<String>> translateBatchToTraditionalChinese(List<String> texts);
}

TranslatorService createTranslator(TranslateProvider provider) {
  switch (provider) {
    case TranslateProvider.google:
      return GoogleTranslator();
    case TranslateProvider.bing:
      return BingTranslator();
  }
}

/// Splits input texts into chunks bounded by max item count and total characters.
List<List<String>> chunkTextsForBatch(
  List<String> texts, {
  required int maxItems,
  required int maxChars,
}) {
  final chunks = <List<String>>[];
  var current = <String>[];
  var currentChars = 0;

  for (final text in texts) {
    final nextChars = currentChars + text.length + 6;
    if (current.isNotEmpty && (current.length >= maxItems || nextChars > maxChars)) {
      chunks.add(current);
      current = <String>[];
      currentChars = 0;
    }
    current.add(text);
    currentChars += text.length + 6;
  }

  if (current.isNotEmpty) {
    chunks.add(current);
  }
  return chunks;
}
