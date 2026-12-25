import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Requires a deliberate long press before a destructive action can begin.
/// The caller remains responsible for its confirmation and authorization flow.
class HoldToDeleteButton extends StatefulWidget {
  const HoldToDeleteButton({
    super.key,
    required this.label,
    required this.onConfirmed,
    this.enabled = true,
  });

  final String label;
  final VoidCallback onConfirmed;
  final bool enabled;

  @override
  State<HoldToDeleteButton> createState() => _HoldToDeleteButtonState();
}

class _HoldToDeleteButtonState extends State<HoldToDeleteButton>
    with SingleTickerProviderStateMixin {
  static const duration = Duration(milliseconds: 1000);
  late final progress = AnimationController(vsync: this, duration: duration);
  Timer? timer;
  bool pointerHeld = false;
  LogicalKeyboardKey? heldKey;

  void start() {
    if (!widget.enabled || timer != null) return;
    progress.forward(from: 0);
    // The hold duration must stay the same when animations are disabled.
    timer = Timer(duration, () {
      final confirmed = pointerHeld || heldKey != null;
      cancel();
      if (confirmed && widget.enabled) widget.onConfirmed();
    });
  }

  void cancel() {
    timer?.cancel();
    timer = null;
    pointerHeld = false;
    heldKey = null;
    progress.reset();
  }

  @override
  void didUpdateWidget(HoldToDeleteButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.enabled || oldWidget.label != widget.label) cancel();
  }

  @override
  void dispose() {
    timer?.cancel();
    progress.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final color = widget.enabled ? const Color(0xffff7a90) : Colors.grey;
    return Listener(
      onPointerCancel: (_) => cancel(),
      child: SelectionContainer.disabled(
        child: Focus(
          canRequestFocus: widget.enabled,
          onFocusChange: (focused) {
            if (!focused) cancel();
          },
          onKeyEvent: (_, event) {
            final key = event.logicalKey;
            if (key != LogicalKeyboardKey.space &&
                key != LogicalKeyboardKey.enter) {
              return KeyEventResult.ignored;
            }
            if (event is KeyDownEvent && timer == null) {
              heldKey = key;
              start();
            } else if (event is KeyUpEvent && heldKey == key) {
              cancel();
            }
            return KeyEventResult.handled;
          },
          child: Builder(
            builder: (context) => Semantics(
              enabled: widget.enabled,
              button: true,
              label: widget.label,
              hint: 'Hold for one second to continue',
              onLongPress: widget.enabled ? widget.onConfirmed : null,
              child: GestureDetector(
                excludeFromSemantics: true,
                onLongPressDown: widget.enabled ? (_) => start() : null,
                onLongPressStart: widget.enabled
                    ? (_) => pointerHeld = true
                    : null,
                onLongPressMoveUpdate: (event) {
                  if (event.offsetFromOrigin.distance > 18) cancel();
                },
                onLongPressCancel: cancel,
                onLongPressEnd: (_) => cancel(),
                child: ExcludeSemantics(
                  child: Container(
                    constraints: const BoxConstraints(minHeight: 44),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: color.withValues(alpha: .10),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: Focus.of(context).hasFocus
                            ? Colors.white
                            : color.withValues(alpha: .6),
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        SizedBox.square(
                          dimension: 18,
                          child: AnimatedBuilder(
                            animation: progress,
                            builder: (context, _) => progress.value == 0
                                ? Icon(
                                    Icons.delete_outline,
                                    size: 18,
                                    color: color,
                                  )
                                : CircularProgressIndicator(
                                    value: progress.value,
                                    strokeWidth: 2,
                                    color: color,
                                  ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Flexible(
                          child: Text(
                            widget.label,
                            style: TextStyle(
                              color: color,
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
