import '../models/bilinguax_config.dart';

enum TargetSite { x, youtube, general }

/// Pure-Dart text analysis, language detection, and URL/site routing utilities.
///
/// Zero DOM/browser dependencies so every heuristic can be thoroughly unit-tested
/// directly on the Dart VM.
class TextAnalyzer {
  TextAnalyzer._();

  static final RegExp _googleHostPattern = RegExp(
    r'(?:^|\.)google\.(?:com|[a-z]{2}|co\.[a-z]{2}|com\.[a-z]{2})$',
    caseSensitive: false,
  );
  static final RegExp _urlPattern = RegExp(r'https?://\S+', caseSensitive: false);
  static final RegExp _handleOrTagPattern = RegExp(r'(^|\s)[@#][\w_]+');
  static final RegExp _numericTokenPattern = RegExp(r'\b\d+(?:[.,]\d+)?[A-Za-z]*\b');
  static final RegExp _hanPattern = RegExp(r'[\u3400-\u4dbf\u4e00-\u9fff\uf900-\ufaff]');
  static final RegExp _kanaPattern = RegExp(r'[\u3040-\u309f\u30a0-\u30ff]');
  static final RegExp _hangulPattern = RegExp(r'[\uac00-\ud7af\u1100-\u11ff\u3130-\u318f]');
  static final RegExp _arabicPattern = RegExp(r'[\u0600-\u06ff]');
  static final RegExp _devanagariPattern = RegExp(r'[\u0900-\u097f]');
  static final RegExp _thaiPattern = RegExp(r'[\u0e00-\u0e7f]');
  static final RegExp _asciiLatinLetterPattern = RegExp(r'[A-Za-z]');
  static final RegExp _extendedLatinLetterPattern = RegExp(r'[\u00c0-\u024f\u1e00-\u1eff]');
  static final RegExp _asciiWordPattern = RegExp(r"[a-z]+(?:'[a-z]+)?");
  static final RegExp _letterPattern = RegExp(r'\p{L}', unicode: true);

  static const Set<String> _englishStopwords = {
    'the', 'be', 'to', 'of', 'and', 'a', 'in', 'that', 'have', 'i', 'it',
    'for', 'not', 'on', 'with', 'he', 'as', 'you', 'do', 'at', 'this', 'but',
    'his', 'by', 'from', 'they', 'we', 'her', 'she', 'or', 'an', 'will', 'my',
    'one', 'all', 'would', 'there', 'their', 'what', 'is', 'are', 'was',
    'were', 'been', 'has', 'had', 'can', 'could', 'should', 'about', 'just',
    'more', 'into', 'your', 'our', 'out', 'how', 'why', 'when', 'where',
    'who', 'which', 'its', "it's", "don't", "can't", "won't", "i'm", "you're",
  };

  static const Set<String> _nonEnglishLatinStopwords = {
    // Spanish / Portuguese
    'el', 'la', 'los', 'las', 'que', 'por', 'para', 'con', 'una', 'del',
    'como', 'pero', 'todo', 'todos', 'muy', 'sobre', 'entre', 'desde',
    'com', 'uma', 'mais', 'pela', 'pelo', 'dos', 'das', 'seu', 'sua',
    // French
    'le', 'les', 'des', 'est', 'une', 'dans', 'pour', 'pas', 'qui', 'sur',
    'avec', 'tout', 'nous', 'vous', 'cette', 'sont', 'aux',
    // German
    'der', 'und', 'ist', 'nicht', 'ein', 'eine', 'mit', 'auf',
    'von', 'ich', 'sie', 'wir', 'auch', 'noch', 'aber', 'oder', 'sind',
    // Italian
    'che', 'della', 'delle', 'degli', 'sono', 'nel', 'nella', 'alla', 'questo',
    // Dutch / Indonesian / Turkish (ASCII-heavy)
    'het', 'een', 'voor', 'zijn', 'niet', 'ook',
    'yang', 'ini', 'untuk', 'dengan', 'tidak', 'dari', 'pada',
    'bir', 've', 'bu', 'icin', 'olarak', 'daha', 'gibi',
  };

