import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Loading geometry for the Management Cell Overview only.
class ManagementOverviewSkeleton extends StatefulWidget {
  const ManagementOverviewSkeleton({
    super.key,
    required this.desktop,
    required this.viewportWidth,
    required this.viewportHeight,
    this.tablet = false,
  });

  final bool desktop;
  final bool tablet;
  final double viewportWidth;
  final double viewportHeight;

  @override
  State<ManagementOverviewSkeleton> createState() =>
      _ManagementOverviewSkeletonState();
}

class _ManagementOverviewSkeletonState extends State<ManagementOverviewSkeleton>
    with SingleTickerProviderStateMixin {
  static const _panel = Color(0xFF151922);
  static const _line = Color(0xFF2B3344);
  static const _base = Color(0xFF252E3C);
  static const _light = Color(0xFF52647C);
  late final AnimationController _shimmer = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1600),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.of(context).disableAnimations) {
      _shimmer.stop();
    } else if (!_shimmer.isAnimating) {
      _shimmer.repeat();
    }
  }

  @override
  void dispose() {
    _shimmer.dispose();
    super.dispose();
  }

  Widget _block({double? width, required double height, double radius = 7}) =>
      AnimatedBuilder(
        animation: _shimmer,
        builder: (context, child) {
          final travel = _shimmer.value * 4;
          return Container(
            width: width,
            height: height,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(radius),
              gradient: LinearGradient(
                begin: Alignment(-2 + travel, 0),
                end: Alignment(travel, 0),
                colors: const [_base, _light, _base],
                stops: const [0, .5, 1],
              ),
            ),
          );
        },
      );

  BoxDecoration _surface({double radius = 16, bool hero = false}) =>
      BoxDecoration(
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(color: _line),
        gradient: hero
            ? const LinearGradient(
                colors: [Color(0xFF2B1F4A), Color(0xFF141F29)],
              )
            : const LinearGradient(
                colors: [Color(0xFF1B1F28), _panel],
              ),
      );

  Widget _hero({bool responsive = false}) {
    if (responsive) {
      return LayoutBuilder(builder: (context, constraints) {
        final textWidth = math.min(520.0, math.max(0.0, constraints.maxWidth - 48));
        return Container(
          constraints: const BoxConstraints(minHeight: 176),
          padding: const EdgeInsets.all(24),
          decoration: _surface(hero: true),
          child: Wrap(
            spacing: 24,
            runSpacing: 20,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              SizedBox(
                width: textWidth,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _block(width: 190, height: 15),
                    const SizedBox(height: 8),
                    _block(width: math.min(390.0, textWidth), height: 40),
                    const SizedBox(height: 8),
                    _block(width: math.min(470.0, textWidth), height: 20),
                  ],
                ),
              ),
              _block(width: 176, height: 48, radius: 16),
            ],
          ),
        );
      });
    }
    return Container(
      key: const ValueKey('overview-skeleton-hero'),
      decoration: _surface(hero: true),
      child: Stack(children: [
        Positioned(left: 24, top: 24, child: _block(width: 190, height: 15)),
        Positioned(left: 24, top: 52, child: _block(width: 390, height: 40)),
        Positioned(left: 24, top: 104, child: _block(width: 470, height: 20)),
        Positioned(right: 64, top: 64,
            child: _block(width: 176, height: 48, radius: 16)),
      ]),
    );
  }

  Widget _datasetCard(double width, int index) => Container(
        key: ValueKey('overview-skeleton-dataset-$index'),
        width: width,
        height: 168,
        decoration: _surface(),
        child: Stack(children: [
          Positioned(left: 23, top: 19,
              child: _block(width: 115, height: 16)),
          Positioned(left: 23, right: 23, top: 55,
              child: _block(height: 28)),
          Positioned(left: 23, right: 80, top: 91,
              child: _block(height: 19)),
          Positioned(left: 23, top: 127,
              child: _block(width: 132, height: 17)),
        ]),
      );

  Widget _recent(double width) {
    final extra = width - 1160;
    final datasetX = 359 + extra * .3;
    final statusX = 623 + extra * .5;
    final updatedX = 799 + extra * .7;
    return Container(
      key: const ValueKey('overview-skeleton-recent'),
      width: width,
      height: 296,
      decoration: _surface(),
      child: Stack(children: [
        Positioned(left: 23, top: 19, child: _block(width: 165, height: 27)),
        Positioned(left: 23, top: 63, child: _block(width: 80, height: 16)),
        Positioned(left: datasetX, top: 63,
            child: _block(width: 74, height: 16)),
        Positioned(left: statusX, top: 63,
            child: _block(width: 63, height: 16)),
        Positioned(left: updatedX, top: 63,
            child: _block(width: 74, height: 16)),
        for (final y in const [95.0, 155.0, 215.0])
          Positioned(left: 23, top: y, width: width - 216,
              height: 1, child: const ColoredBox(color: _line)),
        for (var i = 0; i < 3; i++) ...[
          Positioned(left: 23, top: 115 + 60.0 * i,
              child: _block(width: 205, height: 20)),
          Positioned(left: datasetX, top: 115 + 60.0 * i,
              child: _block(width: 145, height: 19)),
          Positioned(left: statusX, top: 115 + 60.0 * i,
              child: _block(width: 95, height: 19)),
          Positioned(left: updatedX, top: 115 + 60.0 * i,
              child: _block(width: 85, height: 19)),
        ],
      ]),
    );
  }

  Widget _desktopCanvas() {
    final contentWidth = widget.viewportWidth - 280;
    final cardWidth = (contentWidth - 48) / 3;
    return Stack(children: [
      Positioned(left: 248, top: 112, width: 520,
          child: _block(width: math.min(330.0, math.max(0.0, widget.viewportWidth - 32)), height: 43)),
      Positioned(left: 248, top: 160,
          child: _block(width: math.min(265.0, math.max(0.0, widget.viewportWidth - 32)), height: 20)),
      Positioned(right: 40, top: 112,
          child: _block(width: 176, height: 48, radius: 16)),
      Positioned(left: 248, top: 216, right: 32, height: 176,
          child: _hero()),
      Positioned(left: 248, top: 432,
          child: _block(width: 155, height: 29)),
      Positioned(left: 248, top: 468,
          child: _block(width: 200, height: 18)),
      Positioned(right: 56, top: 432,
          child: _block(width: 112, height: 36)),
      for (var i = 0; i < 3; i++)
        Positioned(left: 248 + i * (cardWidth + 24), top: 504,
            child: _datasetCard(cardWidth, i)),
      Positioned(left: 248, top: 704, child: _recent(contentWidth)),
    ]);
  }

  Widget _metric(double width, int index) => Container(
        key: ValueKey('overview-skeleton-metric-$index'),
        width: width,
        constraints: const BoxConstraints(minHeight: 116),
        padding: const EdgeInsets.all(15),
        decoration: _surface(radius: 11),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          _block(width: 43, height: 43, radius: 12),
          const SizedBox(width: 12),
          Expanded(child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _block(width: 88, height: 16),
              const SizedBox(height: 8),
              _block(width: 54, height: 24),
              const SizedBox(height: 8),
              _block(width: 104, height: 15),
            ],
          )),
        ]),
      );

  Widget _detailPanel(double width, double height, int index) => Container(
        key: ValueKey('overview-skeleton-detail-$index'),
        width: width,
        height: height,
        padding: const EdgeInsets.all(15),
        decoration: BoxDecoration(
          color: _panel,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: _line),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            _block(width: 21, height: 21, radius: 6),
            const SizedBox(width: 9),
            _block(width: 145, height: 21),
          ]),
          const SizedBox(height: 13),
          ...List.generate(index == 0 ? 5 : 3, (row) => Padding(
            padding: const EdgeInsets.only(bottom: 11),
            child: Row(children: [
              if (index == 0) ...[
                _block(width: 30, height: 30, radius: 15),
                const SizedBox(width: 9),
              ],
              Expanded(child: _block(height: 18)),
              const SizedBox(width: 12),
              _block(width: 70, height: 18),
            ]),
          )),
        ]),
      );

  Widget _details() => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _block(width: 210, height: 29),
          const SizedBox(height: 16),
          LayoutBuilder(builder: (context, constraints) {
            final compact = constraints.maxWidth < 720;
            final intro = Column(crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _block(width: math.min(310.0, constraints.maxWidth), height: 33),
                const SizedBox(height: 5),
                _block(width: math.min(350.0, constraints.maxWidth), height: 19),
              ],
            );
            if (compact) return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [intro, const SizedBox(height: 14),
                _block(width: math.min(210.0, constraints.maxWidth), height: 44)],
            );
            return Row(children: [
              Expanded(child: intro),
              _block(width: 210, height: 44),
            ]);
          }),
          const SizedBox(height: 18),
          LayoutBuilder(builder: (context, constraints) {
            final columns = constraints.maxWidth < 570 ? 2 : 4;
            final width = (constraints.maxWidth - (columns - 1) * 12) / columns;
            return Wrap(spacing: 12, runSpacing: 12, children: [
              for (var i = 0; i < 4; i++) _metric(width, i),
            ]);
          }),
          const SizedBox(height: 14),
          LayoutBuilder(builder: (context, constraints) {
            final width = constraints.maxWidth;
            if (width >= 1080) return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(flex: 7, child: LayoutBuilder(builder: (_, c) =>
                    _detailPanel(c.maxWidth, 340, 0))),
                const SizedBox(width: 14),
                Expanded(flex: 3, child: LayoutBuilder(builder: (_, c) =>
                    _detailPanel(c.maxWidth, 340, 1))),
              ],
            );
            if (width >= 720) return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: LayoutBuilder(builder: (_, c) =>
                    _detailPanel(c.maxWidth, 340, 0))),
                const SizedBox(width: 12),
                Expanded(child: LayoutBuilder(builder: (_, c) =>
                    _detailPanel(c.maxWidth, 340, 1))),
              ],
            );
            return Column(children: [
              _detailPanel(width, 340, 0),
              const SizedBox(height: 12),
              _detailPanel(width, 290, 1),
            ]);
          }),
          const SizedBox(height: 14),
          LayoutBuilder(builder: (context, constraints) {
            final width = constraints.maxWidth;
            if (width >= 1080) return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (var i = 2; i < 5; i++) ...[
                  if (i > 2) const SizedBox(width: 14),
                  Expanded(flex: i == 2 ? 5 : 4,
                    child: LayoutBuilder(builder: (_, c) =>
                        _detailPanel(c.maxWidth, 270, i))),
                ],
              ],
            );
            if (width >= 720) return Column(children: [
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(child: LayoutBuilder(builder: (_, c) =>
                    _detailPanel(c.maxWidth, 270, 2))),
                const SizedBox(width: 12),
                Expanded(child: LayoutBuilder(builder: (_, c) =>
                    _detailPanel(c.maxWidth, 270, 3))),
              ]),
              const SizedBox(height: 12),
              _detailPanel(width, 270, 4),
            ]);
            return Column(children: [
              for (var i = 2; i < 5; i++) ...[
                if (i > 2) const SizedBox(height: 12),
                _detailPanel(width, 270, i),
              ],
            ]);
          }),
        ],
      );

  Widget _responsiveCanvas() => ConstrainedBox(
        constraints: BoxConstraints(maxWidth: widget.tablet ? 920 : 520),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _block(width: 330, height: 43),
            const SizedBox(height: 4),
            _block(width: 265, height: 20),
            const SizedBox(height: 24),
            Align(alignment: Alignment.centerLeft,
                child: _block(width: 176, height: 48, radius: 16)),
            const SizedBox(height: 24),
            _hero(responsive: true),
            const SizedBox(height: 32),
            _block(width: 155, height: 29),
            const SizedBox(height: 16),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(children: [
                for (var i = 0; i < 3; i++) ...[
                  if (i > 0) const SizedBox(width: 24),
                  _datasetCard(376, i),
                ],
              ]),
            ),
            const SizedBox(height: 32),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: _recent(1160),
            ),
            const SizedBox(height: 32),
            _details(),
          ],
        ),
      );

  @override
  Widget build(BuildContext context) => Semantics(
        label: 'Loading management overview',
        child: ExcludeSemantics(
          child: widget.desktop
              ? SingleChildScrollView(
                  child: Column(children: [
                    SizedBox(
                      height: math.max(1040, widget.viewportHeight) - 72,
                      child: Stack(children: [
                        Positioned(
                          left: -216,
                          right: 0,
                          top: -72,
                          bottom: 0,
                          child: _desktopCanvas(),
                        ),
                      ]),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(32, 0, 32, 40),
                      child: _details(),
                    ),
                  ]),
                )
              : _responsiveCanvas(),
        ),
      );
}
