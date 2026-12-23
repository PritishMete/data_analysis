import 'dart:async';
import 'dart:typed_data';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'managed_sheet_reader.dart';

const managedFileTypes = ['csv', 'xlsx'];

Future<PlatformFile?> prepareManagedFile(
  BuildContext context,
  PlatformFile file, {
  SheetPreview? onPreview,
}) async {
  if (file.size > managedFileLimit) {
    throw const FormatException('The file exceeds the 100 MB upload limit.');
  }
  if (file.extension?.toLowerCase() == 'csv') return file;
  if (file.extension?.toLowerCase() != 'xlsx') {
    throw const FormatException('Choose a CSV or Excel (.xlsx) file.');
  }
  final buffer = BytesBuilder(copy: false);
  if (file.bytes == null && file.readStream != null) {
    await for (final chunk in file.readStream!) {
      buffer.add(chunk);
      if (buffer.length > managedFileLimit) {
        throw const FormatException(
          'The file exceeds the 100 MB upload limit.',
        );
      }
    }
  }
  final book = await openManagedWorkbook(file.bytes ?? buffer.takeBytes());
  if (!context.mounted) return null;
  final name = book.sheets.length == 1
      ? book.sheets.keys.single
      : await showDialog<String>(
          context: context,
          builder: (dialog) => SimpleDialog(
            title: const Text('Choose a worksheet'),
            children: [
              const Padding(
                padding: EdgeInsets.fromLTRB(24, 0, 24, 12),
                child: Text(
                  'Only the selected sheet is imported as CSV using the last saved formula results. The workbook stays on this device.',
                ),
              ),
              for (final sheet in book.sheets.keys)
                SimpleDialogOption(
                  onPressed: () => Navigator.pop(dialog, sheet),
                  child: Text(sheet),
                ),
              SimpleDialogOption(
                onPressed: () => Navigator.pop(dialog),
                child: const Text('Cancel'),
              ),
            ],
          ),
        );
  if (name == null) return null;
  if (!context.mounted) return null;
  final timer = Stopwatch()..start();
  DialogRoute<void>? progress;
  final count = ValueNotifier<int>(0);
  Uint8List? csv;
  try {
    csv = await book.csv(
      name,
      onPreview: onPreview == null
          ? null
          : (rows) async {
              final proceed = await onPreview(rows);
              timer.reset();
              return proceed;
            },
      onRows: (rows) {
        if (!context.mounted || (progress != null && !progress!.isActive)) {
          return false;
        }
        if ((onPreview == null || rows >= 11) &&
            timer.elapsedMilliseconds >= 500) {
          count.value = rows;
          timer.reset();
          if (progress == null) {
            progress = DialogRoute<void>(
              context: context,
              barrierDismissible: false,
              builder: (dialog) => AlertDialog(
                title: const Text('Preparing Excel data'),
                content: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const LinearProgressIndicator(color: Color(0xFF78DEAF)),
                    const SizedBox(height: 12),
                    ValueListenableBuilder<int>(
                      valueListenable: count,
                      builder: (_, value, child) =>
                          Text('$value rows read on this device'),
                    ),
                  ],
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(dialog),
                    child: const Text('Cancel'),
                  ),
                ],
              ),
            );
            unawaited(
              Navigator.of(context, rootNavigator: true).push(progress!),
            );
          }
        }
        return true;
      },
    );
    if (progress != null && !progress!.isActive) return null;
  } finally {
    if (progress?.isActive == true) progress!.navigator?.removeRoute(progress!);
    count.dispose();
  }
  if (csv == null) return null;
  return PlatformFile(
    name: '${file.name.substring(0, file.name.length - 5)}.csv',
    size: csv.length,
    bytes: csv,
    readStream: Stream.value(csv),
  );
}
