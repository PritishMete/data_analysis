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
  Offset? _dragPosition;
  EdgeDraggingAutoScroller? _scroller;

  @override
  void dispose() {
    _scroller?.stopAutoScroll();
    super.dispose();
  }

  Offset _local(Offset global) =>
      (context.findRenderObject() as RenderBox).globalToLocal(global);

  void _drag(Offset global) {
    _dragPosition = global;
    final point = _local(global);
    _track(point);
    final scrollable = Scrollable.maybeOf(context);
    if (scrollable == null ||
        !scrollable.position.hasContentDimensions ||
        scrollable.position.maxScrollExtent <= 0) {
      return;
    }
    final viewport = scrollable.context.findRenderObject() as RenderBox;
    if (!viewport.paintBounds.contains(viewport.globalToLocal(global)) ||
        point.dx < _inset ||
        point.dx >= context.size!.width - _inset) {
      _scroller?.stopAutoScroll();
      return;
    }
    // Keep off-screen tabs reachable without a separate scrolling gesture.
    _scroller ??= EdgeDraggingAutoScroller(
      scrollable,
      velocityScalar: 16,
      onScrollViewScrolled: () {
        final position = _dragPosition;
        if (mounted && position != null) _drag(position);
      },
    );
    _scroller!.startAutoScrollIfNecessary(
      Rect.fromCenter(center: global, width: 1, height: 40),
    );
  }

  // A cancelled pointer can also end an accepted Flutter pan. Only an
  // actual up event on the original pointer may commit a selection.
  void _finish(PointerEvent event) {
    if (event.pointer != _pointer) return;
    _pointer = null;
    final select = _dragPosition != null && event is PointerUpEvent;
    _dragPosition = null;
    _scroller?.stopAutoScroll();
    _clear();
    if (!select) return;
    final point = _local(event.position);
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

  void _hover(PointerEvent event) {
    final point = event.localPosition;
    // Keep the preview through the side padding until MouseRegion.onExit.
    if (point.dx < _inset || point.dx >= context.size!.width - _inset) return;
    _track(point, haptic: false);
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

  Widget _row(ManagementDrawerDestination item, bool highlighted) => Padding(
    padding: const EdgeInsets.fromLTRB(_inset, 0, _inset, _gap),
    child: Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: item.onTap,
        hoverColor: Colors.transparent,
        highlightColor: Colors.transparent,
        splashFactory: NoSplash.splashFactory,
        borderRadius: BorderRadius.circular(24),
        child: Container(
          height: _height,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Align(
            alignment: Alignment.centerLeft,
            child: Text(
              item.label,
              style: TextStyle(
                color: item.active || highlighted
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
    final active = widget.items.indexWhere((item) => item.active);
    final target = _highlight ?? active;
    return MouseRegion(
      onEnter: _hover,
      onHover: _hover,
      onExit: (_) => _clear(),
      child: GlassGlow(
        glowOnTapOnly: false,
        glowRadius: .6,
        glowBlurRadius: 40,
        glowColor: const Color(0xFFA995FF).withValues(alpha: .15),
        child: Listener(
          onPointerDown: (event) => _pointer ??= event.pointer,
          onPointerUp: _finish,
          onPointerCancel: _finish,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            excludeFromSemantics: true,
            onVerticalDragDown: (d) => _track(d.localPosition, haptic: false),
            onVerticalDragStart: (d) => _drag(d.globalPosition),
            onVerticalDragUpdate: (d) => _drag(d.globalPosition),
            onVerticalDragCancel: _clear,
            child: Stack(
              children: [
                if (target >= 0)
                  AnimatedPositioned(
                    duration: MediaQuery.disableAnimationsOf(context)
                        ? Duration.zero
                        : const Duration(milliseconds: 150),
                    curve: Curves.easeOutCubic,
                    left: _inset,
                    right: _inset,
                    top: target * _stride,
                    height: _height,
                    child: DecoratedBox(
                      key: const ValueKey('drawer-highlight'),
                      decoration: BoxDecoration(
                        color: const Color(0xFF1C2230),
                        borderRadius: BorderRadius.circular(24),
                        border: Border.all(color: const Color(0xFF2B3344)),
                      ),
                    ),
                  ),
                Column(
                  children: [
                    for (var i = 0; i < widget.items.length; i++)
                      _row(widget.items[i], i == target),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
