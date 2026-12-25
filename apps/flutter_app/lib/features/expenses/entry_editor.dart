import '../auth/hold_to_delete_button.dart';
import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';
import 'ledger.dart';

class EntryEditor extends StatefulWidget {
  const EntryEditor({
    super.key,
    required this.month,
    required this.firstDay,
    required this.today,
    required this.item,
    required this.budget,
    required this.busy,
    required this.onCancel,
    required this.onSubmit,
  });
  final DateTime month;
  final int firstDay;
  final DateTime today;
  final Fields item;
  final bool budget, busy;
  final VoidCallback onCancel;
  final ValueChanged<Fields> onSubmit;
  @override
  State<EntryEditor> createState() => _EntryEditorState();
}

class _EntryEditorState extends State<EntryEditor> {
  final form = GlobalKey<FormState>();
  late final String id = widget.item['id'] ?? const Uuid().v4();
  late String kind = widget.item['kind'] ?? 'expense';
  late int day = widget.item['date'] != null
      ? DateTime.parse(widget.item['date']).day
      : (DateUtils.isSameMonth(widget.month, widget.today) &&
                widget.today.day >= widget.firstDay
            ? widget.today.day
            : widget.firstDay);
  bool confirm = false;
  String description = '', category = '';
  int amount = 0;

  void save() {
    if (!form.currentState!.validate()) return;
    form.currentState!.save();
    widget.onSubmit(
      widget.budget
          ? {'action': 'budget', 'paise': amount}
          : {
              'action': widget.item['id'] == null ? 'add' : 'edit',
              'id': id,
              'kind': kind,
              if (widget.item['ledger'] != null)
                'ledger': widget.item['ledger'],
              'category': category,
              'description': description,
              'paise': amount,
              'date': dateOf(
                DateTime(widget.month.year, widget.month.month, day),
              ),
              if (widget.item['revision'] != null)
                'revision': widget.item['revision'],
            },
    );
  }

  @override
  Widget build(BuildContext context) {
    final initial = widget.item;
    final edit = initial['id'] != null;
    final budget = widget.budget;
    final month = monthOf(widget.month);
    return Form(
      key: form,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            budget
                ? 'Monthly spending limit'
                : edit
                ? 'Edit entry'
                : 'New entry',
            style: Theme.of(context).textTheme.titleLarge,
          ),
          if (!budget && initial['ledger'] != null)
            Text('Ledger · ${initial['ledger']}'),
          const SizedBox(height: 18),
          if (!budget) ...[
            SegmentedButton<String>(
              segments: const [
                ButtonSegment(value: 'expense', label: Text('Expense')),
                ButtonSegment(value: 'income', label: Text('Income')),
              ],
              selected: {kind},
              onSelectionChanged: (v) => setState(() => kind = v.first),
            ),
            const SizedBox(height: 16),
          ],
          TextFormField(
            initialValue: initial['paise'] == null
                ? ''
                : rupees(initial['paise'], plain: true),
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(
              labelText: 'Amount in rupees',
              prefixText: '₹ ',
              helperText: budget ? 'Enter 0 to remove the limit.' : null,
            ),
            validator: (s) {
              final value = parsePaise(s ?? '');
              return value == null || (!budget && value == 0)
                  ? 'Enter a valid amount with up to 2 decimals.'
                  : null;
            },
            onSaved: (s) => amount = parsePaise(s!)!,
          ),
          if (!budget) ...[
            const SizedBox(height: 14),
            TextFormField(
              initialValue: initial['description'],
              maxLength: 120,
              decoration: const InputDecoration(
                labelText: 'Description',
                hintText: 'Lunch with friends',
              ),
              validator: (s) =>
                  s == null || s.trim().isEmpty ? 'Enter a description.' : null,
              onSaved: (s) => description = s!.trim(),
            ),
            TextFormField(
              initialValue: initial['category'],
              maxLength: 36,
              decoration: InputDecoration(
                labelText: 'Category',
                hintText: kind == 'expense'
                    ? 'Food, travel, rent'
                    : 'Salary, bonus',
              ),
              validator: (s) =>
                  s == null || s.trim().isEmpty ? 'Enter a category.' : null,
              onSaved: (s) => category = s!.trim(),
            ),
            TextFormField(
              initialValue: day.toString(),
              keyboardType: TextInputType.number,
              decoration: InputDecoration(
                labelText: 'Day of month ($month)',
                helperText: widget.firstDay > 1
                    ? 'Your account opened on day ${widget.firstDay}.'
                    : null,
              ),
              validator: (s) {
                final n = int.tryParse(s ?? '') ?? 0;
                if (n < widget.firstDay && widget.firstDay > 1) {
                  return 'Choose day ${widget.firstDay} or later.';
                }
                return n < 1 ||
                        n >
                            DateUtils.getDaysInMonth(
                              widget.month.year,
                              widget.month.month,
                            )
                    ? 'Use a day in this month.'
                    : null;
              },
              onSaved: (s) => day = int.parse(s!),
            ),
          ],
          const SizedBox(height: 18),
          FilledButton(
            onPressed: widget.busy ? null : save,
            child: Text(budget ? 'Save budget' : 'Save entry'),
          ),
          TextButton(
            onPressed: widget.busy ? null : widget.onCancel,
            child: const Text('Cancel'),
          ),
          if (edit && !confirm)
            HoldToDeleteButton(
              label: 'Hold to delete entry',
              enabled: !widget.busy,
              onConfirmed: () => setState(() => confirm = true),
            ),
          if (edit && confirm)
            TextButton(
              onPressed: widget.busy ? null : () => widget.onSubmit({
                'action': 'remove',
                'id': id,
                'revision': initial['revision'],
              }),
              child: const Text('Confirm deletion', style: TextStyle(color: Color(0xffffa599))),
            ),
        ],
      ),
    );
  }
}
