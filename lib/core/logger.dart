import 'logger_stub.dart' if (dart.library.js_interop) 'logger_web.dart';

/// Lightweight diagnostic logger controlled by `BilinguaXConfig.enableLogging`.
///
/// Uses `console.log/warn/error` in browser/extension builds and falls back to
/// stdout on Dart VM so translator services remain directly unit-testable.
class BilinguaXLogger {
  BilinguaXLogger._();

  static bool enabled = false;

  static void info(String scope, String message) {
    if (!enabled) return;
    writeLogInfo('[BilinguaX][$scope] $message');
  }

  static void warn(String scope, String message) {
    if (!enabled) return;
    writeLogWarn('[BilinguaX][$scope] $message');
  }

  static void error(String scope, String message, [Object? err]) {
    if (!enabled) return;
    final suffix = err != null ? ' | $err' : '';
    writeLogError('[BilinguaX][$scope] $message$suffix');
  }

  static String snippet(String text, {int maxLength = 48}) {
    final compact = text.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (compact.length <= maxLength) return compact;
    return '${compact.substring(0, maxLength)}…';
  }
}
