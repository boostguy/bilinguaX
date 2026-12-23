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

enum AppendTag {
  div('div'),
  p('p');

  const AppendTag(this.tagName);
  final String tagName;

  static AppendTag fromTag(String? value) {
    return value == 'p' ? AppendTag.p : AppendTag.div;
  }
}

class BilinguaXConfig {
  const BilinguaXConfig({
    this.enabled = true,
    this.provider = TranslateProvider.google,
    this.appendTag = AppendTag.div,
    this.minWords = 5,
    this.allowShortSubtitles = true,
    this.translateXPosts = true,
    this.translateXSubtitles = true,
    this.translateYouTubeSubtitles = true,
    this.translateMainBody = true,
    this.skipUiComponents = true,
    this.enableLogging = false,
    this.subtitleFontSize = 24,
    this.translationOpacity = 0.88,
    this.translationFontScale = 0.94,
  });

  final bool enabled;
  final TranslateProvider provider;
  final AppendTag appendTag;
  final int minWords;
  final bool allowShortSubtitles;
  final bool translateXPosts;
  final bool translateXSubtitles;
  final bool translateYouTubeSubtitles;
  final bool translateMainBody;
  final bool skipUiComponents;
  final bool enableLogging;
  final int subtitleFontSize;
  final double translationOpacity;
  final double translationFontScale;

  BilinguaXConfig copyWith({
    bool? enabled,
    TranslateProvider? provider,
    AppendTag? appendTag,
    int? minWords,
    bool? allowShortSubtitles,
    bool? translateXPosts,
    bool? translateXSubtitles,
    bool? translateYouTubeSubtitles,
    bool? translateMainBody,
    bool? skipUiComponents,
    bool? enableLogging,
    int? subtitleFontSize,
    double? translationOpacity,
    double? translationFontScale,
  }) {
    return BilinguaXConfig(
      enabled: enabled ?? this.enabled,
      provider: provider ?? this.provider,
      appendTag: appendTag ?? this.appendTag,
      minWords: minWords ?? this.minWords,
      allowShortSubtitles: allowShortSubtitles ?? this.allowShortSubtitles,
      translateXPosts: translateXPosts ?? this.translateXPosts,
      translateXSubtitles: translateXSubtitles ?? this.translateXSubtitles,
      translateYouTubeSubtitles: translateYouTubeSubtitles ?? this.translateYouTubeSubtitles,
      translateMainBody: translateMainBody ?? this.translateMainBody,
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
        'appendTag': appendTag.tagName,
        'minWords': minWords,
        'allowShortSubtitles': allowShortSubtitles,
        'translateXPosts': translateXPosts,
        'translateXSubtitles': translateXSubtitles,
        'translateYouTubeSubtitles': translateYouTubeSubtitles,
        'translateMainBody': translateMainBody,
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
      appendTag: AppendTag.fromTag(raw['appendTag'] as String?),
      minWords: parsedMin,
      allowShortSubtitles:
          raw['allowShortSubtitles'] is bool ? raw['allowShortSubtitles'] as bool : true,
      translateXPosts:
          raw['translateXPosts'] is bool ? raw['translateXPosts'] as bool : true,
      translateXSubtitles:
          raw['translateXSubtitles'] is bool ? raw['translateXSubtitles'] as bool : true,
      translateYouTubeSubtitles:
          raw['translateYouTubeSubtitles'] is bool ? raw['translateYouTubeSubtitles'] as bool : true,
      translateMainBody:
          raw['translateMainBody'] is bool ? raw['translateMainBody'] as bool : true,
      skipUiComponents:
          raw['skipUiComponents'] is bool ? raw['skipUiComponents'] as bool : true,
      enableLogging: raw['enableLogging'] is bool ? raw['enableLogging'] as bool : false,
      subtitleFontSize: parsedSubSize,
      translationOpacity: parsedOp,
      translationFontScale: parsedScale,
    );
  }
}
