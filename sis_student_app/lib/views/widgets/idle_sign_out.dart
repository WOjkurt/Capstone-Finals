import 'dart:async';

import 'package:clock/clock.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Where the time of the student's last activity is kept, so a tab the browser reloads still knows it.
abstract class LastActivityStore {
  Future<DateTime?> read();
  Future<void> write(DateTime at);
}

/// Keeps the last activity in the browser's local storage. A failure only means the time is not
/// remembered across a reload; the running check still works.
class PrefsLastActivityStore implements LastActivityStore {
  static const _key = 'student_last_activity_ms';

  @override
  Future<DateTime?> read() async {
    try {
      final ms = (await SharedPreferences.getInstance()).getInt(_key);
      return ms == null ? null : DateTime.fromMillisecondsSinceEpoch(ms);
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> write(DateTime at) async {
    try {
      await (await SharedPreferences.getInstance()).setInt(_key, at.millisecondsSinceEpoch);
    } catch (_) {}
  }
}

/// Signs the student out after a while with no taps, clicks, scrolls or typing, so a school lab computer
/// left open does not show their information to the next person.
///
/// It compares the clock with the time of the last activity rather than counting down, because a
/// countdown stops while the computer sleeps and starts again when the browser reloads the tab.
class IdleSignOut extends StatefulWidget {
  final Duration timeout;
  final VoidCallback onTimeout;
  final Widget child;

  /// Remembers the last activity across a reload. Null keeps it in memory only.
  final LastActivityStore? store;

  /// The sign-in was brought back by the browser, so the last activity may be older than this page.
  final bool restored;

  /// How often the clock is checked while the page is open. Short, so that a student who wakes the
  /// computer and looks straight at the page sees the sign-in screen, not their records.
  final Duration checkEvery;

  const IdleSignOut({
    super.key,
    required this.timeout,
    required this.onTimeout,
    required this.child,
    this.store,
    this.restored = false,
    this.checkEvery = const Duration(seconds: 1),
  });

  @override
  State<IdleSignOut> createState() => _IdleSignOutState();
}

class _IdleSignOutState extends State<IdleSignOut> with WidgetsBindingObserver {
  late DateTime _last;
  DateTime? _saved;
  Timer? _ticker;
  bool _active = false;
  bool _signedOut = false;

  @override
  void initState() {
    super.initState();
    _last = clock.now();
    HardwareKeyboard.instance.addHandler(_onKey);
    WidgetsBinding.instance.addObserver(this);
    _ticker = Timer.periodic(widget.checkEvery, (_) => _check());
    if (widget.restored && widget.store != null) {
      widget.store!.read().then((stored) {
        if (!mounted) return;
        // A click since the page opened is newer than anything stored.
        if (stored != null && !_active && stored.isBefore(_last)) _last = stored;
        _check();
        if (!_signedOut) _save();
      });
    } else {
      _save();
    }
  }

  @override
  void dispose() {
    _ticker?.cancel();
    HardwareKeyboard.instance.removeHandler(_onKey);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _check();
  }

  bool _onKey(KeyEvent event) {
    _touch();
    return false; // never swallow the key
  }

  void _touch() {
    if (_signedOut) return;
    // Back after the limit: the next tap must not count as activity before the check sees it.
    if (_check()) return;
    _active = true;
    _last = clock.now();
    // Pointer moves arrive many times a second; storing once every few seconds is enough.
    if (_saved == null || _last.difference(_saved!) >= const Duration(seconds: 5)) _save();
  }

  void _save() {
    _saved = _last;
    widget.store?.write(_last);
  }

  /// Signs out when the limit has passed. Returns whether it did.
  bool _check() {
    if (_signedOut || !mounted) return _signedOut;
    if (clock.now().difference(_last) < widget.timeout) return false;
    _signedOut = true;
    _ticker?.cancel();
    widget.onTimeout();
    return true;
  }

  @override
  Widget build(BuildContext context) => Listener(
        behavior: HitTestBehavior.translucent,
        onPointerDown: (_) => _touch(),
        onPointerSignal: (PointerSignalEvent _) => _touch(),
        onPointerMove: (_) => _touch(),
        // Moving the mouse is not activity, but it is a sign someone is back: check at once.
        onPointerHover: (_) => _check(),
        child: widget.child,
      );
}