  static const Set<String> _undeterminedLangTags = {
    '', 'und', 'zxx', 'qme', 'qht', 'art', 'mul',
  };
  static final RegExp _spacedWordPattern = RegExp(
    r"[\p{L}]+(?:['’][\p{L}]+)*",
    unicode: true,
  );
  static final RegExp _unspacedStripPattern = RegExp(
    r'[\u3040-\u309f\u30a0-\u30ff\u3400-\u4dbf\u4e00-\u9fff\uf900-\ufaff\u0e00-\u0e7f]',
  );
  static final RegExp _blankLineSplitPattern = RegExp(r'\n[ \t\u00a0]*\n+');
  static final RegExp _urlOrDomainTokenPattern = RegExp(
    r'^(?:https?://\S+|(?:[a-z0-9-]+\.)+[a-z]{2,}(?:/\S*)?…?|[\u2026.,;:!?]+)$',
    caseSensitive: false,
  );
  static final RegExp _whitespacePattern = RegExp(r'\s+');

  static TargetSite detectSite(String hostname) {
    final host = hostname.toLowerCase();
    if (host == 'x.com' ||
        host.endsWith('.x.com') ||
        host == 'twitter.com' ||
        host.endsWith('.twitter.com')) {
      return TargetSite.x;
    }
    if (host == 'youtube.com' || host.endsWith('.youtube.com')) {
      return TargetSite.youtube;
    }
    return TargetSite.general;
  }

  static bool isXTrendingPath(String pathname) {
    final path = pathname.toLowerCase();
    return path == '/i/trending' || path.startsWith('/i/trending/');
  }

  static bool isXNotificationsPath(String pathname) {
    final path = pathname.toLowerCase();
    return path == '/notifications' || path == '/notifications/';
  }

  static bool isXGrokPath(String pathname) {
    final path = pathname.toLowerCase();
    return path == '/i/grok' || path.startsWith('/i/grok/');
  }

  static bool isGoogleSearchPage(String hostname, String pathname) {
    final host = hostname.toLowerCase();
    final path = pathname.toLowerCase();
    return _googleHostPattern.hasMatch(host) &&
        (path == '/search' || path.startsWith('/search/'));
  }

  static bool isExcludedPage(String hostname, String pathname) {
    return detectSite(hostname) == TargetSite.x && isXNotificationsPath(pathname);
  }

  static String _cleanForCounting(String rawText) {
    return rawText
        .replaceAll(_urlPattern, ' ')
        .replaceAll(_handleOrTagPattern, ' ')
        .replaceAll(_numericTokenPattern, ' ')
        .trim();
  }

  /// Compact content signature used to detect X post expansion ("Show more").
  static String textSignature(String text) {
    final head = text.length > 32 ? text.substring(0, 32) : text;
    final tail = text.length > 32 ? text.substring(text.length - 32) : text;
    return '${text.length}|$head|$tail';
  }

  /// Splits multi-paragraph posts separated by blank lines into clean paragraphs.
  static List<String> splitParagraphs(String rawText) {
    return rawText
        .replaceAll('\r\n', '\n')
        .replaceAll('\r', '\n')
        .split(_blankLineSplitPattern)
        .map((part) => part.trim())
        .where((part) => part.isNotEmpty)
        .toList();
  }

  /// Returns true when a paragraph contains only URLs or bare domain links
  /// (such as Community Note source citations).
  static bool isLinkOnlyParagraph(String rawText) {
    final tokens = rawText
        .split(_whitespacePattern)
        .map((t) => t.trim())
        .where((t) => t.isNotEmpty)
        .toList();
    if (tokens.isEmpty) return true;
    return tokens.every(_urlOrDomainTokenPattern.hasMatch);
  }

