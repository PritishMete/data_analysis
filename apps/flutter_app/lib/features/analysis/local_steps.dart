import 'dart:convert';
import 'package:flutter/material.dart';
import '../../core/services/file_upload_handler.dart';

/// Browser memory only. Unchanged rows are shared between previews.
class LocalSteps {
  final _files = <FileUploadResult>[];
  final _titles = <String>[];
  int index = -1;
  FileUploadResult get current => _files[index];
  int get length => _files.length;
  String title(int i) => _titles[i];
  int count(int i) => _files[i].dataRowCount;

  void reset(FileUploadResult? source) {
    _files.clear();
    _titles.clear();
    index = -1;
    if (source != null) add('Original upload', source);
  }

  void add(String title, FileUploadResult file) {
    _files.removeRange(index + 1, length);
    _titles.removeRange(index + 1, _titles.length);
    _files.add(file);
    _titles.add(title);
    index++;
    if (length > 21) {
      _files.removeAt(1);
      _titles.removeAt(1);
      index--;
    }
  }

  void _record(String label, List<List<dynamic>> rows) {
    add(
      label,
      FileUploadResult(
        rows: rows,
        fileName: current.fileName,
        formatLabel: 'LOCAL RESULT',
      ),
    );
  }

  int deduplicate() {
    final seen = <String>{};
    final rows = current.rows;
    final kept = [
      rows.first,
      for (final row in rows.skip(1))
        if (seen.add(jsonEncode(row))) row,
    ];
    final removed = rows.length - kept.length;
    if (removed > 0) _record('Remove duplicates · $removed rows', kept);
    return removed;
  }

  int fill(int col, Object value) {
    final rows = current.rows;
    final result = [rows.first];
    var changed = 0;
    for (final row in rows.skip(1)) {
      if (col >= row.length ||
          row[col] == null ||
          row[col].toString().trim().isEmpty) {
        final next = List<dynamic>.of(row);
        while (next.length <= col) {
          next.add(null);
        }
        next[col] = value;
        result.add(next);
        changed++;
      } else {
        result.add(row);
      }
    }
    if (changed > 0) {
      _record('Fill ${current.headers[col]} · $changed cells', result);
    }
    return changed;
  }
}

class StepsPanel extends StatefulWidget {
  const StepsPanel(this.steps, this.apply, {super.key});
  final LocalSteps steps;
  final VoidCallback apply;
  @override
  State<StepsPanel> createState() => _StepsPanelState();
}

class _StepsPanelState extends State<StepsPanel> {
  final value = TextEditingController();
  int column = 0;
  String feedback = '';
  @override
  void dispose() {
    value.dispose();
    super.dispose();
  }

  void move(int i) {
    setState(() {
      widget.steps.index = i;
      column = 0;
      feedback = 'Restored ${widget.steps.title(i)}';
    });
    widget.apply();
  }

  void transform(int Function() run) {
    final n = run();
    setState(
      () => feedback = n == 0
          ? 'No changes needed'
          : widget.steps.title(widget.steps.index),
    );
    if (n > 0) widget.apply();
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.steps;
    final headers = s.current.headers;
    return Theme(
      data: ThemeData.dark(useMaterial3: true),
      child: Drawer(
        backgroundColor: const Color(0xff101c29),
        width: 380,
        child: SafeArea(
          child: ListView(
            padding: const EdgeInsets.all(18),
            children: [
              Row(
                children: [
                  const Expanded(
                    child: Text(
                      'Applied steps',
                      style: TextStyle(
                        fontSize: 21,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Undo',
                    onPressed: s.index > 0 ? () => move(s.index - 1) : null,
                    icon: const Icon(Icons.undo),
                  ),
                  IconButton(
                    tooltip: 'Redo',
                    onPressed: s.index + 1 < s.length
                        ? () => move(s.index + 1)
                        : null,
                    icon: const Icon(Icons.redo),
                  ),
                  const CloseButton(),
                ],
              ),
              Text('${s.current.dataRowCount} rows · Local working copy'),
              const SizedBox(height: 12),
              const Text(
                'Select a step to restore it. A new edit replaces later steps. Keeps the original and 20 recent steps until you leave this dataset.',
              ),
              const Divider(height: 28),
              for (var i = 0; i < s.length; i++)
                ListTile(
                  selected: i == s.index,
                  selectedColor: Colors.cyanAccent,
                  selectedTileColor: Colors.cyan.withAlpha(22),
                  leading: Icon(
                    i == s.index ? Icons.check_circle : Icons.history,
                  ),
                  title: Text(s.title(i)),
                  subtitle: Text('${s.count(i)} rows'),
                  onTap: () => move(i),
                ),
              const Divider(height: 28),
              OutlinedButton.icon(
                onPressed: () => transform(s.deduplicate),
                icon: const Icon(Icons.filter_alt_outlined),
                label: const Text('Remove duplicate rows'),
              ),
              const SizedBox(height: 16),
              DropdownButtonFormField<int>(
                key: ValueKey(s.index),
                value: column,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'Fill missing values in',
                ),
                items: [
                  for (var i = 0; i < headers.length; i++)
                    DropdownMenuItem(
                      value: i,
                      child: Text(
                        '${i + 1}. ${headers[i]}',
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                ],
                onChanged: (i) => setState(() => column = i ?? 0),
              ),
              TextField(
                controller: value,
                decoration: const InputDecoration(
                  labelText: 'Replacement value',
                ),
                onChanged: (_) => setState(() {}),
              ),
              FilledButton(
                onPressed: value.text.trim().isEmpty
                    ? null
                    : () {
                        final v = value.text.trim();
                        transform(
                          () => s.fill(
                            column,
                            num.tryParse(v)?.isFinite == true
                                ? num.parse(v)
                                : v,
                          ),
                        );
                      },
                child: const Text('Fill blanks'),
              ),
              Semantics(liveRegion: true, child: Text(feedback)),
              const SizedBox(height: 12),
              const Text(
                'Close this panel and run analysis to refresh the report. Your original file stays unchanged.',
              ),
            ],
          ),
        ),
      ),
    );
  }
}
