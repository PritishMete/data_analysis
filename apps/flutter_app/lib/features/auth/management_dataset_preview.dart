import 'package:flutter/material.dart';
import 'management_control_glass.dart';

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

/// Keep the preview in a table on phones. Only visible columns are built.
class UploadPreviewTable extends StatefulWidget {
  const UploadPreviewTable({super.key, required this.rows});
  final List<List<String>> rows;

  @override
  State<UploadPreviewTable> createState() => _UploadPreviewTableState();
}

class _UploadPreviewTableState extends State<UploadPreviewTable> {
  final horizontal = ScrollController();

  @override
  void dispose() {
    horizontal.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final rows = widget.rows;
    final columns = rows.fold<int>(
      1,
      (count, row) => row.length > count ? row.length : count,
    );
    final height = MediaQuery.textScalerOf(context).scale(12) * 1.5 + 14;
    return LayoutBuilder(
      builder: (context, box) {
        final width = (box.maxWidth / columns).clamp(112.0, double.infinity);
        return Scrollbar(
          controller: horizontal,
          thumbVisibility: width * columns > box.maxWidth,
          notificationPredicate: (n) => n.metrics.axis == Axis.horizontal,
          child: SingleChildScrollView(
            primary: false,
            padding: const EdgeInsets.only(bottom: 10),
            child: SizedBox(
              height: height * rows.length,
              child: ListView.builder(
                controller: horizontal,
                scrollDirection: Axis.horizontal,
                itemExtent: width,
                itemCount: columns,
                itemBuilder: (context, c) => Column(
                  children: [
                    for (var r = 0; r < rows.length; r++)
                      Container(
                        height: height,
                        alignment: Alignment.centerLeft,
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        color: r == 0
                            ? const Color(0x302E8798)
                            : r.isEven
                            ? const Color(0x08FFFFFF)
                            : null,
                        child: Tooltip(
                          message: c < rows[r].length ? rows[r][c] : '',
                          child: Text(
                            c < rows[r].length ? rows[r][c] : '',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: r == 0
                                  ? const Color(0xFF66DFE8)
                                  : Colors.white,
                              fontSize: 12,
                              fontWeight: r == 0
                                  ? FontWeight.w600
                                  : FontWeight.w400,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class ContinueUploadButton extends StatelessWidget {
  const ContinueUploadButton({super.key, required this.onPressed});
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => TextButton(
    onPressed: onPressed,
    style: TextButton.styleFrom(
      backgroundColor: Colors.transparent,
      foregroundColor: const Color(0xFFC2FFE2),
      side: BorderSide.none,
      minimumSize: const Size(132, 44),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
    ),
    child: const Text('Continue upload'),
  ).withManagementGlass(radius: 8, tint: const Color(0x7060D99F));
}
