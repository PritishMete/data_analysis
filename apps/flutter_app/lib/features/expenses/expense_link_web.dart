import 'dart:js_interop';

import 'package:web/web.dart' as web;

bool get expensePageVisible => !web.document.hidden;
bool get expensePageOnline => web.window.navigator.onLine;

void Function() watchExpenseExit(void Function() lock) {
  final handler = ((web.Event _) => lock()).toJS;
  web.window.addEventListener('offline', handler);
  web.window.addEventListener('pagehide', handler);
  return () {
    web.window.removeEventListener('offline', handler);
    web.window.removeEventListener('pagehide', handler);
  };
}

// OAuth returns to the site root. Remember only the navigation intent in
// this tab, never a credential, email, grant or expense record.
bool expenseLinkPending() {
  final direct = Uri.base.queryParameters['personal'] == 'expenses';
  const name = 'insightflow.pendingExpenseLink';
  try {
    final storage = web.window.sessionStorage;
    final now = DateTime.now().millisecondsSinceEpoch;
    final until = int.tryParse(storage.getItem(name) ?? '') ?? 0;
    storage.removeItem(name);
    if (direct) storage.setItem(name, '${now + 600000}');
    return direct || until > now;
  } catch (_) {
    return direct;
  }
}

void clearExpenseLink() {
  try {
    web.window.sessionStorage.removeItem('insightflow.pendingExpenseLink');
    final uri = Uri.base;
    if (uri.queryParameters['personal'] == 'expenses') {
      final query = {...uri.queryParameters}..remove('personal');
      web.window.history.replaceState(
        null,
        '',
        uri.replace(queryParameters: query).toString(),
      );
    }
  } catch (_) {
    // Private storage might be disabled. No records are stored here.
  }
}
