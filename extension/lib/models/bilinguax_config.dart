enum TranslateProvider {
  google('google', 'Google Translate'),
  bing('bing', 'Bing Translator');

  const TranslateProvider(this.id, this.label);
  final String id;
  final String label;

  static TranslateProvider fromId(String? value) {
    return value == 'bing' ? TranslateProvider.bing : TranslateProvider.google;
  }
}

enum TargetLanguage {
  zhTW('zh-TW', 'zh-Hant', 'zh-Hant', 'Traditional Chinese'),
  zhCN('zh-CN', 'zh-Hans', 'zh-Hans', 'Simplified Chinese');

  const TargetLanguage(this.id, this.bingCode, this.htmlLang, this.label);
  final String id;
  final String bingCode;
  final String htmlLang;
  final String label;

  static TargetLanguage fromId(String? value) {
    return value == 'zh-TW' || value == 'zh-Hant'
        ? TargetLanguage.zhTW
        : TargetLanguage.zhCN;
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

  factory BilinguaXConfig.fromMap(Map<Object?, Object?> raw) {
    final minRaw = raw['minWords'];
    final parsedMin = minRaw is num ? minRaw.toInt().clamp(1, 15) : 5;
    final subSizeRaw = raw['subtitleFontSize'];
    final parsedSubSize = subSizeRaw is num ? subSizeRaw.toInt().clamp(14, 36) : 24;
    final opRaw = raw['translationOpacity'];
    final parsedOp = opRaw is num ? opRaw.toDouble().clamp(0.4, 1.0) : 0.88;
    final scaleRaw = raw['translationFontScale'];
    final parsedScale = scaleRaw is num ? scaleRaw.toDouble().clamp(0.8, 1.15) : 0.94;

    return BilinguaXConfig(
      enabled: raw['enabled'] is bool ? raw['enabled'] as bool : true,
      provider: TranslateProvider.fromId(raw['provider'] as String?),
      targetLanguage: TargetLanguage.fromId(raw['targetLanguage'] as String?),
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
