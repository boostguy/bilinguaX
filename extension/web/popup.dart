import 'dart:async';
import 'dart:js_interop';
import 'package:bilinguax/models/bilinguax_config.dart';
import 'package:web/web.dart' as web;

@JS('chrome.storage.sync.get')
external JSPromise<JSObject?> _storageGet(JSAny? defaults);

@JS('chrome.storage.sync.set')
external JSPromise<JSAny?> _storageSet(JSAny? data);

@JS('chrome.tabs.query')
external JSPromise<JSArray<JSObject>> _tabsQuery(JSAny? queryInfo);

@JS('chrome.tabs.sendMessage')
external JSPromise<JSAny?> _tabsSendMessage(int tabId, JSAny? message);

Future<void> main() async {
  final enabledToggle = web.document.getElementById('enabledToggle') as web.HTMLInputElement;
  final providerSelect = web.document.getElementById('providerSelect') as web.HTMLSelectElement;
  final tagSelect = web.document.getElementById('tagSelect') as web.HTMLSelectElement;
  final minWordsInput = web.document.getElementById('minWordsInput') as web.HTMLInputElement;
  final minWordsValue = web.document.getElementById('minWordsValue') as web.HTMLElement;
  final xPostsCheck = web.document.getElementById('xPostsCheck') as web.HTMLInputElement;
  final xSubtitlesCheck = web.document.getElementById('xSubtitlesCheck') as web.HTMLInputElement;
  final ytSubtitlesCheck = web.document.getElementById('ytSubtitlesCheck') as web.HTMLInputElement;
  final mainBodyCheck = web.document.getElementById('mainBodyCheck') as web.HTMLInputElement;
  final skipUiCheck = web.document.getElementById('skipUiCheck') as web.HTMLInputElement;
  final saveButton = web.document.getElementById('saveButton') as web.HTMLButtonElement;
  final statusText = web.document.getElementById('statusText') as web.HTMLElement;

  final stored = await _storageGet(const BilinguaXConfig().toMap().jsify()).toDart;
  final raw = stored?.dartify();
  final config = raw is Map ? BilinguaXConfig.fromMap(raw) : const BilinguaXConfig();

  enabledToggle.checked = config.enabled;
  providerSelect.value = config.provider.id;
  tagSelect.value = config.appendTag.tagName;
  minWordsInput.value = config.minWords.toString();
  minWordsValue.textContent = '${config.minWords} words';
  xPostsCheck.checked = config.translateXPosts;
  xSubtitlesCheck.checked = config.translateXSubtitles;
  ytSubtitlesCheck.checked = config.translateYouTubeSubtitles;
  mainBodyCheck.checked = config.translateMainBody;
  skipUiCheck.checked = config.skipUiComponents;

  minWordsInput.addEventListener(
    'input',
    ((web.Event _event) {
      minWordsValue.textContent = '${minWordsInput.value} words';
    }).toJS,
  );

  Future<void> applySettings() async {
    final updated = BilinguaXConfig(
      enabled: enabledToggle.checked,
      provider: TranslateProvider.fromId(providerSelect.value),
      appendTag: AppendTag.fromTag(tagSelect.value),
      minWords: int.tryParse(minWordsInput.value) ?? 5,
      translateXPosts: xPostsCheck.checked,
      translateXSubtitles: xSubtitlesCheck.checked,
      translateYouTubeSubtitles: ytSubtitlesCheck.checked,
      translateMainBody: mainBodyCheck.checked,
      skipUiComponents: skipUiCheck.checked,
    );

    await _storageSet(updated.toMap().jsify()).toDart;
    final tabs = (await _tabsQuery({'active': true, 'currentWindow': true}.jsify()).toDart).toDart;
    if (tabs.isNotEmpty) {
      final tabMap = tabs.first.dartify();
      if (tabMap is Map && tabMap['id'] is int) {
        await _tabsSendMessage(
          tabMap['id'] as int,
          {'action': 'configUpdated', 'config': updated.toMap()}.jsify(),
        ).toDart;
      }
    }
    statusText.textContent = 'Applied to active tab.';
  }

  saveButton.addEventListener(
    'click',
    ((web.Event _event) {
      unawaited(applySettings());
    }).toJS,
  );
}
