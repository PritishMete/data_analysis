import 'package:flutter/material.dart';

/// Requires a deliberate long press before a destructive action can begin.
/// The caller remains responsible for its confirmation and authorization flow.
class HoldToDeleteButton extends StatelessWidget {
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
  Widget build(BuildContext context) => Semantics(
    button: true,
    enabled: enabled,
    label: label,
    hint: 'Press and hold to continue. A confirmation step follows.',
    child: GestureDetector(
      onLongPress: enabled ? onConfirmed : null,
      child: Tooltip(
        message: 'Press and hold to continue',
        child: Container(
          constraints: const BoxConstraints(minHeight: 42),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            color: enabled ? const Color(0x22FF526B) : const Color(0x11000000),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: enabled ? const Color(0x99FF526B) : const Color(0x33555555),
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.delete_outline, size: 16,
                color: enabled ? const Color(0xFFFF7A90) : Colors.grey),
              const SizedBox(width: 8),
              Text(label, style: TextStyle(
                color: enabled ? const Color(0xFFFF7A90) : Colors.grey,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              )),
            ],
          ),
        ),
      ),
    ),
  );
}
