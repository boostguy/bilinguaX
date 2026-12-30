import 'dart:async';
import 'dart:js_interop';
import 'package:web/web.dart' as web;

/// Adaptive debounced MutationObserver with a max-wait ceiling and an optional
/// synchronous pre-paint hook for newly added non-own DOM elements.
///
/// Coalesces rapid bursts of SPA / virtualizer DOM churn (e.g. while scrolling X)
/// without starving live feeds or subtitles, ignores mutations originating from
/// BilinguaX's own injected translation nodes, and lets callers synchronously
/// restore cached translations on remounted virtualizer cells before paint.
class MutationWatcher {
  MutationWatcher({
    required this.onMutation,
    this.onNodesAdded,
    this.debounce = const Duration(milliseconds: 220),
    this.maxWait = const Duration(milliseconds: 600),
  });

  final void Function() onMutation;

  /// Optional synchronous microtask callback invoked immediately when non-own
  /// elements are inserted into the DOM (before layout/paint and before debounce).
  final void Function(List<web.Element> addedElements)? onNodesAdded;

  final Duration debounce;
  final Duration maxWait;

  web.MutationObserver? _observer;
  Timer? _debounceTimer;
  Timer? _maxWaitTimer;
  bool _inSyncCallback = false;

  bool _isOwnNode(web.Node? node) {
    if (node == null) return false;
    final el = node.nodeType == web.Node.ELEMENT_NODE
        ? node as web.Element
        : node.parentElement;
    if (el == null) return false;
    return el.classList.contains('bilinguax-translation') ||
        el.closest('.bilinguax-translation') != null;
  }

  /// Inspects [records], collecting any newly inserted non-own `Element`s into
  /// [addedElements], and returns true if EVERY record belonged strictly to
  /// BilinguaX's own translation nodes.
  bool _processRecords(
    JSArray<web.MutationRecord> records,
    List<web.Element> addedElements,
  ) {
    final list = records.toDart;
    if (list.isEmpty) return true;
    var allOwn = true;
    for (final record in list) {
      if (_isOwnNode(record.target)) continue;

      if (record.type == 'childList') {
        final added = record.addedNodes;
        final removed = record.removedNodes;
        if (added.length > 0 || removed.length > 0) {
          var recordAllOwn = true;
          for (var i = 0; i < added.length; i++) {
            final item = added.item(i);
            if (!_isOwnNode(item)) {
              recordAllOwn = false;
              if (item != null && item.nodeType == web.Node.ELEMENT_NODE) {
                addedElements.add(item as web.Element);
              }
            }
          }
          for (var i = 0; i < removed.length; i++) {
            if (!_isOwnNode(removed.item(i))) {
              recordAllOwn = false;
              break;
            }
          }
          if (recordAllOwn) continue;
        }
      }
      allOwn = false;
    }
    return allOwn;
  }

  void _fire() {
    _debounceTimer?.cancel();
    _debounceTimer = null;
    _maxWaitTimer?.cancel();
    _maxWaitTimer = null;
    onMutation();
  }

  void _schedule() {
    _debounceTimer?.cancel();
    _debounceTimer = Timer(debounce, _fire);
    _maxWaitTimer ??= Timer(maxWait, _fire);
  }

  void start(web.Node root) {
    stop();

    final callback = ((JSArray<web.MutationRecord> records, web.MutationObserver _obs) {
      if (_inSyncCallback) return;
      final addedElements = <web.Element>[];
      if (_processRecords(records, addedElements)) return;

      if (addedElements.isNotEmpty && onNodesAdded != null) {
        _inSyncCallback = true;
        try {
          onNodesAdded!(addedElements);
        } finally {
          _inSyncCallback = false;
        }
      }
      _schedule();
    }).toJS;

    _observer = web.MutationObserver(callback)
      ..observe(
        root,
        web.MutationObserverInit(
          childList: true,
          subtree: true,
          characterData: true,
        ),
      );
  }

  void stop() {
    _debounceTimer?.cancel();
    _debounceTimer = null;
    _maxWaitTimer?.cancel();
    _maxWaitTimer = null;
    _observer?.disconnect();
    _observer = null;
  }
}
