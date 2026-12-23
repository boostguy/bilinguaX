import '../models/bilinguax_config.dart';
import 'bing_translator.dart';
import 'google_translator.dart';

abstract interface class TranslatorService {
  TranslateProvider get provider;
  Future<String> translateToTraditionalChinese(String text);
}

TranslatorService createTranslator(TranslateProvider provider) {
  switch (provider) {
    case TranslateProvider.google:
      return GoogleTranslator();
    case TranslateProvider.bing:
      return BingTranslator();
  }
}
