import '../models/bilinguax_config.dart';
import 'bing_translator.dart';
import 'google_translator.dart';
import 'mymemory_translator.dart';

abstract interface class TranslatorService {
  TranslateProvider get provider;
  Future<String> translate(
    String text, {
    TargetLanguage target = TargetLanguage.zhCN,
  });
  Future<List<String>> translateBatch(
    List<String> texts, {
    TargetLanguage target = TargetLanguage.zhCN,
  });
}

TranslatorService createTranslator(TranslateProvider provider) {
  switch (provider) {
    case TranslateProvider.google:
      return GoogleTranslator();
    case TranslateProvider.bing:
      return BingTranslator();
    case TranslateProvider.mymemory:
      return MyMemoryTranslator();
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

final RegExp _hangulScriptPattern = RegExp(r'[\uac00-\ud7af\u1100-\u11ff\u3130-\u318f]');
final RegExp _kanaScriptPattern = RegExp(r'[\u3040-\u309f\u30a0-\u30ff]');
final RegExp _hanScriptPattern = RegExp(r'[\u3400-\u4dbf\u4e00-\u9fff\uf900-\ufaff]');
final RegExp _arabicScriptPattern = RegExp(r'[\u0600-\u06ff]');
final RegExp _devanagariScriptPattern = RegExp(r'[\u0900-\u097f]');
final RegExp _thaiScriptPattern = RegExp(r'[\u0e00-\u0e7f]');
final RegExp _cyrillicScriptPattern = RegExp(r'[\u0400-\u04ff]');
final RegExp _collapseWsPattern = RegExp(r'\s+');
final RegExp _urlStripPattern = RegExp(r'https?://\S+', caseSensitive: false);
final RegExp _latinWordPattern = RegExp(r"[A-Za-z]+(?:['’][A-Za-z]+)*");

/// Groups texts by dominant script so multi-language batches (e.g. Korean +
/// Chinese + English posts on an X timeline) are never joined into a single
/// `sl=auto` translation request.
String classifyScriptBucket(String text) {
  final compact = text.replaceAll(_collapseWsPattern, '');
  if (compact.isEmpty) return 'auto';
  final len = compact.length;
  final hangul = _hangulScriptPattern.allMatches(compact).length;
  final kana = _kanaScriptPattern.allMatches(compact).length;
  final thai = _thaiScriptPattern.allMatches(compact).length;
  final han = _hanScriptPattern.allMatches(compact).length;
  final arabic = _arabicScriptPattern.allMatches(compact).length;
  final devanagari = _devanagariScriptPattern.allMatches(compact).length;
  final cyrillic = _cyrillicScriptPattern.allMatches(compact).length;

  if (kana >= 2 && kana >= hangul) return 'ja';
  if (hangul >= 2 && (hangul / len >= 0.2 || hangul >= han)) return 'ko';
  if (thai >= 2 && thai / len >= 0.2) return 'th';
  if (han >= 2 && han / len >= 0.2) return 'zh';
  // Keep mixed English+Chinese snippets separate from pure Latin/English posts
  // so Google's single-string sl=auto detector cannot misclassify the batch as zh.
  if (han >= 2 && hangul == 0 && kana == 0) return 'mixed-zh';
  if (arabic >= 2 && arabic / len >= 0.2) return 'ar';
  if (devanagari >= 2 && devanagari / len >= 0.2) return 'hi';
  if (cyrillic >= 2 && cyrillic / len >= 0.2) return 'cyrillic';
  return 'auto';
}

/// Returns an explicit Google Translate `sl` code only for unambiguous
/// script-to-language pairs (`ko`, `ja`, `th`), otherwise `auto`.
String detectGoogleSourceLang(String text) {
  final bucket = classifyScriptBucket(text);
  if (bucket == 'ko' || bucket == 'ja' || bucket == 'th') {
    return bucket;
  }
  return 'auto';
}

bool _isNonLatinTarget(TargetLanguage target) {
  return target == TargetLanguage.zhCN ||
      target == TargetLanguage.zhTW ||
      target == TargetLanguage.ja ||
      target == TargetLanguage.ko ||
      target == TargetLanguage.ar ||
      target == TargetLanguage.hi;
}

/// Returns true when [translated] echoes [source] unchanged even though
/// [source] is clearly written in a script different from [target].
bool isUntranslatedEcho(
  String source,
  String translated,
  TargetLanguage target,
) {
  final srcNorm = source.replaceAll(_collapseWsPattern, ' ').trim();
  final dstNorm = translated.replaceAll(_collapseWsPattern, ' ').trim();
  if (srcNorm.isEmpty) return false;
  if (srcNorm != dstNorm) {
    // For English target, also discard case-only echoes (e.g. English text
    // returned unchanged with trivial capitalization differences).
    if (target == TargetLanguage.en && srcNorm.toLowerCase() == dstNorm.toLowerCase()) {
      return true;
    }
    return false;
  }

  final bucket = classifyScriptBucket(srcNorm);
  switch (bucket) {
    case 'ko':
      return target != TargetLanguage.ko;
    case 'ja':
      return target != TargetLanguage.ja;
    case 'th':
      return true;
    case 'zh':
      return target != TargetLanguage.zhCN && target != TargetLanguage.zhTW;
    case 'ar':
      return target != TargetLanguage.ar;
    case 'hi':
      return target != TargetLanguage.hi;
    case 'cyrillic':
      return true;
    default:
      if (target == TargetLanguage.en) {
        // Exact echo into English means the source was already English (or untranslatable).
        return true;
      }
      if (_isNonLatinTarget(target)) {
        final withoutUrls = srcNorm.replaceAll(_urlStripPattern, ' ');
        final latinWords = _latinWordPattern.allMatches(withoutUrls).length;
        return latinWords >= 3;
      }
      return false;
  }
}

