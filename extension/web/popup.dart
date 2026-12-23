import 'dart:async';
import 'dart:js_interop';
import 'package:bilinguax/core/logger.dart';
import 'package:bilinguax/models/bilinguax_config.dart';
import 'package:web/web.dart' as web;

@JS('chrome.storage.sync.get')
external JSPromise<JSObject?> _storageGet(JSAny? defaults);

@JS('chrome.storage.sync.set')
external JSPromise<JSAny?> _storageSet(JSAny? data);

@JS('chrome.runtime.sendMessage')
external JSPromise<JSAny?> _runtimeSendMessage(JSAny? payload);

@JS('chrome.tabs.query')
external JSPromise<JSArray<JSObject>> _tabsQuery(JSAny? queryInfo);

@JS('chrome.tabs.sendMessage')
external JSPromise<JSAny?> _tabsSendMessage(int tabId, JSAny? message);

Future<int?> _getActiveTabId() async {
  try {
    final tabs = (await _tabsQuery({'active': true, 'currentWindow': true}.jsify()).toDart).toDart;
    if (tabs.isNotEmpty) {
      final tabMap = tabs.first.dartify();
      if (tabMap is Map && tabMap['id'] is int) {
        return tabMap['id'] as int;
      }
    }
  } catch (err) {
    BilinguaXLogger.error('popup', 'Failed to query active tab', err);
  }
  return null;
}

