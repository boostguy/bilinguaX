import 'dart:js_interop';
import 'dart:js_interop_unsafe';

@JS('chrome.runtime.id')
external String? get _chromeRuntimeId;

@JS('chrome.runtime.sendMessage')
external JSPromise<JSAny?> _chromeRuntimeSendMessage(JSAny? payload);

@JS('chrome.runtime.onMessage.addListener')
external void _chromeRuntimeOnMessage(JSFunction listener);

@JS('chrome.storage.sync.get')
external JSPromise<JSObject?> _chromeStorageSyncGet(JSAny? keys);

@JS('chrome.storage.sync.set')
external JSPromise<JSAny?> _chromeStorageSyncSet(JSAny? data);

@JS('chrome.storage.local.get')
external JSPromise<JSObject?> _chromeStorageLocalGet(JSAny? keys);

@JS('chrome.storage.local.set')
external JSPromise<JSAny?> _chromeStorageLocalSet(JSAny? data);

@JS('chrome.tabs.query')
external JSPromise<JSArray<JSObject>> _chromeTabsQuery(JSAny? queryInfo);

@JS('chrome.tabs.sendMessage')
external JSPromise<JSAny?> _chromeTabsSendMessage(int tabId, JSAny? message);

@JS('chrome.tabs.reload')
external JSPromise<JSAny?> _chromeTabsReload(int tabId);

/// Centralized Chrome MV3 API bindings shared across content script,
/// background service worker, and popup.
class ChromeApi {
  ChromeApi._();

  static String? get runtimeId {
    try {
      return _chromeRuntimeId;
    } catch (_) {
      return null;
    }
  }

  static bool isContextValid() {
    final id = runtimeId;
    return id != null && id.isNotEmpty;
  }

  static bool isInvalidatedError(Object err) {
    return err.toString().toLowerCase().contains('extension context invalidated');
  }

  static Future<Object?> sendRuntimeMessage(Map<String, Object?> payload) async {
    final res = await _chromeRuntimeSendMessage(payload.jsify()).toDart;
    return res?.dartify();
  }

  static void addRuntimeMessageListener(
    JSAny? Function(JSAny? message, JSAny? sender, JSFunction sendResponse) listener,
  ) {
    _chromeRuntimeOnMessage(listener.toJS);
  }

  static Future<Map<Object?, Object?>?> syncStorageGet(List<String> keys) async {
    final res = await _chromeStorageSyncGet(keys.jsify()).toDart;
    final raw = res?.dartify();
    return raw is Map ? raw : null;
  }

  static Future<void> syncStorageSet(Map<String, Object?> items) async {
    await _chromeStorageSyncSet(items.jsify()).toDart;
  }

  static Future<Map<Object?, Object?>?> localStorageGet(List<String> keys) async {
    final res = await _chromeStorageLocalGet(keys.jsify()).toDart;
    final raw = res?.dartify();
    return raw is Map ? raw : null;
  }

  static Future<void> localStorageSet(Map<String, Object?> items) async {
    await _chromeStorageLocalSet(items.jsify()).toDart;
  }

  static Future<List<JSObject>> queryTabs(Map<String, Object?> queryInfo) async {
    final arr = await _chromeTabsQuery(queryInfo.jsify()).toDart;
    return arr.toDart;
  }

  static Future<Object?> sendTabMessage(int tabId, Map<String, Object?> payload) async {
    final res = await _chromeTabsSendMessage(tabId, payload.jsify()).toDart;
    return res?.dartify();
  }

  static Future<void> reloadTab(int tabId) async {
    await _chromeTabsReload(tabId).toDart;
  }
}

/// Typed JS `Set` wrapper for O(1) DOM node identity lookups without Dart hash overhead.
@JS('Set')
extension type JsSet._(JSObject _) implements JSObject {
  external factory JsSet();
  external bool has(JSAny? value);
  external JsSet add(JSAny? value);
  external bool delete(JSAny? value);
  external void clear();
  external int get size;
}

/// Safe property readers for untyped JS objects (e.g. HTML5 TextTrack / VTTCue).
class JsProps {
  JsProps._();

  static String readString(JSObject obj, String prop) {
    final val = obj.getProperty<JSAny?>(prop.toJS);
    if (val != null && val.isA<JSString>()) {
      return (val as JSString).toDart;
    }
    return '';
  }

  static int readInt(JSObject obj, String prop) {
    final val = obj.getProperty<JSAny?>(prop.toJS);
    if (val != null && val.isA<JSNumber>()) {
      return (val as JSNumber).toDartInt;
    }
    return 0;
  }

  static double readDouble(JSObject obj, String prop) {
    final val = obj.getProperty<JSAny?>(prop.toJS);
    if (val != null && val.isA<JSNumber>()) {
      return (val as JSNumber).toDartDouble;
    }
    return 0.0;
  }

  static bool readBool(JSObject obj, String prop) {
    final val = obj.getProperty<JSAny?>(prop.toJS);
    return val != null && val.isA<JSBoolean>() && (val as JSBoolean).toDart;
  }

  static JSObject? readObject(JSObject obj, String prop) {
    final val = obj.getProperty<JSAny?>(prop.toJS);
    return (val != null && val.isA<JSObject>()) ? val as JSObject : null;
  }
}
