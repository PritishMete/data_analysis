import 'package:web/web.dart' as web;

const _key = 'insightflow.navigation.v1';

// Session storage survives a hard refresh, but remains local to this tab.
// Browser storage can be disabled; in that case navigation remains usable.
String? readNavigationSnapshot() {
  try {
    return web.window.sessionStorage.getItem(_key);
  } catch (_) {
    return null;
  }
}

void writeNavigationSnapshot(String? value) {
  try {
    if (value == null) {
      web.window.sessionStorage.removeItem(_key);
    } else {
      web.window.sessionStorage.setItem(_key, value);
    }
  } catch (_) {
    // Persistence is optional and must not interrupt the application.
  }
}
