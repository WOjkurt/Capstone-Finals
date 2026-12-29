import '../utils/tab_storage_stub.dart' if (dart.library.js_interop) '../utils/tab_storage_web.dart';

/// When this tab last had somebody signed in. A browser can bring a closed tab back with its sign-in
/// still in it; this tells a refresh, seconds later, from a tab reopened the next morning.
abstract class LastSeen {
  DateTime? read();
  void write(DateTime at);
}

/// Kept in the tab's own storage, beside the sign-in it belongs to.
class TabLastSeen implements LastSeen {
  static const _key = 'portal_last_seen_ms';

  @override
  DateTime? read() {
    final ms = int.tryParse(readTabStorage(_key) ?? '');
    return ms == null ? null : DateTime.fromMillisecondsSinceEpoch(ms);
  }

  @override
  void write(DateTime at) => writeTabStorage(_key, '${at.millisecondsSinceEpoch}');
}
