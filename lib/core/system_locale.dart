import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'package:web/web.dart' as web;
import '../models/bilinguax_config.dart';

/// Reads the browser/OS UI language preferences to pick the initial
/// [TargetLanguage] on first run.
List<String> readSystemLocales() {
  final locales = <String>[];

  // Prefer Chrome's UI locale when exposed (most closely reflects OS/browser UI).
  try {
    final chromeObj = globalContext.getProperty<JSAny?>('chrome'.toJS);
    if (chromeObj != null && chromeObj.isA<JSObject>()) {
      final i18nObj = (chromeObj as JSObject).getProperty<JSAny?>('i18n'.toJS);
      if (i18nObj != null && i18nObj.isA<JSObject>()) {
        final i18n = i18nObj as JSObject;
        final fn = i18n.getProperty<JSAny?>('getUILanguage'.toJS);
        if (fn != null && fn.isA<JSFunction>()) {
          final uiLang = i18n.callMethod<JSAny?>('getUILanguage'.toJS);
          if (uiLang != null && uiLang.isA<JSString>()) {
            final value = (uiLang as JSString).toDart.trim();
            if (value.isNotEmpty) locales.add(value);
          }
        }
      }
    }
  } catch (_) {
    // Ignore when chrome.i18n is unavailable.
  }

  try {
    final navLangs = web.window.navigator.languages.toDart;
    for (final entry in navLangs) {
      final value = entry.toDart.trim();
      if (value.isNotEmpty) locales.add(value);
    }
  } catch (_) {
    // Fallback to navigator.language below.
  }

  try {
    final single = web.window.navigator.language.trim();
    if (single.isNotEmpty) locales.add(single);
  } catch (_) {
    // Ignore.
  }

  return locales;
}

TargetLanguage detectSystemTargetLanguage() {
  return TargetLanguage.detectFromLocales(readSystemLocales());
}
