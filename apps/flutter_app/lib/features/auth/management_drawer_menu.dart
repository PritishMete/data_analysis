import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

typedef ManagementDrawerDestination = ({
  String label,
  bool active,
  VoidCallback? onTap,
});

/// A single touch light follows the pointer across all permitted destinations.
class ManagementDrawerMenu extends StatefulWidget {
  const ManagementDrawerMenu({super.key, required this.items});

  final List<ManagementDrawerDestination> items;

  @override
  State<ManagementDrawerMenu> createState() => _ManagementDrawerMenuState();
}

class _ManagementDrawerMenuState extends State<ManagementDrawerMenu> {
  static const _height = 48.0;
  static const _gap = 8.0;
  static const _stride = _height + _gap;
  static const _inset = 12.0;
  int? _highlight;
  int? _pointer;
  bool _tracking = false;

  void _start(Offset point) {
    _tracking = true;
    _track(point);
  }

  // A cancelled pointer can also end an accepted Flutter pan. Only an
  // actual up event on the original pointer may commit a selection.
  void _finish(PointerEvent event) {
    if (event.pointer != _pointer) return;
    _pointer = null;
    final select = _tracking && event is PointerUpEvent;
    _tracking = false;
    _clear();
    if (!select) return;
    final point = event.localPosition;
    final index = _indexAt(point);
    if (index != null && point.dy % _stride < _height) {
      widget.items[index].onTap?.call();
    }
  }

  int? _indexAt(Offset point) {
    final size = context.size;
    if (size == null ||
        point.dx < _inset ||
        point.dx >= size.width - _inset ||
        point.dy < 0 ||
        point.dy >= size.height) {
      return null;
    }
    final viewport = Scrollable.maybeOf(context)?.context.findRenderObject();
    final box = context.findRenderObject() as RenderBox;
    if (viewport is RenderBox &&
        !viewport.paintBounds.contains(
          box.localToGlobal(point, ancestor: viewport),
        )) {
      return null;
    }
    final index = point.dy ~/ _stride;
    if (index >= widget.items.length || widget.items[index].onTap == null) {
      return null;
    }
    return index;
  }

  void _track(Offset point, {bool haptic = true}) {
    final next = _indexAt(point);
    if (next == _highlight) return;
    if (next != null && haptic) HapticFeedback.selectionClick();
    setState(() => _highlight = next);
  }

  void _clear() {
    if (_highlight != null) setState(() => _highlight = null);
  }

  Widget _row(ManagementDrawerDestination item) => Padding(
    padding: const EdgeInsets.fromLTRB(_inset, 0, _inset, _gap),
    child: Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: item.onTap,
        hoverColor: Colors.transparent,
        highlightColor: Colors.transparent,
        borderRadius: BorderRadius.circular(24),
        child: Ink(
          height: _height,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            color: item.active && _highlight == null
                ? const Color(0xFF1C2230)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(24),
            border: item.active && _highlight == null
                ? Border.all(color: const Color(0xFF2B3344))
                : null,
          ),
          child: Align(
            alignment: Alignment.centerLeft,
            child: Text(
              item.label,
              style: TextStyle(
                color: item.active
                    ? const Color(0xFFA995FF)
                    : const Color(0xFFA6B0C3),
                fontSize: 14,
                height: 1.45,
                fontWeight: item.active ? FontWeight.w600 : FontWeight.w500,
              ),
            ),
          ),
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      onHover: (event) => _track(event.localPosition, haptic: false),
      onExit: (_) => _clear(),
      child: GlassGlow(
        glowOnTapOnly: false,
        glowRadius: .6,
        glowBlurRadius: 40,
        glowColor: Colors.white.withValues(alpha: .15),
        child: Listener(
          onPointerDown: (event) => _pointer ??= event.pointer,
          onPointerUp: _finish,
          onPointerCancel: _finish,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            excludeFromSemantics: true,
            onPanDown: (d) => _track(d.localPosition, haptic: false),
            onPanStart: (d) => _start(d.localPosition),
            onPanUpdate: (d) => _track(d.localPosition),
            onPanCancel: _clear,
            // On short screens a normal vertical swipe scrolls the ListView.
            // Holding first lets the user slide to select instead.
            onLongPressStart: (d) => _start(d.localPosition),
            onLongPressMoveUpdate: (d) => _track(d.localPosition),
            child: Stack(
              children: [
                if (_highlight != null)
                  AnimatedPositioned(
                    duration: MediaQuery.disableAnimationsOf(context)
                        ? Duration.zero
                        : const Duration(milliseconds: 150),
                    curve: Curves.easeOutCubic,
                    left: _inset,
                    right: _inset,
                    top: _highlight! * _stride,
                    height: _height,
                    child: DecoratedBox(
                      key: const ValueKey('drawer-highlight'),
                      decoration: BoxDecoration(
                        color: const Color(0x3DFFFFFF),
                        borderRadius: BorderRadius.circular(24),
                        border: Border.all(
                          color: const Color(0x0DFFFFFF),
                          width: .5,
                        ),
                      ),
                    ),
                  ),
                Column(children: [for (final item in widget.items) _row(item)]),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
