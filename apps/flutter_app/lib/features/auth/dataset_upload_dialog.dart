import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:liquid_glass_widgets/theme/flat_glass_settings.dart';

class DatasetUploadDialog extends StatelessWidget {
  const DatasetUploadDialog({
    super.key,
    required this.filename,
    required this.bytes,
    required this.progress,
    required this.onStart,
    required this.onCancel,
    required this.onAgain,
  });

  final String filename;
  final int bytes;

  /// Null before Start Upload, zero until the first storage receipt.
  final double? progress;
  final VoidCallback onStart;
  final VoidCallback onCancel;
  final VoidCallback onAgain;

  String get _size {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }

  @override
  Widget build(BuildContext context) {
    final ready = progress == null;
    final complete = progress == 1;
    final busy = !ready && !complete;
    final verifying = progress == .99;
    final waiting = progress == 0;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final status = ready
        ? _size
        : complete
        ? 'Upload complete!'
        : verifying
        ? 'Verifying dataset… 99%'
        : waiting
        ? 'Uploading...'
        : 'Uploading... ${(progress! * 100).toInt()}%';
    const green = CupertinoColors.activeGreen;
    return PopScope(
      canPop: !busy,
      child: Dialog(
        insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
        backgroundColor: const Color(0xFF151922),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text(
                  'File Upload',
                  style: TextStyle(
                    fontSize: 24,
                    fontWeight: FontWeight.bold,
                    color: Colors.white,
                  ),
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    const Icon(
                      CupertinoIcons.doc,
                      color: Colors.white70,
                      size: 32,
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            filename,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w500,
                              color: Colors.white,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            status,
                            style: TextStyle(
                              fontSize: 14,
                              color: complete ? green : Colors.white70,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (complete)
                      const Icon(
                        CupertinoIcons.checkmark_circle_fill,
                        color: green,
                        size: 24,
                      ),
                  ],
                ),
                const SizedBox(height: 16),
                Semantics(
                  label: 'Dataset upload',
                  value: status,
                  liveRegion: busy || complete,
                  excludeSemantics: true,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(2),
                    child: TweenAnimationBuilder<double>(
                      tween: Tween(begin: 0, end: progress ?? 0),
                      duration: reduceMotion
                          ? Duration.zero
                          : const Duration(milliseconds: 300),
                      builder: (context, value, _) =>
                          GlassProgressIndicator.linear(
                            value: waiting && !reduceMotion ? null : value,
                            color: complete ? green : const Color(0xFF007AFF),
                          ),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                GlassButton.custom(
                  onTap: busy
                      ? () {}
                      : complete
                      ? onAgain
                      : onStart,
                  enabled: !busy,
                  width: double.infinity,
                  height: 44,
                  settings: flatGlassSettings,
                  shape: const LiquidRoundedRectangle(borderRadius: 12),
                  child: Text(
                    busy
                        ? 'Uploading...'
                        : complete
                        ? 'Upload Again'
                        : 'Start Upload',
                    style: const TextStyle(color: Colors.white),
                  ),
                ),
                if (!complete && !verifying)
                  TextButton(
                    onPressed: onCancel,
                    child: Text(ready ? 'Cancel' : 'Cancel upload'),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