Future<void> main() async {
  final enabledToggle = web.document.getElementById('enabledToggle') as web.HTMLInputElement;
  final providerSelect = web.document.getElementById('providerSelect') as web.HTMLSelectElement;
  final tagSelect = web.document.getElementById('tagSelect') as web.HTMLSelectElement;
  final minWordsInput = web.document.getElementById('minWordsInput') as web.HTMLInputElement;
  final minWordsValue = web.document.getElementById('minWordsValue') as web.HTMLElement;
  final subtitleSizeInput = web.document.getElementById('subtitleSizeInput') as web.HTMLInputElement;
  final subtitleSizeValue = web.document.getElementById('subtitleSizeValue') as web.HTMLElement;
  final xPostsCheck = web.document.getElementById('xPostsCheck') as web.HTMLInputElement;
  final xSubtitlesCheck = web.document.getElementById('xSubtitlesCheck') as web.HTMLInputElement;
  final ytSubtitlesCheck = web.document.getElementById('ytSubtitlesCheck') as web.HTMLInputElement;
  final mainBodyCheck = web.document.getElementById('mainBodyCheck') as web.HTMLInputElement;
  final skipUiCheck = web.document.getElementById('skipUiCheck') as web.HTMLInputElement;
  final loggingCheck = web.document.getElementById('loggingCheck') as web.HTMLInputElement;
  final actionButton = web.document.getElementById('actionButton') as web.HTMLButtonElement;
  final statusText = web.document.getElementById('statusText') as web.HTMLElement;

  var isTranslated = false;

  void setButtonState(bool translated) {
    isTranslated = translated;
    if (translated) {
      actionButton.textContent = 'Show Origin';
      actionButton.className = 'secondary';
    } else {
      actionButton.textContent = 'Translate';
      actionButton.className = 'primary';
    }
  }

  BilinguaXConfig readFormConfig({required bool enabled}) {
    return BilinguaXConfig(
      enabled: enabled,
      provider: TranslateProvider.fromId(providerSelect.value),
      appendTag: AppendTag.fromTag(tagSelect.value),
      minWords: int.tryParse(minWordsInput.value) ?? 5,
      translateXPosts: xPostsCheck.checked,
      translateXSubtitles: xSubtitlesCheck.checked,
      translateYouTubeSubtitles: ytSubtitlesCheck.checked,
      translateMainBody: mainBodyCheck.checked,
      skipUiComponents: skipUiCheck.checked,
      enableLogging: loggingCheck.checked,
      subtitleFontSize: int.tryParse(subtitleSizeInput.value) ?? 24,
    );
  }

  final stored = await _storageGet(const BilinguaXConfig().toMap().jsify()).toDart;
  final raw = stored?.dartify();
  final config = raw is Map ? BilinguaXConfig.fromMap(raw) : const BilinguaXConfig();

  BilinguaXLogger.enabled = config.enableLogging;
  BilinguaXLogger.info(
    'popup',
    'Opened popup: provider=${config.provider.id} tag=<${config.appendTag.tagName}> '
        'minWords=${config.minWords} auto=${config.enabled} logging=${config.enableLogging}',
  );

  enabledToggle.checked = config.enabled;
  providerSelect.value = config.provider.id;
  tagSelect.value = config.appendTag.tagName;
  minWordsInput.value = config.minWords.toString();
  minWordsValue.textContent = '${config.minWords} words';
  subtitleSizeInput.value = config.subtitleFontSize.toString();
  subtitleSizeValue.textContent = '${config.subtitleFontSize}px';
  xPostsCheck.checked = config.translateXPosts;
  xSubtitlesCheck.checked = config.translateXSubtitles;
  ytSubtitlesCheck.checked = config.translateYouTubeSubtitles;
  mainBodyCheck.checked = config.translateMainBody;
  skipUiCheck.checked = config.skipUiComponents;
  loggingCheck.checked = config.enableLogging;

  setButtonState(false);

  // Sync button state with the active tab if it already has injected translations.
  final initialTabId = await _getActiveTabId();
  if (initialTabId != null) {
    try {
      final statusRes = await _tabsSendMessage(
        initialTabId,
        {'action': 'getStatus'}.jsify(),
      ).toDart;
      final statusMap = statusRes?.dartify();
      if (statusMap is Map && statusMap['ok'] == true) {
        final alreadyTranslated = statusMap['translated'] == true;
        final count = statusMap['count'] is int ? statusMap['count'] as int : 0;
        setButtonState(alreadyTranslated);
        if (alreadyTranslated) {
          statusText.textContent = '$count blocks translated on this tab.';
        }
        BilinguaXLogger.info('popup', 'Active tab status: translated=$alreadyTranslated count=$count');
      }
    } catch (err) {
      BilinguaXLogger.warn('popup', 'Could not read active tab status: $err');
    }
  }

  minWordsInput.addEventListener(
    'input',
    ((web.Event _event) {
      minWordsValue.textContent = '${minWordsInput.value} words';
    }).toJS,
  );

  subtitleSizeInput.addEventListener(
    'input',
    ((web.Event _event) {
      subtitleSizeValue.textContent = '${subtitleSizeInput.value}px';
    }).toJS,
  );

  Future<void> syncSubtitleSize() async {
    final size = int.tryParse(subtitleSizeInput.value) ?? 24;
    await _storageSet(readFormConfig(enabled: enabledToggle.checked).toMap().jsify()).toDart;
    final tabId = await _getActiveTabId();
    if (tabId != null) {
      try {
        await _tabsSendMessage(
          tabId,
          {'action': 'setSubtitleSize', 'subtitleFontSize': size}.jsify(),
        ).toDart;
      } catch (_) {
        // Ignore restricted browser tabs.
      }
    }
    BilinguaXLogger.info('popup', 'Subtitle font size updated to ${size}px');
  }

  subtitleSizeInput.addEventListener(
    'change',
    ((web.Event _event) {
      unawaited(syncSubtitleSize());
    }).toJS,
  );

  Future<void> syncLoggingFlag() async {
    final enabled = loggingCheck.checked;
    BilinguaXLogger.enabled = enabled;
    await _storageSet(readFormConfig(enabled: enabledToggle.checked).toMap().jsify()).toDart;
    try {
      await _runtimeSendMessage({'action': 'setLogging', 'enableLogging': enabled}.jsify()).toDart;
    } catch (_) {
      // Background worker may wake on next message.
    }
    final tabId = await _getActiveTabId();
    if (tabId != null) {
      try {
        await _tabsSendMessage(
          tabId,
          {'action': 'setLogging', 'enableLogging': enabled}.jsify(),
        ).toDart;
      } catch (_) {
        // Ignore restricted browser tabs without content script.
      }
    }
    statusText.textContent = enabled ? 'Diagnostic logging enabled.' : 'Diagnostic logging disabled.';
    BilinguaXLogger.info('popup', 'Diagnostic logging turned on.');
  }

  loggingCheck.addEventListener(
    'change',
    ((web.Event _event) {
      unawaited(syncLoggingFlag());
    }).toJS,
  );

  Future<void> toggleTranslateOrOrigin() async {
    actionButton.disabled = true;
    try {
      final tabId = await _getActiveTabId();
      if (tabId == null) {
        statusText.textContent = 'No active tab found.';
        return;
      }

      if (isTranslated) {
        statusText.textContent = 'Restoring original text...';
        BilinguaXLogger.info('popup', 'Sending showOrigin to tab $tabId');
        final res = await _tabsSendMessage(
          tabId,
          {'action': 'showOrigin'}.jsify(),
        ).toDart;
        final map = res?.dartify();
        final cleared = map is Map && map['cleared'] is int ? map['cleared'] as int : 0;
        setButtonState(false);
        statusText.textContent = cleared > 0
            ? 'Restored original ($cleared removed).'
            : 'Showing original text.';
        BilinguaXLogger.info('popup', 'Show Origin completed: cleared=$cleared');
        return;
      }

      final updated = readFormConfig(enabled: enabledToggle.checked);
      BilinguaXLogger.enabled = updated.enableLogging;
      await _storageSet(updated.toMap().jsify()).toDart;

      try {
        await _runtimeSendMessage(
          {'action': 'setLogging', 'enableLogging': updated.enableLogging}.jsify(),
        ).toDart;
      } catch (_) {
        // Background worker wakes automatically on translate calls.
      }

      statusText.textContent = 'Translating tab...';
      BilinguaXLogger.info(
        'popup',
        'Sending translate to tab $tabId (provider=${updated.provider.id}, minWords=${updated.minWords})',
      );

      final res = await _tabsSendMessage(
        tabId,
        {'action': 'translate', 'config': updated.toMap()}.jsify(),
      ).toDart;
      final map = res?.dartify();
      if (map is Map && map['ok'] == true) {
        final count = map['count'] is int ? map['count'] as int : 0;
        setButtonState(count > 0);
        statusText.textContent = count > 0
            ? 'Translated $count blocks.'
            : 'No eligible text found.';
        BilinguaXLogger.info('popup', 'Translate completed: count=$count');
      } else {
        final err = map is Map ? map['error'] : 'Unknown response';
        statusText.textContent = 'Translation failed: $err';
        BilinguaXLogger.warn('popup', 'Translate failed response: $map');
      }
    } catch (err) {
      final msg = err.toString().toLowerCase();
      if (msg.contains('receiving end does not exist') ||
          msg.contains('extension context invalidated') ||
          msg.contains('could not establish connection')) {
        statusText.textContent = 'Refresh this tab once to connect BilinguaX.';
      } else {
        statusText.textContent = 'Reload this page or check console.';
      }
      BilinguaXLogger.error('popup', 'Action button failed', err);
    } finally {
      actionButton.disabled = false;
    }
  }

  actionButton.addEventListener(
    'click',
    ((web.Event _event) {
      unawaited(toggleTranslateOrOrigin());
    }).toJS,
  );
}
