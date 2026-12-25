import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:liquid_glass_widgets/theme/flat_glass_settings.dart';

import 'management_control_glass.dart';

class ManagementMenuButton extends StatelessWidget {
  const ManagementMenuButton({super.key});

  @override
  Widget build(BuildContext context) => MouseRegion(
    onHover: (event) {
      if (event.kind != ui.PointerDeviceKind.mouse || event.buttons != 0) {
        return;
      }
      final scaffold = Scaffold.of(context);
      if (!scaffold.isDrawerOpen) scaffold.openDrawer();
    },
    child: IconButton(
      tooltip: 'Open navigation',
      onPressed: () => Scaffold.of(context).openDrawer(),
      icon: const Icon(Icons.menu_rounded, color: Color(0xFFF3F5FA)),
    ).withManagementGlass(radius: 24),
  );
}

/// Flat edges keep the navigation flush with the viewport and adjoining panels.
class ManagementNavigationSurface extends StatelessWidget {
  const ManagementNavigationSurface({
    super.key,
    required this.child,
    this.height,
    this.padding,
    this.decoration,
  });

  final Widget child;
  final double? height;
  final EdgeInsetsGeometry? padding;
  final BoxDecoration? decoration;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: height,
    child: AdaptiveGlass(
      settings: flatGlassSettings,
      quality: GlassQuality.standard,
      allowElevation: false,
      shape: const LiquidRoundedRectangle(borderRadius: 0),
      child: Container(
        padding: padding,
        decoration: decoration,
        child: ManagementPageContent(child: child),
      ),
    ),
  );
}

/// The Default White Premium card from the Quality Tiers example.
class ManagementSidePanel extends StatelessWidget {
  const ManagementSidePanel({
    super.key,
    required this.child,
    this.padding = EdgeInsets.zero,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;

  static const settings = LiquidGlassSettings(
    glassColor: Color.fromRGBO(255, 255, 255, .12),
    thickness: 28,
    lightIntensity: .9,
    blur: 3,
    ambientStrength: .22,
    chromaticAberration: .02,
    refractiveIndex: 1.25,
    saturation: 1.2,
  );

  @override
  Widget build(BuildContext context) => GlassContainer.card(
    shape: const LiquidRoundedRectangle(borderRadius: 0),
    useOwnLayer: true,
    settings: settings,
    quality: GlassQuality.premium,
    padding: padding,
    clipBehavior: Clip.antiAlias,
    child: child,
  );
}

/// Only the page beneath the temporary drawer scales and blurs. The drawer and
/// Scaffold's animated scrim are painted separately above it.
class ManagementDrawerScaffold extends StatefulWidget {
  const ManagementDrawerScaffold({super.key, required this.body, this.drawer});

  final Widget body;
  final Widget? drawer;

  @override
  State<ManagementDrawerScaffold> createState() =>
      _ManagementDrawerScaffoldState();
}

class _ManagementDrawerScaffoldState extends State<ManagementDrawerScaffold> {
  bool _open = false;
  bool _preparing = false;

  @override
  void initState() {
    super.initState();
    // Scaffold normally waits until the opening frame to mount the menu.
    // Prepare it after the workspace paints, then move the same keyed subtree
    // into the drawer on first use. Keep it inert while hidden.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !_open && widget.drawer != null) {
        setState(() => _preparing = true);
      }
    });
  }

  Widget _navigation() => RepaintBoundary(key: _panel, child: widget.drawer);
  final _scaffold = GlobalKey<ScaffoldState>();
  final _panel = GlobalKey();
  static final _blur = ui.ImageFilter.blur(
    sigmaX: 2,
    sigmaY: 2,
    tileMode: ui.TileMode.clamp,
  );

  void _closeOutside(ui.PointerDeviceKind kind, Offset position) {
    if (!_open || kind != ui.PointerDeviceKind.mouse) return;
    final box = _scaffold.currentContext?.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) return;
    final local = box.globalToLocal(position);
    // Use the final panel width even while the drawer is sliding in.
    final width =
        _panel.currentContext?.size?.width ??
        (widget.drawer is Drawer ? (widget.drawer as Drawer).width : null);
    final start = Directionality.of(context) == TextDirection.ltr
        ? local.dx
        : box.size.width - local.dx;
    if (!(Offset.zero & box.size).contains(local) ||
        (width != null && start >= width)) {
      _scaffold.currentState?.closeDrawer();
    }
  }

  @override
  void didUpdateWidget(ManagementDrawerScaffold oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.drawer == null) _open = false;
  }

  @override
  Widget build(BuildContext context) => MouseRegion(
    onHover: (e) {
      if (_open) {
        _closeOutside(e.kind, e.position);
      } else if (widget.drawer != null &&
          e.kind == ui.PointerDeviceKind.mouse &&
          e.buttons == 0 &&
          e.localPosition.dx < 3) {
        _scaffold.currentState?.openDrawer();
      }
    },
    onExit: (e) {
      if (e.kind == ui.PointerDeviceKind.mouse && _open) {
        _closeOutside(e.kind, e.position);
      }
    },
    child: Scaffold(
      key: _scaffold,
      drawer: widget.drawer == null ? null : _navigation(),
      drawerEnableOpenDragGesture: false,
      drawerScrimColor: Colors.black.withValues(alpha: .18),
      onDrawerChanged: (open) => setState(() {
        _open = open;
        if (open) _preparing = false;
      }),
      body: Stack(
        children: [
          TweenAnimationBuilder<double>(
            tween: Tween(begin: 0, end: _open && widget.drawer != null ? 1 : 0),
            duration: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : const Duration(milliseconds: 165),
            curve: Curves.easeOutCubic,
            // The preloaded dataset panel is offstage and reports the minimum
            // size. Keep it from shrinking the visible, positioned workspace.
            child: SizedBox.expand(child: widget.body),
            builder: (context, progress, child) => _DrawerScale(
              scale: 1 - .02 * progress,
              child: ImageFiltered(
                enabled: progress > 0,
                // Reuse the filter while the page recedes instead of animating a
                // full-screen blur radius on every frame.
                imageFilter: _blur,
                child: child,
              ),
            ),
          ),
          if (_preparing && widget.drawer != null)
            Offstage(
              child: ExcludeFocus(
                child: TickerMode(enabled: false, child: _navigation()),
              ),
            ),
        ],
      ),
    ),
  );
}

class _DrawerScale extends InheritedWidget {
  const _DrawerScale({required this.scale, required super.child});

  final double scale;

  @override
  bool updateShouldNotify(_DrawerScale oldWidget) => oldWidget.scale != scale;
}

/// Keep the background, navigation glass and scroll viewport full-bleed.
/// Only their contents recede, without changing layout or scroll offsets.
class ManagementPageContent extends StatelessWidget {
  const ManagementPageContent({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final scale =
        context.dependOnInheritedWidgetOfExactType<_DrawerScale>()?.scale ?? 1;
    // Anchor at the visible top, even when the scrollable child is many
    // screens tall. A center pivot pushes the heading down as it shrinks.
    final position = Scrollable.maybeOf(context, axis: Axis.vertical)?.position;
    final top = position != null && position.hasPixels ? position.pixels : 0.0;
    return Transform.scale(
      alignment: Alignment.topCenter,
      origin: Offset(0, top),
      scale: scale,
      child: RepaintBoundary(child: child),
    );
  }
}
