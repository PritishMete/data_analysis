import '../auth/swipe_actions.dart';
import '../auth/workspace_refresh.dart';
import 'dart:async';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../../core/auth/supabase_auth_service.dart';
import '../../core/interop/office_host.dart';
import 'entry_editor.dart';
import 'expense_link_stub.dart'
    if (dart.library.js_interop) 'expense_link_web.dart';
import 'ledger.dart';

const _blue = Color(0xff96c4ff);
const _muted = Color(0xffb0bcd1);
const _green = Color(0xff73e2c4);
const _peach = Color(0xffffb5a2);

class ExpensesButton extends StatelessWidget {
  const ExpensesButton({super.key, this.labelled = false, this.iconColor});
  final Color? iconColor;
  final bool labelled;
  static void open(BuildContext context) {
    if (!kIsWeb || isRunningInsideOffice) return;
    final user = InsightFlowSupabaseAuthService.currentSupabaseUser;
    if (user == null) return;
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (ctx) => PersonalExpensesScreen(
          key: ValueKey(user.id),
          owner: user.id,
          accountCreatedAt: user.createdAt,
          onExit: () => Navigator.pop(ctx),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!kIsWeb || isRunningInsideOffice) return const SizedBox.shrink();
    final icon = Icon(
      Icons.account_balance_wallet_outlined,
      color: iconColor ?? _blue,
    );
    return labelled
        ? TextButton.icon(
            onPressed: () => open(context),
            icon: icon,
            label: const Text('My expenses'),
          )
        : IconButton(
            tooltip: 'My expenses',
            onPressed: () => open(context),
            icon: icon,
          );
  }
}

class PersonalExpensesScreen extends StatefulWidget {
  const PersonalExpensesScreen({
    super.key,
    required this.owner,
    required this.accountCreatedAt,
    required this.onExit,
    this.call,
    this.now,
  });
  final String owner;
  final String? accountCreatedAt;
  final VoidCallback onExit;
  final ExpenseCall? call;
  final DateTime Function()? now;
  @override
  State<PersonalExpensesScreen> createState() => _SheetState();
}

