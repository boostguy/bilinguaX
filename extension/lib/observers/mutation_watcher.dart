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

  void start(web.Node root) {
    stop();

    final callback = ((JSArray<web.MutationRecord> _records, web.MutationObserver _obs) {
      _timer?.cancel();
      _timer = Timer(debounce, onMutation);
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
