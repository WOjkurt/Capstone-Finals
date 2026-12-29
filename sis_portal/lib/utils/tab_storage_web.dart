import 'package:web/web.dart' as web;

String? readTabStorage(String key) {
  try {
    return web.window.sessionStorage.getItem(key);
  } catch (_) {
    return null; // storage switched off in this browser
  }
}

void writeTabStorage(String key, String value) {
  try {
    web.window.sessionStorage.setItem(key, value);
  } catch (_) {}
}
