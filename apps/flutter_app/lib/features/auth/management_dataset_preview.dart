import 'package:flutter/material.dart';

/// Present wide records as labelled values, building only visible fields.
class ManagementDatasetPreview extends StatelessWidget {
  const ManagementDatasetPreview({
    super.key,
    required this.columns,
    required this.rowCount,
    required this.valueAt,
    this.offset = 0,
  });

  final List<String> columns;
  final int rowCount;
  final int offset;
  final String Function(int row, int column) valueAt;

  @override
  Widget build(BuildContext context) {
    if (columns.isEmpty) {
      return const Center(child: Text('No columns to preview'));
    }
    final stride = columns.length + 1;
    return ListView.builder(
      primary: false,
      padding: const EdgeInsets.all(12),
      itemCount: stride * (rowCount == 0 ? 1 : rowCount),
      itemBuilder: (context, index) {
        final row = index ~/ stride;
        final column = index % stride - 1;
        if (column < 0) {
          return Padding(
            padding: EdgeInsets.only(top: row == 0 ? 0 : 16, bottom: 4),
            child: Text(
              rowCount == 0 ? 'Columns' : 'Row ${offset + row + 1}',
              style: const TextStyle(
                color: Color(0xFFA995FF),
                fontWeight: FontWeight.w600,
              ),
            ),
          );
        }
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 5),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                columns[column],
                style: const TextStyle(color: Color(0xFFA6B0C3), fontSize: 12),
              ),
              if (rowCount > 0)
                Text(
                  valueAt(row, column),
                  style: const TextStyle(
                    color: Color(0xFFF3F5FA),
                    fontSize: 14,
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}
