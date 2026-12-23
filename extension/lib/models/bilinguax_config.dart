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

class BilinguaXConfig {
  const BilinguaXConfig({
    this.enabled = true,
    this.provider = TranslateProvider.google,
    this.minWords = 5,
    this.allowShortSubtitles = true,
    this.skipUiComponents = true,
    this.enableLogging = false,
    this.subtitleFontSize = 24,
    this.translationOpacity = 0.88,
    this.translationFontScale = 0.94,
  });

  final bool enabled;
  final TranslateProvider provider;
  final int minWords;
  final bool allowShortSubtitles;
  final bool skipUiComponents;
  final bool enableLogging;
  final int subtitleFontSize;
  final double translationOpacity;
  final double translationFontScale;

  BilinguaXConfig copyWith({
    bool? enabled,
    TranslateProvider? provider,
    int? minWords,
    bool? allowShortSubtitles,
    bool? skipUiComponents,
    bool? enableLogging,
    int? subtitleFontSize,
    double? translationOpacity,
    double? translationFontScale,
  }) {
    return BilinguaXConfig(
      enabled: enabled ?? this.enabled,
      provider: provider ?? this.provider,
      minWords: minWords ?? this.minWords,
      allowShortSubtitles: allowShortSubtitles ?? this.allowShortSubtitles,
      skipUiComponents: skipUiComponents ?? this.skipUiComponents,
      enableLogging: enableLogging ?? this.enableLogging,
      subtitleFontSize: subtitleFontSize ?? this.subtitleFontSize,
      translationOpacity: translationOpacity ?? this.translationOpacity,
      translationFontScale: translationFontScale ?? this.translationFontScale,
    );
  }

  Map<String, Object> toMap() => {
        'enabled': enabled,
        'provider': provider.id,
        'minWords': minWords,
        'allowShortSubtitles': allowShortSubtitles,
        'skipUiComponents': skipUiComponents,
        'enableLogging': enableLogging,
        'subtitleFontSize': subtitleFontSize,
        'translationOpacity': translationOpacity,
        'translationFontScale': translationFontScale,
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
      minWords: parsedMin,
      allowShortSubtitles:
          raw['allowShortSubtitles'] is bool ? raw['allowShortSubtitles'] as bool : true,
      skipUiComponents:
          raw['skipUiComponents'] is bool ? raw['skipUiComponents'] as bool : true,
      enableLogging: raw['enableLogging'] is bool ? raw['enableLogging'] as bool : false,
      subtitleFontSize: parsedSubSize,
      translationOpacity: parsedOp,
      translationFontScale: parsedScale,
    );
  }
}