  /// Counts meaningful translatable word units across English, Spanish, French,
  /// Hebrew, Arabic, Cyrillic, Korean, Japanese, Chinese, and Thai scripts.
  /// Unspaced scripts (Japanese Kana/Kanji, Chinese Han, Thai) use ~2 chars per unit.
  static int countTranslatableUnits(String rawText, {String langHint = ''}) {
    final cleaned = _cleanForCounting(rawText);
    if (cleaned.isEmpty) return 0;

    final lang = langHint.toLowerCase();
    final kanaCount = _kanaPattern.allMatches(cleaned).length;
    final hanCount = _hanPattern.allMatches(cleaned).length;
    final thaiCount = _thaiPattern.allMatches(cleaned).length;
    final isCjkUnspaced = kanaCount > 0 ||
        hanCount > 0 ||
        lang.startsWith('ja') ||
        lang.startsWith('zh');

    final unspacedChars = (isCjkUnspaced ? kanaCount + hanCount : 0) + thaiCount;
    final remainder = unspacedChars > 0
        ? cleaned.replaceAll(_unspacedStripPattern, ' ')
        : cleaned;

    final spacedWords = _spacedWordPattern.allMatches(remainder).length;
    final unspacedUnits = unspacedChars > 0 ? (unspacedChars / 2.0).ceil() : 0;

    return spacedWords + unspacedUnits;
  }

  /// Returns true when the text is already Chinese (skipping re-translation).
  /// Japanese text (significant Kana or `lang="ja"` with Kana) and Korean
  /// text (significant Hangul or `lang="ko"` with Hangul) are NOT treated as Chinese.
  static bool isAlreadyChinese(String rawText, {String langHint = ''}) {
    final lang = langHint.toLowerCase();
    final cleaned = _cleanForCounting(rawText).replaceAll(_whitespacePattern, '');
    if (cleaned.isEmpty) return false;

    final hanCount = _hanPattern.allMatches(cleaned).length;
    if (hanCount == 0) return false;

    final kanaCount = _kanaPattern.allMatches(cleaned).length;
    final hangulCount = _hangulPattern.allMatches(cleaned).length;

    // Only honor ja/ko lang hints when the text actually contains Kana/Hangul,
    // because X occasionally mis-tags pure Chinese posts as ja or ko.
    if (lang.startsWith('ja') && kanaCount > 0) return false;
    if (lang.startsWith('ko') && hangulCount > 0) return false;

    // Reject texts that are genuinely Japanese or Korean (not merely Chinese
    // quoting a stray name, particle, or hashtag).
    if (kanaCount >= 2 && kanaCount / (kanaCount + hanCount) >= 0.12) {
      return false;
    }
    if (hangulCount >= 2 && hangulCount / (hangulCount + hanCount) >= 0.15) {
      return false;
    }

    // Honor explicit zh lang hint when Han text is present and the text is not
    // Kana/Hangul-dominant (while still allowing all-English paragraphs in
    // mixed multi-paragraph posts to be translated).
    if (lang.startsWith('zh') && hanCount >= 2) {
      return true;
    }

    // Measure Han share against actual Unicode letters so emojis, ZWJ
    // sequences, and punctuation cannot artificially lower the ratio.
    final letterCount = _letterPattern.allMatches(cleaned).length;
    if (letterCount == 0) return false;
    return hanCount / letterCount >= 0.25;
  }

