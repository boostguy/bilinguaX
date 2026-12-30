enum TranslateProvider {
  google('google', 'Google Translate'),
  bing('bing', 'Bing Translator'),
  mymemory('mymemory', 'MyMemory (Free)');

  const TranslateProvider(this.id, this.label);
  final String id;
  final String label;

  static TranslateProvider fromId(String? value) {
    switch (value) {
      case 'bing':
        return TranslateProvider.bing;
      case 'mymemory':
        return TranslateProvider.mymemory;
      default:
        return TranslateProvider.google;
    }
  }
}

enum TargetLanguage {
  en('en', 'en', 'en', 'English'),
  zhCN('zh-CN', 'zh-Hans', 'zh-Hans', 'Simplified Chinese'),
  zhTW('zh-TW', 'zh-Hant', 'zh-Hant', 'Traditional Chinese'),
  ja('ja', 'ja', 'ja', 'Japanese'),
  ko('ko', 'ko', 'ko', 'Korean'),
  es('es', 'es', 'es', 'Spanish'),
  fr('fr', 'fr', 'fr', 'French'),
  de('de', 'de', 'de', 'German'),
  pt('pt', 'pt', 'pt', 'Portuguese'),
  ar('ar', 'ar', 'ar', 'Arabic'),
  hi('hi', 'hi', 'hi', 'Hindi');

  const TargetLanguage(this.id, this.bingCode, this.htmlLang, this.label);
  final String id;
  final String bingCode;
  final String htmlLang;
  final String label;

  bool get isRtl => this == TargetLanguage.ar;

  static TargetLanguage fromId(String? value, {TargetLanguage fallback = TargetLanguage.zhCN}) {
    final normalized = (value ?? '').trim().toLowerCase().replaceAll('_', '-');
    switch (normalized) {
      case 'en':
      case 'en-us':
      case 'en-gb':
        return TargetLanguage.en;
      case 'zh-tw':
      case 'zh-hant':
        return TargetLanguage.zhTW;
      case 'zh-cn':
      case 'zh-hans':
        return TargetLanguage.zhCN;
      case 'ja':
      case 'ja-jp':
        return TargetLanguage.ja;
      case 'ko':
      case 'ko-kr':
        return TargetLanguage.ko;
      case 'es':
      case 'es-es':
      case 'es-419':
        return TargetLanguage.es;
      case 'fr':
      case 'fr-fr':
      case 'fr-ca':
        return TargetLanguage.fr;
      case 'de':
      case 'de-de':
      case 'de-at':
      case 'de-ch':
        return TargetLanguage.de;
      case 'pt':
      case 'pt-br':
      case 'pt-pt':
        return TargetLanguage.pt;
      case 'ar':
      case 'ar-sa':
      case 'ar-eg':
        return TargetLanguage.ar;
      case 'hi':
      case 'hi-in':
        return TargetLanguage.hi;
      default:
        return tryFromLocale(normalized) ?? fallback;
    }
  }

  /// Maps a BCP-47 locale tag (e.g. `ja-JP`, `zh-HK`, `pt-BR`, `ar-SA`) to a supported
  /// [TargetLanguage], or `null` when that locale is not supported.
  static TargetLanguage? tryFromLocale(String? locale) {
    final raw = (locale ?? '').trim().toLowerCase().replaceAll('_', '-');
    if (raw.isEmpty) return null;
    if (raw == 'en' || raw.startsWith('en-')) return TargetLanguage.en;
    if (raw == 'zh' || raw.startsWith('zh-')) {
      if (raw.contains('-tw') ||
          raw.contains('-hk') ||
          raw.contains('-mo') ||
          raw.contains('-hant')) {
        return TargetLanguage.zhTW;
      }
      return TargetLanguage.zhCN;
    }
    if (raw == 'ja' || raw.startsWith('ja-')) return TargetLanguage.ja;
    if (raw == 'ko' || raw.startsWith('ko-')) return TargetLanguage.ko;
    if (raw == 'es' || raw.startsWith('es-')) return TargetLanguage.es;
    if (raw == 'fr' || raw.startsWith('fr-')) return TargetLanguage.fr;
    if (raw == 'de' || raw.startsWith('de-')) return TargetLanguage.de;
    if (raw == 'pt' || raw.startsWith('pt-')) return TargetLanguage.pt;
    if (raw == 'ar' || raw.startsWith('ar-')) return TargetLanguage.ar;
    if (raw == 'hi' || raw.startsWith('hi-')) return TargetLanguage.hi;
    return null;
  }

