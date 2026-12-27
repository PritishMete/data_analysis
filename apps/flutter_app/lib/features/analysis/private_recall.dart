import 'dart:convert';
import 'package:http/http.dart' as http;
import '../../core/auth/authenticated_http.dart';
import '../../core/config/backend_origin.dart';

const descriptions = {
  'missing': 'check missing values',
  'shape': 'count rows and columns',
  'shape_missing': 'count rows and columns and check missing values',
  'duplicates': 'check duplicates',
  'deduplicate': 'remove duplicates',
  'median': 'fill missing values with the median',
  'mean': 'fill missing values with the mean',
  'mode': 'fill missing values with the mode',
  'filter': 'filter data',
  'sort': 'sort data',
  'pivot': 'create a pivot table',
};

String? managedShapeAnswer(String query, Object? rows, int columns) {
  if (rows is! num || rows < 0 || columns <= 0) return null;
  if (!RegExp(r'^(?:how many|count) rows and columns(?: are there)?[?.]?$', caseSensitive: false)
      .hasMatch(query.trim())) return null;
  return '${rows.toInt()} rows · $columns columns';
}

String? memoryIntent(String query) {
  final q = query.toLowerCase();
  if (q.contains('fill')) {
    for (final method in ['median', 'mean', 'mode']) {
      if (RegExp('\\b$method\\b').hasMatch(q)) return method;
    }
  }
  final missing = RegExp(r'mis+ing|missng|null values').hasMatch(q);
  if (RegExp(r'\b(rows|rws)\b').hasMatch(q) && q.contains('col')) {
    return missing ? 'shape_missing' : 'shape';
  }
  if (missing) return 'missing';
  if (q.contains('duplicate')) {
    return q.contains('remove') ? 'deduplicate' : 'duplicates';
  }
  for (final action in ['filter', 'sort', 'pivot']) {
    if (q.contains(action)) return action;
  }
  return null;
}

String? recallRequest(String query) {
  final q = query.toLowerCase().trim();
  if (q == '/forget') return 'clear';
  if (q == '/memory' ||
      RegExp(
        r'what (did|have) i (ask|request|tell)|previous question|first question|last question|do you remember|what test label|what did i ask you to remember',
      ).hasMatch(q)) {
    return q;
  }
  return null;
}

String? memoryNote(String query) {
  final match = RegExp(r'^remember(?: this)?(?: note| label)?\s*[:\-]?\s*(.+)$', caseSensitive: false)
      .firstMatch(query.trim());
  return match?.group(1)?.trim();
}

Uri get _uri => Uri.parse('$insightFlowBackendOrigin/v2/conversation-memory');
Future<void> _pending = Future.value();
bool _failed = false;

Future<void> rememberIntent(String label) {
  if (!descriptions.containsKey(label)) return Future.value();
  final workspace = insightFlowWorkspaceId;
  final headers = authHeaders().then<Map<String, String>?>(
    (h) => h,
    onError: (_) => null,
  );
  return _pending = _pending.then((_) async {
    try {
      final h = await headers;
      if (h == null || h['X-InsightFlow-Workspace-ID'] != workspace) return;
      final response = await http
          .post(
            _uri,
            headers: {...h, 'Content-Type': 'application/json'},
            body: jsonEncode({'intent': label}),
          )
          .timeout(const Duration(seconds: 12));
      _failed = response.statusCode != 204;
    } catch (_) {
      _failed = true;
    }
  });
}

Future<void> rememberNote(String note) async {
  final workspace = insightFlowWorkspaceId;
  try {
    final h = await authHeaders();
    if (h['X-InsightFlow-Workspace-ID'] != workspace) return;
    await http.post(_uri, headers: {...h, 'Content-Type': 'application/json'},
        body: jsonEncode({'note': note})).timeout(const Duration(seconds: 12));
  } catch (_) {}
}

Future<String> readMemory(String request) async {
  const unavailable =
      'Conversation memory is unavailable. Your local data is unchanged.';
  final workspace = insightFlowWorkspaceId;
  try {
    final headers = await authHeaders();
    await _pending;
    if (workspace != insightFlowWorkspaceId ||
        headers['X-InsightFlow-Workspace-ID'] != workspace)
      return unavailable;
    if (request == 'clear') {
      final result = await http
          .delete(_uri, headers: headers)
          .timeout(const Duration(seconds: 12));
      if (result.statusCode != 204) return unavailable;
      _failed = false;
      return 'Cleared your saved chat summaries for this workspace.';
    }
    final response = await http
        .get(_uri, headers: headers)
        .timeout(const Duration(seconds: 12));
    if (workspace != insightFlowWorkspaceId || response.statusCode != 200)
      return unavailable;
    final items = (jsonDecode(response.body) as List)
        .map((r) => Map<String, dynamic>.from(r as Map));
    return describeMemory(request, items, _failed);
  } catch (_) {
    return unavailable;
  }
}

String describeMemory(String request, Iterable<Map<String, dynamic>> items, bool incomplete) {
  final topic = memoryIntent(request);
  final notes = items.map((item) => item['note']?.toString()).whereType<String>();
  if (notes.isNotEmpty && (request.contains('remember') || request.contains('label') || request.contains('tell'))) {
    return '${incomplete ? 'The latest request may be missing. ' : ''}You asked me to remember: ${notes.first}.';
  }
  final matching = items.map((item) => item['intent']?.toString())
      .whereType<String>()
      .map((key) => descriptions[key])
      .whereType<String>()
      .where((s) => topic == null || s.contains(descriptions[topic]!));
  final warning = incomplete ? 'The latest request may be missing. ' : '';
  if (matching.isEmpty)
    return '${warning}No matching saved request in this workspace.';
  final selection = request == '/memory'
      ? matching.take(10)
      : [request.contains('first') ? matching.last : matching.first];
  return '${warning}You asked to ${selection.join('; ')}.';
}