  /// Returns true when [rawText] is already written in English (skipping
  /// redundant English-to-English translation while still translating all
  /// non-Latin scripts and non-English Latin languages into English).
  static bool isAlreadyEnglish(String rawText, {String langHint = ''}) {
    final cleaned = _cleanForCounting(rawText);
    if (cleaned.isEmpty) return false;

    final totalLetters = _letterPattern.allMatches(cleaned).length;
    if (totalLetters == 0) return false;

    final asciiLetters = _asciiLatinLetterPattern.allMatches(cleaned).length;
    final extendedLatin = _extendedLatinLetterPattern.allMatches(cleaned).length;
    final nonLatinLetters = totalLetters - asciiLetters - extendedLatin;

    // Any meaningful non-Latin script (Chinese, Japanese, Korean, Cyrillic,
    // Arabic, Hebrew, Hindi, Thai, Greek, etc.) is NOT English — even if a site
    // mis-tagged the container as lang="en".
    if (nonLatinLetters >= 3 || nonLatinLetters / totalLetters >= 0.15) {
      return false;
    }

    final lang = langHint.trim().toLowerCase().replaceAll('_', '-');
    if (!_undeterminedLangTags.contains(lang)) {
      if (lang == 'en' || lang.startsWith('en-')) {
        // Guard against diacritic-heavy non-English text inside an <html lang="en"> page.
        if (extendedLatin >= 3 && extendedLatin / totalLetters >= 0.08) {
          return false;
        }
        return true;
      }
      // Explicit non-English language tag (es, fr, de, pt, it, vi, tr, etc.).
      return false;
    }

    // No reliable lang hint: reject diacritic-heavy Latin languages.
    if (extendedLatin >= 2 && extendedLatin / totalLetters >= 0.05) {
      return false;
    }

    final words = _asciiWordPattern
        .allMatches(cleaned.toLowerCase())
        .map((m) => m.group(0)!)
        .toList();
    if (words.isEmpty) return false;

    var enHits = 0;
    var foreignHits = 0;
    for (final w in words) {
      if (_englishStopwords.contains(w)) enHits += 1;
      if (_nonEnglishLatinStopwords.contains(w)) foreignHits += 1;
    }

    if (foreignHits >= 2 && foreignHits > enHits) return false;
    if (foreignHits >= 1 && enHits == 0) return false;
    if (enHits >= 1) return true;

    // Short pure-ASCII text with no foreign markers (e.g. headline/title) is
    // likely English; leave untranslated rather than risking English→English churn.
    return true;
  }

  /// Returns true when [rawText] already matches the selected [target] language.
  static bool isAlreadyTargetLanguage(
    String rawText,
    TargetLanguage target, {
    String langHint = '',
  }) {
    final lang = langHint.toLowerCase();
    switch (target) {
      case TargetLanguage.en:
        return isAlreadyEnglish(rawText, langHint: langHint);
      case TargetLanguage.zhCN:
      case TargetLanguage.zhTW:
        return isAlreadyChinese(rawText, langHint: langHint);
      case TargetLanguage.ja:
        if (lang.startsWith('ja')) return true;
        if (_hangulPattern.hasMatch(rawText)) return false;
        final compact = _cleanForCounting(rawText).replaceAll(_whitespacePattern, '');
        if (compact.isEmpty) return false;
        final kanaCount = _kanaPattern.allMatches(compact).length;
        final hanCount = _hanPattern.allMatches(compact).length;
        return kanaCount >= 2 && (kanaCount + hanCount) / compact.length >= 0.20;
      case TargetLanguage.ko:
        if (lang.startsWith('ko')) return true;
        final compact = _cleanForCounting(rawText).replaceAll(_whitespacePattern, '');
        if (compact.isEmpty) return false;
        final hangulCount = _hangulPattern.allMatches(compact).length;
        return hangulCount / compact.length >= 0.25;
      case TargetLanguage.es:
        return lang.startsWith('es');
      case TargetLanguage.fr:
        return lang.startsWith('fr');
      case TargetLanguage.de:
        return lang.startsWith('de');
      case TargetLanguage.pt:
        return lang.startsWith('pt');
      case TargetLanguage.ar:
        if (lang.startsWith('ar')) return true;
        final compact = _cleanForCounting(rawText).replaceAll(_whitespacePattern, '');
        if (compact.isEmpty) return false;
        final arabicCount = _arabicPattern.allMatches(compact).length;
        return arabicCount / compact.length >= 0.25;
      case TargetLanguage.hi:
        if (lang.startsWith('hi')) return true;
        final compact = _cleanForCounting(rawText).replaceAll(_whitespacePattern, '');
        if (compact.isEmpty) return false;
        final devanagariCount = _devanagariPattern.allMatches(compact).length;
        return devanagariCount / compact.length >= 0.25;
    }
  }
}
