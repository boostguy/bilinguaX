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

class _ActiveTabInfo {
  const _ActiveTabInfo({required this.id, required this.hostname});
  final int id;
  final String hostname;
}

Future<_ActiveTabInfo?> _getActiveTab() async {
  try {
    final tabs = (await _tabsQuery({'active': true, 'currentWindow': true}.jsify()).toDart).toDart;
    if (tabs.isNotEmpty) {
      final tabMap = tabs.first.dartify();
      if (tabMap is Map && tabMap['id'] is int) {
        final rawUrl = tabMap['url'] is String ? tabMap['url'] as String : '';
        var host = '';
        if (rawUrl.startsWith('http://') || rawUrl.startsWith('https://')) {
          host = BilinguaXConfig.normalizeDomain(rawUrl);
        }
        return _ActiveTabInfo(id: tabMap['id'] as int, hostname: host);
      }
    }
  } catch (err) {
    BilinguaXLogger.error('popup', 'Failed to query active tab', err);
  }
  return null;
}

Future<void> main() async {
  final policyBadge = web.document.getElementById('policyBadge') as web.HTMLElement;
  final siteHostEl = web.document.getElementById('siteHost') as web.HTMLElement;
  final whitelistBtn = web.document.getElementById('whitelistBtn') as web.HTMLButtonElement;
  final blacklistBtn = web.document.getElementById('blacklistBtn') as web.HTMLButtonElement;
  final providerSelect = web.document.getElementById('providerSelect') as web.HTMLSelectElement;
  final targetLangSelect = web.document.getElementById('targetLangSelect') as web.HTMLSelectElement;
  final minWordsInput = web.document.getElementById('minWordsInput') as web.HTMLInputElement;
  final minWordsValue = web.document.getElementById('minWordsValue') as web.HTMLElement;
  final subtitleSizeInput = web.document.getElementById('subtitleSizeInput') as web.HTMLInputElement;
  final subtitleSizeValue = web.document.getElementById('subtitleSizeValue') as web.HTMLElement;
  final skipUiCheck = web.document.getElementById('skipUiCheck') as web.HTMLInputElement;
  final loggingCheck = web.document.getElementById('loggingCheck') as web.HTMLInputElement;
  final whitelistInput = web.document.getElementById('whitelistInput') as web.HTMLTextAreaElement;
  final blacklistInput = web.document.getElementById('blacklistInput') as web.HTMLTextAreaElement;
  final saveRulesBtn = web.document.getElementById('saveRulesBtn') as web.HTMLButtonElement;
  final actionButton = web.document.getElementById('actionButton') as web.HTMLButtonElement;
  final statusText = web.document.getElementById('statusText') as web.HTMLElement;
  final statsSummaryText = web.document.getElementById('statsSummaryText') as web.HTMLElement;
  final statApiRequests = web.document.getElementById('statApiRequests') as web.HTMLElement;
  final statCacheHits = web.document.getElementById('statCacheHits') as web.HTMLElement;
  final statHitRate = web.document.getElementById('statHitRate') as web.HTMLElement;
  final statHitBreakdown = web.document.getElementById('statHitBreakdown') as web.HTMLElement;
  final statCharsSent = web.document.getElementById('statCharsSent') as web.HTMLElement;
  final statProviders = web.document.getElementById('statProviders') as web.HTMLElement;
  final statCacheStored = web.document.getElementById('statCacheStored') as web.HTMLElement;
  final statErrors = web.document.getElementById('statErrors') as web.HTMLElement;
  final resetStatsBtn = web.document.getElementById('resetStatsBtn') as web.HTMLButtonElement;

  int readStatInt(Map<Object?, Object?> map, String key) {
    final val = map[key];
    if (val is int) return val;
    if (val is num) return val.toInt();
    return 0;
  }

  String formatCompact(int n) {
    if (n >= 10000) return '${(n / 1000).toStringAsFixed(1)}k';
    final s = n.toString();
    if (s.length <= 3) return s;
    final buf = StringBuffer();
    for (var i = 0; i < s.length; i++) {
      if (i > 0 && (s.length - i) % 3 == 0) buf.write(',');
      buf.write(s[i]);
    }
    return buf.toString();
  }

  void renderDailyStats(Map<Object?, Object?> payload) {
    final stats = payload['stats'];
    if (stats is! Map) return;
    final api = readStatInt(stats, 'apiRequests');
    final hits = readStatInt(stats, 'cacheHits');
    final rate = readStatInt(stats, 'hitRatePercent');
    final shortHits = readStatInt(stats, 'shortCacheHits');
    final longHits = readStatInt(stats, 'longCacheHits');
    final chars = readStatInt(stats, 'charsSent');
    final google = readStatInt(stats, 'googleRequests');
    final bing = readStatInt(stats, 'bingRequests');
    final errors = readStatInt(stats, 'errors');
    final shortStored = readStatInt(payload, 'shortCacheSize');
    final longStored = readStatInt(payload, 'longCacheSize');

    statsSummaryText.textContent = '$api API · $rate% hit';
    statApiRequests.textContent = formatCompact(api);
    statCacheHits.textContent = formatCompact(hits);
    statHitRate.textContent = '$rate%';
    statHitBreakdown.textContent = '$shortHits / $longHits';
    statCharsSent.textContent = formatCompact(chars);
    statProviders.textContent = '$google / $bing';
    statCacheStored.textContent = '$shortStored S · $longStored L';
    statErrors.textContent = errors.toString();
    statErrors.className = errors > 0 ? 'mono stat-err' : 'mono';
  }

  Future<void> refreshDailyStats() async {
    try {
      final res = await _runtimeSendMessage({'action': 'getDailyStats'}.jsify()).toDart;
      final map = res?.dartify();
      if (map is Map && map['ok'] == true) {
        renderDailyStats(map);
      }
    } catch (_) {
      // Background worker may not be awake yet.
    }
  }

  var isTranslated = false;
  var currentHost = '';
  int? activeTabId;
  var config = const BilinguaXConfig();

  BilinguaXConfig readFormConfig() {
    return config.copyWith(
      provider: TranslateProvider.fromId(providerSelect.value),
      targetLanguage: TargetLanguage.fromId(targetLangSelect.value),
      minWords: int.tryParse(minWordsInput.value) ?? 5,
      skipUiComponents: skipUiCheck.checked,
      enableLogging: loggingCheck.checked,
      subtitleFontSize: int.tryParse(subtitleSizeInput.value) ?? 24,
      whitelistDomains: BilinguaXConfig.parseDomainList(whitelistInput.value),
      blacklistDomains: BilinguaXConfig.parseDomainList(blacklistInput.value),
    );
  }

  DomainPolicy currentPolicy() {
    if (currentHost.isEmpty) return DomainPolicy.manual;
    return config.resolveDomainPolicy(currentHost);
  }

  void syncPolicyUi() {
    final policy = currentPolicy();
    siteHostEl.textContent = currentHost.isNotEmpty ? currentHost : 'Unsupported tab';
    whitelistBtn.disabled = currentHost.isEmpty;
    blacklistBtn.disabled = currentHost.isEmpty;

    whitelistBtn.className = policy == DomainPolicy.whitelisted
        ? 'chip-btn active-whitelist'
        : 'chip-btn';
    blacklistBtn.className = policy == DomainPolicy.blacklisted
        ? 'chip-btn active-blacklist'
        : 'chip-btn';

    switch (policy) {
      case DomainPolicy.whitelisted:
        policyBadge.textContent = 'Whitelisted';
        policyBadge.className = 'badge badge-whitelisted';
      case DomainPolicy.blacklisted:
        policyBadge.textContent = 'Blacklisted';
        policyBadge.className = 'badge badge-blacklisted';
      case DomainPolicy.manual:
        policyBadge.textContent = 'Manual';
        policyBadge.className = 'badge badge-manual';
    }
  }

  void setButtonState(bool translated) {
    isTranslated = translated;
    final policy = currentPolicy();
    if (policy == DomainPolicy.blacklisted) {
      actionButton.textContent = 'Blocked (Blacklisted)';
      actionButton.className = 'primary blocked';
      actionButton.disabled = true;
      return;
    }

    actionButton.disabled = false;
    if (translated) {
      actionButton.textContent = 'Show Origin';
      actionButton.className = 'secondary';
    } else {
      actionButton.textContent = 'Translate';
      actionButton.className = 'primary';
    }
  }

  void applyConfigToForm(BilinguaXConfig next) {
    config = next;
    providerSelect.value = config.provider.id;
    targetLangSelect.value = config.targetLanguage.id;
    minWordsInput.value = config.minWords.toString();
    minWordsValue.textContent = '${config.minWords} words';
    subtitleSizeInput.value = config.subtitleFontSize.toString();
    subtitleSizeValue.textContent = '${config.subtitleFontSize}px';
    skipUiCheck.checked = config.skipUiComponents;
    loggingCheck.checked = config.enableLogging;
    whitelistInput.value = config.whitelistDomains.join('\n');
    blacklistInput.value = config.blacklistDomains.join('\n');
    syncPolicyUi();
    setButtonState(isTranslated);
  }

  final stored = await _storageGet(const BilinguaXConfig().toMap().jsify()).toDart;
  final raw = stored?.dartify();
  final loaded = raw is Map ? BilinguaXConfig.fromMap(raw) : const BilinguaXConfig();

  BilinguaXLogger.enabled = loaded.enableLogging;
  applyConfigToForm(loaded);
  unawaited(refreshDailyStats());

  final tab = await _getActiveTab();
  if (tab != null) {
    activeTabId = tab.id;
    currentHost = tab.hostname;
    syncPolicyUi();
    setButtonState(false);

    if (currentPolicy() == DomainPolicy.blacklisted) {
      statusText.textContent = 'Translation disabled on this domain.';
    } else {
      try {
        final statusRes = await _tabsSendMessage(
          tab.id,
          {'action': 'getStatus'}.jsify(),
        ).toDart;
        final statusMap = statusRes?.dartify();
        if (statusMap is Map && statusMap['ok'] == true) {
          if (currentHost.isEmpty && statusMap['hostname'] is String) {
            currentHost = BilinguaXConfig.normalizeDomain(statusMap['hostname'] as String);
            syncPolicyUi();
          }
          final alreadyTranslated = statusMap['translated'] == true;
          final count = statusMap['count'] is int ? statusMap['count'] as int : 0;
          setButtonState(alreadyTranslated);
          if (alreadyTranslated) {
            statusText.textContent = '$count blocks translated on this tab.';
          } else if (currentPolicy() == DomainPolicy.manual) {
            statusText.textContent = 'Click Translate when you want to translate this site.';
          }
          BilinguaXLogger.info(
            'popup',
            'Active tab status: host=$currentHost policy=${currentPolicy().id} translated=$alreadyTranslated count=$count',
          );
        }
      } catch (err) {
        BilinguaXLogger.warn('popup', 'Could not read active tab status: $err');
      }
    }
  }

  Future<void> persistAndNotifyConfig(BilinguaXConfig next, {String? message}) async {
    applyConfigToForm(next);
    BilinguaXLogger.enabled = next.enableLogging;
    await _storageSet(next.toMap().jsify()).toDart;

    String? overrideStatus;
    if (activeTabId != null) {
      try {
        final res = await _tabsSendMessage(
          activeTabId,
          {'action': 'configUpdated', 'config': next.toMap()}.jsify(),
        ).toDart;
        final map = res?.dartify();
        if (map is Map && map['ok'] == true) {
          final translated = map['translated'] == true;
          final count = map['count'] is int ? map['count'] as int : 0;
          final failed = map['failed'] is int ? map['failed'] as int : 0;
          final err = map['error']?.toString();
          setButtonState(translated);
          if (count == 0 && failed > 0) {
            overrideStatus = 'Translation failed: ${err ?? 'API error'}';
          }
        } else if (map is Map && map['ok'] == false && map['blocked'] != true) {
          setButtonState(false);
          final err = map['error']?.toString();
          overrideStatus = 'Translation failed: ${err ?? 'API error'}';
        }
      } catch (_) {
        // Tab may be a restricted chrome:// page or need a refresh.
      }
    }

    if (overrideStatus != null) {
      statusText.textContent = overrideStatus;
    } else if (message != null) {
      statusText.textContent = message;
    }
  }

  Future<void> toggleCurrentSite(DomainPolicy target) async {
    if (currentHost.isEmpty) return;
    final current = currentPolicy();

    final nextWhitelist = List<String>.from(config.whitelistDomains)
      ..removeWhere((rule) => BilinguaXConfig.matchesDomain(currentHost, rule));
    final nextBlacklist = List<String>.from(config.blacklistDomains)
      ..removeWhere((rule) => BilinguaXConfig.matchesDomain(currentHost, rule));

    String msg;
    if (target == DomainPolicy.whitelisted) {
      if (current == DomainPolicy.whitelisted) {
        msg = '$currentHost moved to manual translate.';
      } else {
        nextWhitelist.add(currentHost);
        msg = '$currentHost whitelisted (auto-translate).';
      }
    } else {
      if (current == DomainPolicy.blacklisted) {
        msg = '$currentHost removed from blacklist.';
      } else {
        nextBlacklist.add(currentHost);
        msg = '$currentHost blacklisted (never translate).';
      }
    }

    final next = readFormConfig().copyWith(
      whitelistDomains: nextWhitelist,
      blacklistDomains: nextBlacklist,
    );
    await persistAndNotifyConfig(next, message: msg);
  }

  whitelistBtn.addEventListener(
    'click',
    ((web.Event _event) {
      unawaited(toggleCurrentSite(DomainPolicy.whitelisted));
    }).toJS,
  );

  blacklistBtn.addEventListener(
    'click',
    ((web.Event _event) {
      unawaited(toggleCurrentSite(DomainPolicy.blacklisted));
    }).toJS,
  );

  saveRulesBtn.addEventListener(
    'click',
    ((web.Event _event) {
      final next = readFormConfig();
      unawaited(
        persistAndNotifyConfig(
          next,
          message:
              'Saved (${next.whitelistDomains.length} whitelist, ${next.blacklistDomains.length} blacklist).',
        ),
      );
    }).toJS,
  );

  targetLangSelect.addEventListener(
    'change',
    ((web.Event _event) {
      final next = readFormConfig();
      statusText.textContent = 'Switching to ${next.targetLanguage.label}...';
      unawaited(() async {
        await persistAndNotifyConfig(
          next,
          message: 'Target language: ${next.targetLanguage.label}.',
        );
        unawaited(refreshDailyStats());
      }());
    }).toJS,
  );

  providerSelect.addEventListener(
    'change',
    ((web.Event _event) {
      final next = readFormConfig();
      statusText.textContent = 'Switching to ${next.provider.label}...';
      unawaited(() async {
        await persistAndNotifyConfig(
          next,
          message: 'Translate API: ${next.provider.label}.',
        );
        unawaited(refreshDailyStats());
      }());
    }).toJS,
  );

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
    config = readFormConfig().copyWith(subtitleFontSize: size);
    await _storageSet(config.toMap().jsify()).toDart;
    if (activeTabId != null) {
      try {
        await _tabsSendMessage(
          activeTabId,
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
    config = readFormConfig().copyWith(enableLogging: enabled);
    await _storageSet(config.toMap().jsify()).toDart;
    try {
      await _runtimeSendMessage({'action': 'setLogging', 'enableLogging': enabled}.jsify()).toDart;
    } catch (_) {
      // Background worker may wake on next message.
    }
    if (activeTabId != null) {
      try {
        await _tabsSendMessage(
          activeTabId,
          {'action': 'setLogging', 'enableLogging': enabled}.jsify(),
        ).toDart;
      } catch (_) {
        // Ignore restricted browser tabs.
      }
    }
    statusText.textContent = enabled ? 'Diagnostic logging enabled.' : 'Diagnostic logging disabled.';
    BilinguaXLogger.info('popup', 'Diagnostic logging updated: $enabled');
  }

  loggingCheck.addEventListener(
    'change',
    ((web.Event _event) {
      unawaited(syncLoggingFlag());
    }).toJS,
  );

  Future<void> toggleTranslateOrOrigin() async {
    if (currentPolicy() == DomainPolicy.blacklisted) {
      statusText.textContent = 'Domain is blacklisted; translation disabled.';
      setButtonState(false);
      return;
    }

    actionButton.disabled = true;
    try {
      final tabId = activeTabId ?? (await _getActiveTab())?.id;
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

      final updated = readFormConfig();
      config = updated;
      BilinguaXLogger.enabled = updated.enableLogging;
      await _storageSet(updated.toMap().jsify()).toDart;
      syncPolicyUi();

      if (currentPolicy() == DomainPolicy.blacklisted) {
        setButtonState(false);
        statusText.textContent = 'Domain is blacklisted; translation disabled.';
        return;
      }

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
        'Sending translate to tab $tabId (provider=${updated.provider.id}, target=${updated.targetLanguage.id}, minWords=${updated.minWords})',
      );

      final res = await _tabsSendMessage(
        tabId,
        {'action': 'translate', 'config': updated.toMap()}.jsify(),
      ).toDart;
      final map = res?.dartify();
      if (map is Map && map['ok'] == true) {
        final count = map['count'] is int ? map['count'] as int : 0;
        final failed = map['failed'] is int ? map['failed'] as int : 0;
        final skippedChinese = map['skippedChinese'] is int ? map['skippedChinese'] as int : 0;
        final err = map['error']?.toString();
        setButtonState(count > 0);
        if (count > 0 && failed > 0) {
          statusText.textContent = 'Translated $count blocks ($failed failed).';
        } else if (count > 0) {
          statusText.textContent = 'Translated $count blocks.';
        } else if (failed > 0) {
          statusText.textContent = 'Translation failed: ${err ?? 'API error'}';
        } else if (skippedChinese > 0) {
          statusText.textContent = 'No translatable text found (already Chinese).';
        } else {
          statusText.textContent = 'No eligible text found.';
        }
        BilinguaXLogger.info(
          'popup',
          'Translate completed: count=$count failed=$failed skippedChinese=$skippedChinese',
        );
        unawaited(refreshDailyStats());
      } else if (map is Map && map['blocked'] == true) {
        setButtonState(false);
        statusText.textContent = 'Domain is blacklisted; translation disabled.';
      } else {
        setButtonState(false);
        final err = map is Map ? map['error'] : 'Unknown response';
        statusText.textContent = 'Translation failed: $err';
        BilinguaXLogger.warn('popup', 'Translate failed response: $map');
        unawaited(refreshDailyStats());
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
      if (currentPolicy() != DomainPolicy.blacklisted) {
        actionButton.disabled = false;
      }
    }
  }

  actionButton.addEventListener(
    'click',
    ((web.Event _event) {
      unawaited(toggleTranslateOrOrigin());
    }).toJS,
  );

  resetStatsBtn.addEventListener(
    'click',
    ((web.Event _event) {
      unawaited(() async {
        try {
          final res = await _runtimeSendMessage({'action': 'resetDailyStats'}.jsify()).toDart;
          final map = res?.dartify();
          if (map is Map && map['ok'] == true) {
            renderDailyStats(map);
            statusText.textContent = 'Daily stats reset.';
          }
        } catch (_) {
          statusText.textContent = 'Could not reset stats.';
        }
      }());
    }).toJS,
  );
}