  /// Selects the first supported target language from an ordered list of
  /// OS/browser locales, falling back to [TargetLanguage.zhCN].
  static TargetLanguage detectFromLocales(Iterable<String> locales) {
    for (final locale in locales) {
      final matched = tryFromLocale(locale);
      if (matched != null) return matched;
    }
    return TargetLanguage.zhCN;
  }
}

enum DomainPolicy {
  blacklisted('blacklisted', 'Blacklisted'),
  whitelisted('whitelisted', 'Whitelisted'),
  manual('manual', 'Manual');

  const DomainPolicy(this.id, this.label);
  final String id;
  final String label;
}

class BilinguaXConfig {
  const BilinguaXConfig({
    this.enabled = true,
    this.provider = TranslateProvider.google,
    this.targetLanguage = TargetLanguage.zhCN,
    this.minWords = 5,
    this.allowShortSubtitles = true,
    this.skipUiComponents = true,
    this.enableLogging = false,
    this.subtitleFontSize = 24,
    this.translationOpacity = 0.88,
    this.translationFontScale = 0.94,
    this.whitelistDomains = defaultWhitelistDomains,
    this.blacklistDomains = defaultBlacklistDomains,
  });

  /// Storage keys to fetch without pre-filling `targetLanguage`, allowing
  /// first-time runs to detect the user's OS/browser language cleanly.
  static const List<String> storageKeys = [
    'enabled',
    'provider',
    'targetLanguage',
    'minWords',
    'allowShortSubtitles',
    'skipUiComponents',
    'enableLogging',
    'subtitleFontSize',
    'translationOpacity',
    'translationFontScale',
    'whitelistDomains',
    'blacklistDomains',
  ];

  static const List<String> defaultWhitelistDomains = [
    'x.com',
    'twitter.com',
    'youtube.com',
  ];

  static const List<String> defaultBlacklistDomains = [
    'mail.proton.me',
    'mail.google.com',
  ];

  final bool enabled;
  final TranslateProvider provider;
  final TargetLanguage targetLanguage;
  final int minWords;
  final bool allowShortSubtitles;
  final bool skipUiComponents;
  final bool enableLogging;
  final int subtitleFontSize;
  final double translationOpacity;
  final double translationFontScale;
  final List<String> whitelistDomains;
  final List<String> blacklistDomains;

  /// Normalizes a domain rule or hostname into a bare lowercase domain.
  static String normalizeDomain(String raw) {
    var value = raw.trim().toLowerCase();
    if (value.isEmpty) return '';

    value = value.replaceFirst(RegExp(r'^https?://'), '');
    value = value.split(RegExp(r'[/?#]')).first;
    value = value.replaceFirst(RegExp(r':\d+$'), '');
    value = value.replaceFirst(RegExp(r'^\*\.'), '');
    value = value.replaceAll(RegExp(r'^\.+|\.+$'), '');

    if (value.isEmpty || value.contains(RegExp(r'\s'))) return '';
    return value;
  }

  /// Parses newline, comma, semicolon, or whitespace-separated domain entries.
  static List<String> parseDomainList(String rawText) {
    final result = <String>[];
    final seen = <String>{};
    for (final token in rawText.split(RegExp(r'[\s,;]+'))) {
      final normalized = normalizeDomain(token);
      if (normalized.isNotEmpty && seen.add(normalized)) {
        result.add(normalized);
      }
    }
    return result;
  }

  static List<String> _coerceDomainList(Object? raw, List<String> fallback) {
    if (raw is List) {
      final result = <String>[];
      final seen = <String>{};
      for (final item in raw) {
        if (item == null) continue;
        final normalized = normalizeDomain(item.toString());
        if (normalized.isNotEmpty && seen.add(normalized)) {
          result.add(normalized);
        }
      }
      return result;
    }
    if (raw is String) {
      return parseDomainList(raw);
    }
    return List<String>.from(fallback);
  }

  /// Returns true if [hostname] equals [rule] or is a subdomain of [rule].
  static bool matchesDomain(String hostname, String rule) {
    final host = normalizeDomain(hostname);
    final pattern = normalizeDomain(rule);
    if (host.isEmpty || pattern.isEmpty) return false;
    return host == pattern || host.endsWith('.$pattern');
  }

