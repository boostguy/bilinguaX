import 'dart:js_interop';

@JS('console.log')
external void _consoleLog(JSAny? message);

@JS('console.warn')
external void _consoleWarn(JSAny? message);

@JS('console.error')
external void _consoleError(JSAny? message);

/// Lightweight diagnostic logger controlled by `BilinguaXConfig.enableLogging`.
class BilinguaXLogger {
  BilinguaXLogger._();

  static bool enabled = false;

  static void info(String scope, String message) {
    if (!enabled) return;
    _consoleLog('[BilinguaX][$scope] $message'.toJS);
  }

  static void warn(String scope, String message) {
    if (!enabled) return;
    _consoleWarn('[BilinguaX][$scope] $message'.toJS);
  }

  static void error(String scope, String message, [Object? err]) {
    if (!enabled) return;
    final suffix = err != null ? ' | $err' : '';
    _consoleError('[BilinguaX][$scope] $message$suffix'.toJS);
  }

  static String snippet(String text, {int maxLength = 48}) {
    final compact = text.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (compact.length <= maxLength) return compact;
    return '${compact.substring(0, maxLength)}…';
  }
}
