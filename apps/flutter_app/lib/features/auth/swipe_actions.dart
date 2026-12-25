import 'package:flutter/semantics.dart';
import 'package:flutter/material.dart';
import 'hold_to_delete_button.dart';

/// Horizontal gestures compete with the parent scroll view in the gesture arena.
/// Actions only run on release, never while the pointer is moving.
class SwipeActions extends StatefulWidget {
  const SwipeActions({
    super.key,
    required this.child,
    required this.right,
    required this.left,
    required this.onRight,
    required this.onLeft,
  });
  final Widget child;
  final String right, left;
  final VoidCallback onRight, onLeft;

  @override
  State<SwipeActions> createState() => _SwipeActionsState();
}

class _SwipeActionsState extends State<SwipeActions> {
  double offset = 0;
  bool dragging = false;
  void reset() => setState(() {
    offset = 0;
    dragging = false;
  });

  @override
  Widget build(BuildContext context) {
    final right = offset > 0;
    return Semantics(
      customSemanticsActions: {
        CustomSemanticsAction(label: widget.right): widget.onRight,
        CustomSemanticsAction(label: widget.left): widget.onLeft,
      },
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onHorizontalDragUpdate: (event) => setState(() {
          dragging = true;
          offset = (offset + event.delta.dx).clamp(-112.0, 112.0);
        }),
        onHorizontalDragCancel: reset,
        onHorizontalDragEnd: (_) {
          final distance = offset;
          reset();
          if (distance.abs() >= 64) {
            (distance > 0 ? widget.onRight : widget.onLeft)();
          }
        },
        child: ClipRect(
          child: Stack(
            children: [
              if (dragging)
                Positioned.fill(
                  child: Align(
                    alignment: right
                        ? Alignment.centerLeft
                        : Alignment.centerRight,
                    child: SizedBox(
                      width: offset.abs(),
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Padding(
                          padding: const EdgeInsets.all(6),
                          child: Text(
                            right ? widget.right : widget.left,
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: offset.abs() >= 64
                                  ? const Color(0xff78deaf)
                                  : Colors.white60,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              AnimatedContainer(
                duration: dragging || MediaQuery.disableAnimationsOf(context)
                    ? Duration.zero
                    : const Duration(milliseconds: 180),
                curve: Curves.easeOutCubic,
                transform: Matrix4.translationValues(offset, 0, 0),
                child: widget.child,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

Future<bool> holdConfirmation(
  BuildContext context,
  String title,
  String label,
) async {
  return await showDialog<bool>(
        context: context,
        builder: (dialog) => AlertDialog(
          backgroundColor: const Color(0xff1b1d23),
          title: Text(title),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialog, false),
              child: const Text('Cancel'),
            ),
            HoldToDeleteButton(
              label: label,
              onConfirmed: () => Navigator.pop(dialog, true),
            ),
          ],
        ),
      ) ??
      false;
}