  /// Resolves the effective translation policy for [hostname].
  /// Blacklist always overrides whitelist; unmatched sites require manual trigger.
  DomainPolicy resolveDomainPolicy(String hostname) {
    if (blacklistDomains.any((rule) => matchesDomain(hostname, rule))) {
      return DomainPolicy.blacklisted;
    }
    if (whitelistDomains.any((rule) => matchesDomain(hostname, rule))) {
      return DomainPolicy.whitelisted;
    }
    return DomainPolicy.manual;
  }

  BilinguaXConfig copyWith({
    bool? enabled,
    TranslateProvider? provider,
    TargetLanguage? targetLanguage,
    int? minWords,
    bool? allowShortSubtitles,
    bool? skipUiComponents,
    bool? enableLogging,
    int? subtitleFontSize,
    double? translationOpacity,
    double? translationFontScale,
    List<String>? whitelistDomains,
    List<String>? blacklistDomains,
  }) {
    return BilinguaXConfig(
      enabled: enabled ?? this.enabled,
      provider: provider ?? this.provider,
      targetLanguage: targetLanguage ?? this.targetLanguage,
      minWords: minWords ?? this.minWords,
      allowShortSubtitles: allowShortSubtitles ?? this.allowShortSubtitles,
      skipUiComponents: skipUiComponents ?? this.skipUiComponents,
      enableLogging: enableLogging ?? this.enableLogging,
      subtitleFontSize: subtitleFontSize ?? this.subtitleFontSize,
      translationOpacity: translationOpacity ?? this.translationOpacity,
      translationFontScale: translationFontScale ?? this.translationFontScale,
      whitelistDomains: whitelistDomains ?? this.whitelistDomains,
      blacklistDomains: blacklistDomains ?? this.blacklistDomains,
    );
  }

  Map<String, Object> toMap() => {
        'enabled': enabled,
        'provider': provider.id,
        'targetLanguage': targetLanguage.id,
        'minWords': minWords,
        'allowShortSubtitles': allowShortSubtitles,
        'skipUiComponents': skipUiComponents,
        'enableLogging': enableLogging,
        'subtitleFontSize': subtitleFontSize,
        'translationOpacity': translationOpacity,
        'translationFontScale': translationFontScale,
        'whitelistDomains': whitelistDomains,
        'blacklistDomains': blacklistDomains,
      };

  factory BilinguaXConfig.fromMap(
    Map<Object?, Object?> raw, {
    TargetLanguage defaultTargetLanguage = TargetLanguage.zhCN,
  }) {
    final minRaw = raw['minWords'];
    final parsedMin = minRaw is num ? minRaw.toInt().clamp(1, 15) : 5;
    final subSizeRaw = raw['subtitleFontSize'];
    final parsedSubSize = subSizeRaw is num ? subSizeRaw.toInt().clamp(14, 36) : 24;
    final opRaw = raw['translationOpacity'];
    final parsedOp = opRaw is num ? opRaw.toDouble().clamp(0.4, 1.0) : 0.88;
    final scaleRaw = raw['translationFontScale'];
    final parsedScale = scaleRaw is num ? scaleRaw.toDouble().clamp(0.8, 1.15) : 0.94;
    final rawTarget = raw['targetLanguage'];
    final hasSavedTarget = rawTarget is String && rawTarget.trim().isNotEmpty;

    return BilinguaXConfig(
      enabled: raw['enabled'] is bool ? raw['enabled'] as bool : true,
      provider: TranslateProvider.fromId(raw['provider'] as String?),
      targetLanguage: hasSavedTarget
          ? TargetLanguage.fromId(rawTarget, fallback: defaultTargetLanguage)
          : defaultTargetLanguage,
      minWords: parsedMin,
      allowShortSubtitles:
          raw['allowShortSubtitles'] is bool ? raw['allowShortSubtitles'] as bool : true,
      skipUiComponents:
          raw['skipUiComponents'] is bool ? raw['skipUiComponents'] as bool : true,
      enableLogging: raw['enableLogging'] is bool ? raw['enableLogging'] as bool : false,
      subtitleFontSize: parsedSubSize,
      translationOpacity: parsedOp,
      translationFontScale: parsedScale,
      whitelistDomains: _coerceDomainList(raw['whitelistDomains'], defaultWhitelistDomains),
      blacklistDomains: _coerceDomainList(raw['blacklistDomains'], defaultBlacklistDomains),
    );
  }
}