class _SheetState extends State<PersonalExpensesScreen>
    with WidgetsBindingObserver {
  final _code = TextEditingController();
  int? _codeDigits;
  String? _challenge, _grant, _error;
  Timer? _timer;
  late final VoidCallback _stopWatching;
  bool _foreground = true, _renewing = false, _renewable = false;
  bool _testing = false;
  DateTime? _deadline;
  late final DateTime? _firstDate;
  late DateTime _month;
  bool get _firstMonth => DateUtils.isSameMonth(_month, _firstDate);
  Ledger? _ledger;
  String? _selectedBook;
  Map<String, String> _topics = {};
  final _topicName = TextEditingController();
  bool _addingTopic = false;
  Map<String, int> _balances = {};
  Ledger? get _view => _ledger?.forLedger(_selectedBook);
  Fields? _editing;
  bool _budget = false, _busy = false;
  int _generation = 0;
  DateTime get _now => widget.now?.call() ?? DateTime.now();
  int get _remaining => _deadline?.difference(_now).inSeconds ?? 0;
  Future<Fields> _send(Fields data) =>
      widget.call?.call(data) ?? expenseRequest(widget.owner, data);

  void _requestCode() {
    _run({
      'action': 'request',
      'variable_digits': true,
      if (_challenge == null) 'accept_session': true,
    });
  }

  @override
  void initState() {
    super.initState();
    // Match the local calendar used for expense dates, including near midnight.
    final created = DateTime.tryParse(widget.accountCreatedAt ?? '')?.toLocal();
    _firstDate = created == null ? null : DateUtils.dateOnly(created);
    final today = _now;
    _month = DateUtils.addMonthsToMonthDate(
      created != null && created.isAfter(today) ? created : today,
      0,
    );
    WidgetsBinding.instance.addObserver(this);
    _stopWatching = watchExpenseExit(() {
      if (mounted && (_grant != null || _busy || _challenge != null)) {
        _lock('The sheet was closed or went offline. Request a new code.');
      }
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground =
        state == AppLifecycleState.resumed ||
        state == AppLifecycleState.inactive;
    if (state == AppLifecycleState.detached) {
      _lock();
    } else if (_foreground) {
      unawaited(_maintainAccess());
    }
  }

  // Renew the session without reading entries, refreshing the form or moving
  // keyboard focus. Hidden tabs stop renewing and expire on the server.
  Future<void> _maintainAccess() async {
    final grant = _grant;
    if (!mounted || grant == null) return;
    if (_remaining <= 0 || !expensePageOnline) {
      _lock('Session ended. Request a new code.');
      return;
    }
    if (!_renewable ||
        !_foreground ||
        !expensePageVisible ||
        _renewing ||
        _remaining > 120 ||
        ModalRoute.of(context)?.isCurrent == false) {
      return;
    }
    final generation = _generation;
    final start = _now;
    _renewing = true;
    try {
      final reply = await _send({'action': 'renew', 'grant': grant});
      if (!mounted || generation != _generation) return;
      if (reply['error'] == 'locked' ||
          reply['error'] == 'sign_in' ||
          !expensePageOnline ||
          _remaining <= 0) {
        _lock('Session ended. Request a new code.');
      } else if (reply['error'] == null && reply['seconds'] is int) {
        _deadline = start.add(Duration(seconds: reply['seconds'] as int));
      }
    } catch (_) {
      // A brief service error can retry on the next tick, never past expiry.
      if (mounted && generation == _generation && !expensePageOnline) {
        _lock('Offline. Request a new code when you reconnect.');
      }
    } finally {
      if (generation == _generation) _renewing = false;
    }
  }

  void _revoke(String? key) {
    if (key != null) {
      unawaited(
        _send({
          'action': 'lock',
          'grant': key,
        }).then<void>((_) {}, onError: (Object _) {}),
      );
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _stopWatching();
    _timer?.cancel();
    _revoke(_grant);
    _topicName.dispose();
    _code.dispose();
    super.dispose();
  }

  void _lock([String? reason]) {
    _timer?.cancel();
    _revoke(_grant);
    _code.clear();
    setState(() {
      _generation++;
      _renewing = _renewable = false;
      _testing = false;
      _challenge = _grant = null;
      _deadline = null;
      _ledger = null;
      _topics = {};
      _topicName.clear();
      _addingTopic = false;
      _selectedBook = null;
      _balances = {};
      _editing = null;
      _busy = false;
      _error = reason;
    });
  }

  Future<void> _run(Fields input, {DateTime? target}) async {
    if (_busy) return;
    if (_grant != null && _remaining <= 0) {
      _lock();
      return;
    }
    final generation = _generation;
    final month = target ?? _month;
    final firstDate = _firstDate;
    if (firstDate == null ||
        month.isBefore(DateTime(firstDate.year, firstDate.month))) {
      return;
    }
    final start = _now;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final response = await _send({
        ...input,
        if (_grant != null) ...{'grant': _grant, 'month': monthOf(month)},
      });
      if (!mounted || generation != _generation) {
        _revoke(response['grant']);
        return;
      }
      final error = response['error'];
      if (error == 'sign_in' ||
          error == 'locked' ||
          (_grant != null && _remaining <= 0)) {
        _lock(
          error == 'sign_in'
              ? 'Sign in again to continue.'
              : 'Sheet locked. Request a new code.',
        );
        return;
      }
      if (error != null) {
        _error =
            const {
              'wait':
                  'Wait a minute before resending. You can request up to five codes per hour.',
              'invalid_code':
                  'Incorrect or expired code. Check the latest email.',
              'refresh':
                  'The entry changed. Refresh the month before editing again.',
              'invalid': 'Check the date, description and amount.',
              'month_full': 'This month already has 5,000 entries.',
            }[error] ??
            'Service unavailable. Try again shortly.';
        if (error == 'invalid' && input['action'] == 'create_topic') {
          _error = 'Choose another name using up to 24 letters, numbers or hyphens.';
        }
        if (error == 'refresh') _editing = null;
        return;
      }
      switch (input['action']) {
        case 'request' when response['testing'] != true:
          _code.clear();
          _challenge = null;
          _codeDigits = null;
          // The original eight-digit API omitted the field. Never guess a
          // length when a newer API supplied an unsupported value.
          final digits = response.containsKey('digits')
              ? response['digits']
              : 8;
          if (digits is! int || !const {6, 8, 9, 10}.contains(digits)) {
            _error =
                'This code length is unsupported. Refresh the page and request a new code.';
            return;
          }
          _codeDigits = digits;
          _challenge = response['challenge'] as String;
        case 'request':
        case 'verify':
          _code.clear();
          _challenge = null;
          _testing = response['testing'] == true;
          _grant = response['grant'] as String;
          _deadline = start.add(Duration(seconds: response['seconds'] as int));
          _renewable = response['renewable'] == true;
          _timer = Timer.periodic(
            const Duration(seconds: 15),
            (_) => unawaited(_maintainAccess()),
          );
          _busy = false;
          await _run({'action': 'list'});
        default:
          final rows = (response['entries'] as List).cast<Fields>();
          _balances = (response['balances'] as Map? ?? {}).cast<String, int>();
          _topics = (response['topics'] as Map? ?? {}).cast<String, String>();
          if (input['action'] == 'create_topic') {
            final selected = response['selected_topic'];
            if (selected is! String || !_topics.containsKey(selected)) {
              _error = 'Could not confirm this topic. Refresh the month to check.';
              return;
            }
            _selectedBook = selected;
            _addingTopic = false;
            _topicName.clear();
          }
          _ledger = Ledger.forMonth(
            rows,
            response['budget'] as int,
            month: month,
            firstDate: firstDate,
            slicePaise: response['slice_paise'] as int?,
          );
          _editing = null;
          _month = month;
      }
    } catch (_) {
      if (mounted && generation == _generation) {
        _error = _grant == null
            ? 'Could not connect. Try again.'
            : 'The response did not arrive. Refresh to check what was saved.';
      }
    } finally {
      if (mounted && generation == _generation) setState(() => _busy = false);
    }
  }

  Widget _panel(Widget child) => Container(
    width: double.infinity,
    padding: const EdgeInsets.all(20),
    decoration: BoxDecoration(
      color: const Color(0xff162033),
      borderRadius: BorderRadius.circular(20),
      border: Border.all(color: const Color(0xff2b3951)),
    ),
    child: child,
  );

  Widget _unlock() {
    final sent = _challenge != null;
    void verify() {
      if (_code.text.length == _codeDigits) {
        _run({'action': 'verify', 'challenge': _challenge, 'code': _code.text});
      }
    }

    return _panel(
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.lock_outline_rounded, color: _blue, size: 34),
          const SizedBox(height: 22),
          Text(
            sent ? 'Check your email' : 'Unlock your expense sheet',
            style: const TextStyle(fontSize: 23, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 12),
          Text(
            sent
                ? 'Enter the $_codeDigits-digit code from the latest email in this tab within five minutes.'
                : 'Continue to open your private sheet. We’ll email you a code if verification is needed.',
            style: const TextStyle(color: _muted, height: 1.5),
          ),
          const SizedBox(height: 22),
          if (sent) ...[
            TextField(
              controller: _code,
              keyboardType: TextInputType.number,
              autofillHints: const [AutofillHints.oneTimeCode],
              maxLength: _codeDigits,
              // A longer paste must never be silently shortened and submitted.
              maxLengthEnforcement: MaxLengthEnforcement.none,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              onChanged: (_) => setState(() {}),
              onSubmitted: (_) => verify(),
              decoration: const InputDecoration(labelText: 'Email code'),
            ),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: _busy || _code.text.length != _codeDigits
                    ? null
                    : verify,
                child: const Text('Unlock sheet'),
              ),
            ),
            TextButton(
              onPressed: _busy ? null : _requestCode,
              child: const Text('Send a new code'),
            ),
          ] else
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: _busy ? null : _requestCode,
                icon: const Icon(Icons.lock_open_outlined),
                label: const Text('Open sheet'),
              ),
            ),
        ],
      ),
    );
  }

  void _edit(Fields item, {bool budget = false}) => setState(() {
    _editing = item;
    _budget = budget;
    _error = null;
  });
  Future<void> _export() async {
    if (_remaining <= 0) {
      _lock();
      return;
    }
    try {
      await FilePicker.platform.saveFile(
        fileName: 'expenses-${monthOf(_month)}.csv',
        bytes: _view!.csv(),
      );
    } catch (_) {
      if (mounted && _grant != null) {
        setState(() => _error = 'Could not save the CSV on this device.');
      }
    }
  }

  Widget _amount(String label, int amount, Color color) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(label, style: const TextStyle(color: _muted)),
      const SizedBox(height: 4),
      FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(
          rupees(amount),
          style: TextStyle(
            fontWeight: FontWeight.w600,
            fontSize: 20,
            color: color,
          ),
        ),
      ),
    ],
  );

  Future<void> _createTopic() async {
    final name = _topicName.text.trim().replaceAll(RegExp(r' +'), ' ');
    if (!RegExp(r'^[A-Za-z][A-Za-z0-9 -]{0,23}$').hasMatch(name)) {
      setState(() {
        _error = 'Start with a letter. Use up to 24 letters, digits, spaces or hyphens.';
      });
      return;
    }
    await _run({'action': 'create_topic', 'ledger': name});
  }

  Widget _topicControls() {
    final shortcut = _topics[_selectedBook];
    if (!_addingTopic) {
      return Row(
        children: [
          Expanded(
            child: Text(
              shortcut ?? 'Only your topics appear here.',
              style: const TextStyle(color: _muted, fontSize: 13),
            ),
          ),
          TextButton.icon(
            onPressed: _busy ? null : () => setState(() => _addingTopic = true),
            icon: const Icon(Icons.add, size: 18),
            label: const Text('New topic'),
          ),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          controller: _topicName,
          enabled: !_busy,
          autofocus: true,
          maxLength: 24,
          textCapitalization: TextCapitalization.words,
          onSubmitted: (_) => _createTopic(),
          decoration: const InputDecoration(
            labelText: 'Topic name',
            helperText: 'Private to your account',
            border: OutlineInputBorder(),
          ),
        ),
        Wrap(
          alignment: WrapAlignment.end,
          spacing: 8,
          children: [
            TextButton(
              onPressed: _busy
                  ? null
                  : () => setState(() {
                      _addingTopic = false;
                      _topicName.clear();
                      _error = null;
                    }),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: _busy ? null : _createTopic,
              child: const Text('Create topic'),
            ),
          ],
        ),
        const SizedBox(height: 12),
      ],
    );
  }

  Widget _bookPicker() {
    final names = <String>{
      ..._topics.keys,
      ..._balances.keys,
      ..._ledger!.rows.map(Ledger.book),
      ?_selectedBook,
    };
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: DropdownButtonFormField<String>(
        key: ValueKey(_selectedBook ?? ''),
        initialValue: _selectedBook ?? '',
        dropdownColor: const Color(0xff182338),
        isExpanded: true,
        decoration: const InputDecoration(
          labelText: 'Topic',
          prefixIcon: Icon(Icons.account_balance_wallet_outlined),
          border: OutlineInputBorder(),
        ),
        items: [
          const DropdownMenuItem(value: '', child: Text('All ledgers')),
          for (final name in names)
            DropdownMenuItem(
              value: name,
              child: Text(name, overflow: TextOverflow.ellipsis),
            ),
        ],
        onChanged: _busy
            ? null
            : (name) => setState(() {
                _selectedBook = name == '' ? null : name;
              }),
      ),
    );
  }

  List<Widget> _overview(Ledger sheet) {
    final spent = sheet.spent, income = sheet.income, budget = sheet.budget;
    final incoming = sheet.transfersIn, outgoing = sheet.transfersOut;
    final categories = sheet.categories;
    return [
      _panel(
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Net this month', style: TextStyle(color: _muted)),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                rupees(income - spent),
                style: const TextStyle(
                  fontSize: 34,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            const SizedBox(height: 20),
            Row(
              children: [
                Expanded(child: _amount('Income', income, _green)),
                const SizedBox(width: 12),
                Expanded(child: _amount('Expenses', spent, _peach)),
              ],
            ),
            if (incoming > 0 || outgoing > 0) ...[
              const SizedBox(height: 16),
              Row(
                children: [
                  if (incoming > 0)
                    Expanded(child: _amount('Transfers in', incoming, _blue)),
                  if (incoming > 0 && outgoing > 0) const SizedBox(width: 12),
                  if (outgoing > 0)
                    Expanded(child: _amount('Transfers out', outgoing, _blue)),
                ],
              ),
            ],
            if (_selectedBook != null ||
                (_balances.isEmpty && sheet.slicePaise != null)) ...[
              const Divider(height: 32),
              _amount(
                '${_selectedBook ?? 'Slice'} balance · all months',
                _balances[_selectedBook] ?? sheet.slicePaise ?? 0,
                _blue,
              ),
              const SizedBox(height: 6),
              const Text(
                'From saved entries. Opening balances and transfers are excluded from monthly income and spending.',
                style: TextStyle(color: _muted, fontSize: 13, height: 1.4),
              ),
            ],
            if (_selectedBook == null && _balances.isNotEmpty) ...[
              const Divider(height: 32),
              const Text(
                'Ledger balances · all months',
                style: TextStyle(color: _muted),
              ),
              for (final item in _balances.entries)
                Material(
                  type: MaterialType.transparency,
                  child: ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(item.key),
                    trailing: Text(
                      rupees(item.value),
                      style: const TextStyle(color: _blue),
                    ),
                    onTap: _busy
                        ? null
                        : () => setState(() => _selectedBook = item.key),
                  ),
                ),
            ],
            if (_selectedBook == null) ...[
              const Divider(height: 32),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      budget == 0
                          ? 'Monthly budget'
                          : spent > budget
                          ? 'Over budget'
                          : 'Left to spend',
                      style: const TextStyle(color: _muted),
                    ),
                  ),
                  TextButton(
                    onPressed: _busy
                        ? null
                        : () => _edit({
                            if (budget > 0) 'paise': budget,
                          }, budget: true),
                    child: Text(budget > 0 ? 'Edit budget' : 'Set budget'),
                  ),
                ],
              ),
              if (budget > 0) ...[
                Text('${rupees((budget - spent).abs())} of ${rupees(budget)}'),
                const SizedBox(height: 10),
                LinearProgressIndicator(
                  value: (spent / budget).clamp(0.0, 1.0),
                  minHeight: 8,
                  borderRadius: BorderRadius.circular(6),
                  color: spent > budget ? _peach : _blue,
                ),
              ],
            ],
          ],
        ),
      ),
      if (categories.isNotEmpty) ...[
        const SizedBox(height: 16),
        _panel(
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Spending by category',
                style: TextStyle(fontWeight: FontWeight.w600, fontSize: 17),
              ),
              for (final e in categories) ...[
                const SizedBox(height: 16),
                Row(
                  children: [
                    Expanded(child: Text(e.key)),
                    const SizedBox(width: 8),
                    Flexible(child: Text(rupees(e.value))),
                  ],
                ),
                const SizedBox(height: 6),
                LinearProgressIndicator(
                  value: e.value / spent,
                  minHeight: 6,
                  borderRadius: BorderRadius.circular(4),
                  color: _green,
                ),
              ],
            ],
          ),
        ),
      ],
    ];
  }

  bool _manageEntries = false;

  Widget _statement(List<Fields> items) {
    Widget amount(int value, Color color) => Text(
      rupees(value),
      style: TextStyle(
        color: color,
        fontFeatures: const [FontFeature.tabularFigures()],
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 20),
        const Text(
          'Slice statement',
          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18),
        ),
        const SizedBox(height: 6),
        Text(
          'Closing balance ${rupees(items.last['balance'])}',
          style: const TextStyle(color: _green),
        ),
        const Text(
          'Swipe across for details. Transfers are shown separately from spending.',
          style: TextStyle(color: _muted),
        ),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: DataTable(
            columnSpacing: 16,
            horizontalMargin: 4,
            dataRowMinHeight: 38,
            dataRowMaxHeight: 44,
            columns: const [
              DataColumn(label: Text('Date')),
              DataColumn(label: Text('Debit'), numeric: true),
              DataColumn(label: Text('Credit'), numeric: true),
              DataColumn(label: Text('Balance'), numeric: true),
              DataColumn(label: Text('Details')),
            ],
            rows: [
              for (final item in items)
                DataRow(
                  cells: [
                    DataCell(
                      Text(
                        DateFormat(
                          'dd MMM',
                          'en_US',
                        ).format(DateTime.parse(item['date'])),
                      ),
                    ),
                    DataCell(
                      item['kind'] == 'expense' &&
                              item['category'] != 'Slice / Opening'
                          ? amount(item['paise'], _peach)
                          : const Text('—'),
                    ),
                    DataCell(
                      item['kind'] == 'income' &&
                              item['category'] != 'Slice / Opening'
                          ? amount(item['paise'], _green)
                          : const Text('—'),
                    ),
                    DataCell(amount(item['balance'], Colors.white)),
                    DataCell(Text(item['description'])),
                  ],
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _sheet(Ledger sheet, double width) {
    final statement = sheet.statement;
    final overview = Column(children: _overview(sheet));
    final rows = _panel(
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Entries (${sheet.rows.length})',
                  style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              IconButton(
                tooltip: 'Save this month as a CSV',
                onPressed: sheet.rows.isEmpty || _busy ? null : _export,
                icon: const Icon(Icons.download_outlined),
              ),
            ],
          ),
          FilledButton.icon(
            onPressed: _busy
                ? null
                : () => _edit({'ledger': _selectedBook ?? 'Personal'}),
            icon: const Icon(Icons.add),
            label: const Text('Add entry'),
          ),
          if (statement.isNotEmpty) ...[
            TextButton(
              onPressed: () => setState(() => _manageEntries = !_manageEntries),
              child: Text(_manageEntries ? 'Show statement' : 'Manage entries'),
            ),
            if (!_manageEntries) _statement(statement),
          ],
          if (sheet.rows.isEmpty)
            const Padding(
              padding: EdgeInsets.only(top: 24, bottom: 12),
              child: Text(
                'No entries this month. Add an expense or income to get started.',
                style: TextStyle(color: _muted, height: 1.5),
              ),
            ),
          for (final row in sheet.rows.where((row) => _manageEntries || !Ledger.isStatement(row)))
            SwipeActions(
              key: ValueKey(row['id']),
              right: 'Edit',
              left: 'Delete…',
              onRight: () {
                if (!_busy) _edit(row);
              },
              onLeft: () async {
                if (_busy ||
                    !await holdConfirmation(
                      context,
                      'Delete ${row['description']}?',
                      'Hold to delete entry',
                    )) {
                  return;
                }
                if (mounted && !_busy && _editing == null) {
                  await _run({
                    'action': 'remove',
                    'id': row['id'],
                    'revision': row['revision'],
                  });
                }
              },
              child: InkWell(
                onTap: _busy ? null : () => _edit(row),
                child: Container(
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  decoration: const BoxDecoration(
                    border: Border(
                      bottom: BorderSide(color: Color(0xff2b3951)),
                    ),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        flex: 3,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              row['description'],
                              style: const TextStyle(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            Text(
                              "${row['date'].toString().substring(8)} · ${Ledger.book(row)} · ${row['category']}",
                              style: const TextStyle(
                                color: _muted,
                                fontSize: 13,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 12),
                      Flexible(
                        flex: 2,
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            "${row['kind'] == 'income' ? '+' : '−'}${rupees(row['paise'])}",
                            style: TextStyle(
                              color: row['kind'] == 'income' ? _green : _peach,
                            ),
                          ),
                        ),
                      ),
                      const Icon(Icons.chevron_right, color: _muted, size: 18),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
    if (width < 740) {
      return Column(children: [overview, const SizedBox(height: 16), rows]);
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(flex: 4, child: overview),
        const SizedBox(width: 20),
        Expanded(flex: 6, child: rows),
      ],
    );
  }

  Widget _body(BuildContext context) {
    final open = _grant != null;
    final width = MediaQuery.sizeOf(context).width;
    return Scaffold(
      backgroundColor: const Color(0xff0c1321),
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        leading: IconButton(
          onPressed: widget.onExit,
          tooltip: 'Close sheet',
          icon: const Icon(Icons.arrow_back),
        ),
        title: const Text('My expenses', style: TextStyle(fontSize: 18)),
        actions: open
            ? [
                IconButton(
                  tooltip: 'Lock now',
                  onPressed: _lock,
                  icon: const Icon(Icons.lock_outline),
                ),
              ]
            : null,
      ),
      body: SafeArea(
        child: Align(
          alignment: Alignment.topCenter,
          child: WorkspaceRefresh(
            onRefresh: open && _editing == null ? () => _run({'action': 'list'}) : null,
            child: SingleChildScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            key: ValueKey(
              !open
                  ? 'locked'
                  : _editing == null
                  ? monthOf(_month)
                  : 'editor',
            ),
            padding: EdgeInsets.fromLTRB(16, open ? 8 : 48, 16, 40),
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: open && _editing == null ? 1040 : 440,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (_busy) const LinearProgressIndicator(),
                  if (_error != null)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: Text(
                        _error!,
                        style: const TextStyle(color: _peach),
                      ),
                    ),
                  if (_firstDate == null)
                    _panel(
                      const Text(
                        'Your account creation date is unavailable. Sign in again to open My expenses.',
                      ),
                    )
                  else if (!open)
                    _unlock()
                  else if (_editing != null)
                    _panel(
                      EntryEditor(
                        month: _month,
                        firstDay: _firstMonth ? _firstDate.day : 1,
                        today: _now,
                        item: _editing!,
                        budget: _budget,
                        busy: _busy,
                        onCancel: () => setState(() {
                          _editing = null;
                          _error = null;
                        }),
                        onSubmit: (data) => _run(data),
                      ),
                    )
                  else ...[
                    Row(
                      children: [
                        IconButton(
                          tooltip: 'Previous month',
                          onPressed: _busy || _firstMonth
                              ? null
                              : () => _run(
                                  {'action': 'list'},
                                  target: DateUtils.addMonthsToMonthDate(
                                    _month,
                                    -1,
                                  ),
                                ),
                          icon: const Icon(Icons.chevron_left),
                        ),
                        Expanded(
                          child: Text(
                            DateFormat('MMMM yyyy', 'en_US').format(_month),
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              fontSize: 19,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        IconButton(
                          tooltip: 'Next month',
                          onPressed: _busy || monthOf(_month) == '2099-12'
                              ? null
                              : () => _run(
                                  {'action': 'list'},
                                  target: DateUtils.addMonthsToMonthDate(
                                    _month,
                                    1,
                                  ),
                                ),
                          icon: const Icon(Icons.chevron_right),
                        ),
                        IconButton(
                          tooltip: 'Refresh month',
                          onPressed: _busy
                              ? null
                              : () => _run({'action': 'list'}),
                          icon: const Icon(Icons.refresh),
                        ),
                      ],
                    ),
                    if (_firstMonth)
                      Text(
                        'Account opened ${DateFormat('d MMMM yyyy', 'en_US').format(_firstDate)}',
                        textAlign: TextAlign.center,
                        style: const TextStyle(color: _muted, fontSize: 13),
                      ),
                    if (_testing)
                      Text(
                        'Testing until ${DateFormat('d MMM, h:mm a', 'en_US').format(_deadline!)} · No extra email code',
                        textAlign: TextAlign.center,
                        style: const TextStyle(color: _peach, fontSize: 13),
                      ),
                    const SizedBox(height: 14),
                    if (_ledger != null) ...[
                      _bookPicker(),
                      _topicControls(),
                      if (!_addingTopic) _sheet(_view!, width),
                    ],
                  ],
                ],
              ),
            ),
          )),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Theme(
    data: ThemeData.dark(useMaterial3: true).copyWith(
      colorScheme: ColorScheme.fromSeed(
        seedColor: _blue,
        brightness: Brightness.dark,
      ),
      inputDecorationTheme: const InputDecorationTheme(
        border: OutlineInputBorder(),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(minimumSize: const Size(0, 48)),
      ),
    ),
    child: Builder(builder: _body),
  );
}
