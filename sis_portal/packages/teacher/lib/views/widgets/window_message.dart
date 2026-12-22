import 'dart:async';

import 'package:flutter/material.dart';

/// Shows [message] above everything on screen, open windows included.
///
/// A SnackBar shown while a window is open is drawn by the page underneath, behind the window,
/// so the button looked as if it did nothing. Use this for every message shown while a window
/// is open. A newer message replaces the one showing; a click on it closes it.
void showWindowMessage(
  BuildContext context,
  String message, {
  bool error = false,
  bool success = false,
  Duration? duration,
}) {
  // Long enough to read: five seconds, more for a long refusal that lists its reasons.
  duration ??= Duration(seconds: (message.length / 15).ceil().clamp(5, 20));
  final overlay = Overlay.maybeOf(context, rootOverlay: true);
  if (overlay == null) return;
  final showing = _showing;
  if (showing != null && showing.mounted) showing.remove();

  late final OverlayEntry entry;
  void close() {
    if (identical(_showing, entry)) _showing = null;
    if (entry.mounted) entry.remove();
  }

  entry = OverlayEntry(
    builder: (_) => _WindowMessage(
      message: message,
      color: error
          ? const Color(0xFFDC2626)
          : success
              ? const Color(0xFF059669)
              : const Color(0xFF1E293B),
      duration: duration!,
      onClose: close,
    ),
  );
  _showing = entry;
  overlay.insert(entry);
}

OverlayEntry? _showing;

class _WindowMessage extends StatefulWidget {
  final String message;
  final Color color;
  final Duration duration;
  final VoidCallback onClose;

  const _WindowMessage({required this.message, required this.color, required this.duration, required this.onClose});

  @override
  State<_WindowMessage> createState() => _WindowMessageState();
}

class _WindowMessageState extends State<_WindowMessage> {
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer(widget.duration, widget.onClose);
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Positioned(
      left: 24,
      right: 24,
      bottom: 24,
      child: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: Material(
              key: const ValueKey('window_message'),
              color: widget.color,
              elevation: 8,
              borderRadius: BorderRadius.circular(8),
              child: InkWell(
                borderRadius: BorderRadius.circular(8),
                onTap: widget.onClose,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                  child: Text(
                    widget.message,
                    style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w500),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
