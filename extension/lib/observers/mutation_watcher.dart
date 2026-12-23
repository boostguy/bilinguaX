import 'dart:async';
import 'dart:js_interop';
import 'package:web/web.dart' as web;

/// Debounced MutationObserver to handle X infinite feeds and live YouTube subtitles.
class MutationWatcher {
  MutationWatcher({
    required this.onMutation,
    this.debounce = const Duration(milliseconds: 220),
  });

  final void Function() onMutation;
  final Duration debounce;

  web.MutationObserver? _observer;
  Timer? _timer;

  bool _isOwnMutation(JSArray<web.MutationRecord> records) {
    final list = records.toDart;
    if (list.isEmpty) return true;
    for (final record in list) {
      final target = record.target;
      if (target is web.Element) {
        if (target.classList.contains('bilinguax-translation') ||
            target.closest('.bilinguax-translation') != null) {
          continue;
        }
        return false;
      }
      final parent = target.parentElement;
      if (parent != null &&
          (parent.classList.contains('bilinguax-translation') ||
              parent.closest('.bilinguax-translation') != null)) {
        continue;
      }
      return false;
    }
    return true;
  }

  void start(web.Node root) {
    stop();

    final callback = ((JSArray<web.MutationRecord> records, web.MutationObserver _obs) {
      if (_isOwnMutation(records)) return;
      if (_timer != null) return;
      _timer = Timer(debounce, () {
        _timer = null;
        onMutation();
      });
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
    _timer?.cancel();
    _timer = null;
    _observer?.disconnect();
    _observer = null;
  }
}
