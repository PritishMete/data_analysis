import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:intl/intl.dart';

import '../../core/auth/supabase_auth_service.dart';
import '../../core/config/backend_origin.dart';

typedef Fields = Map<String, dynamic>;
typedef ExpenseCall = Future<Fields> Function(Fields data);

Future<Fields> expenseRequest(String owner, Fields data) async {
  final session = await InsightFlowSupabaseAuthService.ensureSession();
  if (session == null || session.user.id != owner) return {'error': 'sign_in'};
  final response = await http
      .post(
        Uri.parse('$insightFlowBackendOrigin/v1/authz/personal-expenses'),
        headers: {
          'Authorization': 'Bearer ${session.accessToken}',
          'Content-Type': 'application/json',
        },
        body: jsonEncode(data),
      )
      .timeout(const Duration(seconds: 30));
  if (response.statusCode == 401 ||
      InsightFlowSupabaseAuthService.currentSupabaseUser?.id != owner) {
    return {'error': 'sign_in'};
  }
  final result = jsonDecode(utf8.decode(response.bodyBytes)) as Fields;
  if (response.statusCode != 200 && result['error'] == null) {
    return {'error': 'unavailable'};
  }
  return result;
}

int? parsePaise(String input) {
  final match = RegExp(
    r'^([0-9]{1,9})(?:\.([0-9]{1,2}))?$',
  ).firstMatch(input.trim());
  if (match == null) return null;
  return int.parse(match[1]!) * 100 +
      int.parse((match[2] ?? '').padRight(2, '0'));
}

final _indian = NumberFormat.decimalPattern('en_IN');
String rupees(int value, {bool plain = false}) {
  final whole = value.abs() ~/ 100;
  final fraction = (value.abs() % 100).toString().padLeft(2, '0');
  final number = plain ? '$whole' : _indian.format(whole);
  return '${value < 0 ? '-' : ''}${plain ? '' : '₹'}$number.$fraction';
}

String monthOf(DateTime date) => DateFormat('yyyy-MM', 'en_US').format(date);
String dateOf(DateTime date) => DateFormat('yyyy-MM-dd', 'en_US').format(date);

class Ledger {
  Ledger(this.rows, this.budget, {this.slicePaise});

  // Keep the list, monthly totals and CSV on the same calendar interval.
  // The server's all-months Slice balance remains independent of this view.
  factory Ledger.forMonth(
    List<Fields> rows,
    int budget, {
    required DateTime month,
    required DateTime firstDate,
    int? slicePaise,
  }) {
    final prefix = '${monthOf(month)}-';
    final start = dateOf(firstDate);
    return Ledger(
      rows
          .where((row) {
            final date = row['date'] as String;
            return date.startsWith(prefix) &&
                (date.compareTo(start) >= 0 || isStatement(row));
          })
          .toList(growable: false),
      budget,
      slicePaise: slicePaise,
    );
  }

  // Slice imports use ordered UUIDv8 IDs. Normal app entries use UUIDv4.
  static bool isStatement(Fields row) {
    final id = row['id'] as String? ?? '';
    return book(row) == 'Slice' && id.length == 36 && id[14] == '8';
  }

  List<Fields> get statement {
    final items = rows.where(isStatement).toList()
      ..sort((a, b) => (a['id'] as String).compareTo(b['id'] as String));
    var balance = 0;
    return [
      for (final item in items)
        {
          ...item,
          'balance': balance +=
              (item['kind'] == 'income' ? 1 : -1) * (item['paise'] as int),
        },
    ];
  }

  static String book(Fields row) =>
      row['ledger'] as String? ??
      ((row['category'] as String).startsWith('Slice / ')
          ? 'Slice'
          : 'Personal');

  Ledger forLedger(String? name) => name == null
      ? this
      : Ledger(
          rows.where((row) => book(row) == name).toList(),
          0,
          slicePaise: name == 'Slice' ? slicePaise : null,
        );

  final List<Fields> rows;
  final int budget;
  final int? slicePaise;
  static bool _cashFlow(Fields row) =>
      row['category'] != '${book(row)} / Opening' &&
      row['category'] != '${book(row)} / Transfer';
  int get spent => _total('expense');
  int get income => _total('income');
  int get transfersIn => _transfers('income');
  int get transfersOut => _transfers('expense');
  int _transfers(String kind) => rows
      .where(
        (r) => r['kind'] == kind && r['category'] == '${book(r)} / Transfer',
      )
      .fold<int>(0, (sum, r) => sum + (r['paise'] as int));
  int _total(String kind) => rows
      .where((r) => r['kind'] == kind && _cashFlow(r))
      .fold<int>(0, (sum, r) => sum + (r['paise'] as int));
  List<MapEntry<String, int>> get categories {
    final totals = <String, int>{};
    for (final r in rows.where((r) => r['kind'] == 'expense' && _cashFlow(r))) {
      final key = r['category'] as String;
      totals[key] = (totals[key] ?? 0) + (r['paise'] as int);
    }
    return totals.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
  }

  Uint8List csv() {
    String cell(String text) {
      final safe = RegExp(r'^\s*[=+@-]').hasMatch(text) ? "'$text" : text;
      return '"${safe.replaceAll('"', '""')}"';
    }

    final out = StringBuffer(
      '\uFEFFDate,Type,Category,Description,INR,Ledger\r\n',
    );
    for (final row in rows) {
      out.write(
        '${row['date']},${row['kind']},${cell(row['category'])},${cell(row['description'])},',
      );
      out.write('${rupees(row['paise'], plain: true)},${cell(book(row))}\r\n');
    }
    return Uint8List.fromList(utf8.encode(out.toString()));
  }
}
