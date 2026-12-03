import 'dart:ui' show ImageFilter;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import '../../tech_background.dart';

import '../../app_colors.dart';

/// Authentication shell adapted directly from the LiquidGlassUi auth pattern.
///
/// The renderer/theme/utility stack is the existing InsightFlow Liquid Glass
/// implementation. This file only composes those shared primitives into the
/// authentication surface; it does not introduce a second renderer or theme.
class AuthGlassScaffold extends StatelessWidget {
  const AuthGlassScaffold({
    super.key,
    required this.title,
    required this.subtitle,
    required this.children,
    this.wideContent = false,
    this.brandedLayout = false,
    this.fitViewport = false,
    this.animateCardMorph = false,
    this.cardTransitioning = false,
  });

  final String title;
  final String subtitle;
  final List<Widget> children;
  final bool wideContent;
  final bool brandedLayout;
  /// Keeps onboarding inside the visible viewport; only the form body scrolls.
  final bool fitViewport;

  /// Animates the auth card's size and glass treatment when its form changes.
  /// Disabled by default so other auth/onboarding screens remain unchanged.
  final bool animateCardMorph;

  /// Whether the entire auth card is in the translucent transition phase.
  final bool cardTransitioning;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF090B10),
      body: LiquidGlassScope(
        child: Stack(
          children: [
            const Positioned.fill(
              child: GlassBackgroundSource(
                child: TechAnimatedBackground(),
              ),
            ),
            Positioned.fill(
              child: SafeArea(
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final narrow = constraints.maxWidth < 420;
                    final short = constraints.maxHeight < 620;
                    final horizontal = narrow ? 16.0 : 24.0;
                    final vertical = short ? 16.0 : 32.0;

                    final cardContents = ConstrainedBox(
                      constraints: BoxConstraints(
                        maxWidth: wideContent
                            ? (fitViewport ? 760 : 1280)
                            : 460,
                      ),
                      child: InsightFlowDialogSurface(
                        padding: EdgeInsets.all(
                          fitViewport
                              ? (narrow ? 14 : 20)
                              : (narrow ? 20 : 28),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (brandedLayout)
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Text(
                                    'WELCOME BACK',
                                    style: TextStyle(
                                      color: Color(0xFFB8A7FF),
                                      fontSize: 10,
                                      fontWeight: FontWeight.w700,
                                      letterSpacing: 0.35,
                                    ),
                                  ),
                                  const SizedBox(height: 22),
                                  Text(
                                    title == 'Sign in'
                                        ? 'Your next insight starts here.'
                                        : title,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 24,
                                      height: 1.2,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  const SizedBox(height: 12),
                                  Text(
                                    title == 'Sign in'
                                        ? 'Sign in to your InsightFlow workspace.'
                                        : subtitle,
                                    style: TextStyle(
                                      color: Colors.white.withValues(alpha: 0.66),
                                      fontSize: 13,
                                      height: 1.5,
                                    ),
                                  ),
                                ],
                              )
                            else
                              Row(
                                children: [
                                  Container(
                                    width: 40,
                                    height: 40,
                                    decoration: BoxDecoration(
                                      color: kAuthAccent.withValues(alpha: 0.10),
                                      borderRadius: BorderRadius.circular(12),
                                      border: Border.all(
                                        color: kAuthAccent.withValues(alpha: 0.35),
                                      ),
                                    ),
                                    child: const Icon(
                                      CupertinoIcons.lock_shield_fill,
                                      color: kAuthAccent,
                                      size: 19,
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          title,
                                          style: const TextStyle(
                                            color: Colors.white,
                                            fontSize: 22,
                                            fontWeight: FontWeight.w700,
                                            letterSpacing: 0.1,
                                          ),
                                        ),
                                        const SizedBox(height: 4),
                                        Text(
                                          subtitle,
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            color: Colors.white.withValues(alpha: 0.58),
                                            fontSize: 16,
                                            height: 1.5,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            SizedBox(height: fitViewport ? 12 : 24),
                            if (fitViewport)
                              Expanded(
                                child: SingleChildScrollView(
                                  physics: const BouncingScrollPhysics(),
                                  child: _buildAnimatedAuthFormContents(),
                                ),
                              )
                            else
                              _buildAnimatedAuthFormContents(),
                          ],
                        ),
                      ),
                    );

                    final card = animateCardMorph
                        ? AnimatedSize(
                            key: const ValueKey<String>('auth-card-morph-size'),
                            duration: const Duration(milliseconds: 500),
                            curve: Curves.easeInOutCubic,
                            alignment: Alignment.topCenter,
                            clipBehavior: Clip.hardEdge,
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(28),
                              child: Stack(
                                fit: StackFit.passthrough,
                                children: [
                                    cardContents,
                                    Positioned.fill(
                                      child: IgnorePointer(
                                        child: AnimatedContainer(
                                          key: const ValueKey<String>(
                                            'auth-card-morph-wash',
                                          ),
                                          duration: const Duration(
                                            milliseconds: 500,
                                          ),
                                          curve: Curves.easeInOutCubic,
                                          decoration: BoxDecoration(
                                            color: cardTransitioning
                                                ? Colors.white.withValues(
                                                    alpha: 0.055,
                                                  )
                                                : Colors.transparent,
                                            borderRadius: BorderRadius.circular(
                                              28,
                                            ),
                                            border: Border.all(
                                              color: cardTransitioning
                                                  ? kAuthAccent.withValues(
                                                      alpha: 0.34,
                                                    )
                                                  : Colors.transparent,
                                              width: 1,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          )
                        : cardContents;

                    if (fitViewport) {
                      final viewportHeight =
                          constraints.maxHeight - vertical * 2;
                      final cardMaxWidth = wideContent ? 760.0 : 460.0;
                      final cardWidth = (constraints.maxWidth - horizontal * 2)
                          .clamp(0.0, cardMaxWidth)
                          .toDouble();

                      // Keep the page fixed to the viewport. Long forms scroll
                      // inside the glass card instead of scrolling the whole page.
                      if (brandedLayout &&
                          constraints.maxWidth >= 1400 &&
                          constraints.maxHeight >= 660) {
                        return Padding(
                          padding: EdgeInsets.symmetric(
                            horizontal: 48,
                            vertical: vertical,
                          ),
                          child: SizedBox(
                            height: viewportHeight,
                            child: Center(
                              child: ConstrainedBox(
                                constraints: const BoxConstraints(
                                  maxWidth: 1280,
                                ),
                                child: Row(
                                  crossAxisAlignment: CrossAxisAlignment.center,
                                  children: [
                                    const Expanded(child: _AuthBrandPanel()),
                                    const SizedBox(width: 40),
                                    SizedBox(
                                      width: cardMaxWidth,
                                      height: viewportHeight,
                                      child: card,
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        );
                      }

                      return Padding(
                        padding: EdgeInsets.symmetric(
                          horizontal: horizontal,
                          vertical: vertical,
                        ),
                        child: SizedBox(
                          height: viewportHeight,
                          child: Center(
                            child: SizedBox(
                              width: cardWidth,
                              height: viewportHeight,
                              child: card,
                            ),
                          ),
                        ),
                      );
                    }

                    if (brandedLayout && constraints.maxWidth >= 900) {
                      return SingleChildScrollView(
                        physics: const BouncingScrollPhysics(),
                        padding: EdgeInsets.fromLTRB(48, vertical, 48, vertical),
                        child: ConstrainedBox(
                          constraints: BoxConstraints(
                            minHeight: constraints.maxHeight - vertical * 2,
                          ),
                          child: Center(
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 1240),
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.center,
                                children: [
                                  const Expanded(child: _AuthBrandPanel()),
                                  const SizedBox(width: 64),
                                  SizedBox(width: 460, child: card),
                                ],
                              ),
                            ),
                          ),
                        ),
                      );
                    }

                    return SingleChildScrollView(
                      physics: const BouncingScrollPhysics(),
                      padding: EdgeInsets.symmetric(
                        horizontal: horizontal,
                        vertical: vertical,
                      ),
                      child: ConstrainedBox(
                        constraints: BoxConstraints(
                          minHeight: constraints.maxHeight - vertical * 2,
                        ),
                        child: Center(child: card),
                      ),
                    );
                  },
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildAnimatedAuthFormContents() {
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(
        begin: 0,
        end: cardTransitioning ? 12.15 : 0,
      ),
      duration: const Duration(milliseconds: 500),
      curve: Curves.easeInOutCubic,
      builder: (context, blur, child) => ImageFiltered(
        imageFilter: ImageFilter.blur(sigmaX: blur, sigmaY: blur),
        child: child,
      ),
      child: AnimatedOpacity(
        duration: const Duration(milliseconds: 500),
        curve: Curves.easeInOutCubic,
        // Hide only the form contents while the surrounding glass card morphs.
        opacity: cardTransitioning ? 0 : 1,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: children,
        ),
      ),
    );
  }
}


/// Brand panel shown beside the authentication form on desktop-sized screens.
class _AuthBrandPanel extends StatelessWidget {
  const _AuthBrandPanel();

  @override
  Widget build(BuildContext context) {
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 540),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Text('◇', style: TextStyle(color: Colors.white, fontSize: 24, height: 1.0, fontWeight: FontWeight.w400)),
              SizedBox(width: 8),
              Text(
                'InsightFlow',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.2,
                ),
              ),
            ],
          ),
          const SizedBox(height: 96),
          const Text(
            'LESS GUESSWORK. MORE MOMENTUM.',
            style: TextStyle(
              color: Color(0xFF63D7F2),
              fontSize: 10,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.35,
            ),
          ),
          const SizedBox(height: 24),
          const Text(
            'Find the signal.\nMove forward.',
            style: TextStyle(
              color: Colors.white,
              fontSize: 42,
              height: 1.18,
              fontWeight: FontWeight.w700,
              letterSpacing: -1.1,
            ),
          ),
          const SizedBox(height: 24),
          Text(
            'Your AI-powered workspace for turning complex data into\nclear, confident decisions.',
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.68),
              fontSize: 16,
              height: 1.5,
            ),
          ),
          const SizedBox(height: 56),
          const _InsightSignalCard(),
          const SizedBox(height: 72),
          Text(
            'Built for curious minds. Designed for real decisions.',
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.48),
              fontSize: 12,
              height: 1.5,
            ),
          ),
        ],
      ),
    );
  }
}

class _InsightSignalCard extends StatelessWidget {
  const _InsightSignalCard();

  @override
  Widget build(BuildContext context) {
    const bars = <double>[0.28, 0.34, 0.3, 0.48, 0.58, 0.52, 0.68, 0.8, 0.74, 0.92];
    return Container(
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 18),
      decoration: BoxDecoration(
        color: const Color(0xCC171B23),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFF354252)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            '✦ YOUR NEXT INSIGHT',
            style: TextStyle(
              color: Color(0xFFB8A7FF),
              fontSize: 9,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 20),
          const Text(
            'Revenue is up 12.8%. Here’s why.',
            style: TextStyle(
              color: Colors.white,
              fontSize: 18,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 10),
          Text(
            'Enterprise accounts are driving your strongest quarter yet.',
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.65),
              fontSize: 12,
              height: 1.5,
            ),
          ),
          const SizedBox(height: 24),
          SizedBox(
            height: 48,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: bars.map((value) {
                return Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: FractionallySizedBox(
                      heightFactor: value,
                      alignment: Alignment.bottomCenter,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: value > 0.86
                              ? const Color(0xFF5DD9EA)
                              : const Color(0xFF73DDB8),
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                  ),
                );
              }).toList(),
            ),
          ),
        ],
      ),
    );
  }
}

/// LiquidGlassUi auth preset values.
const kAuthPanelGlass = TechColors.panelGlass;

const kAuthFieldGlass = TechColors.fieldGlass;

const kAuthPanelShape =
    LiquidRoundedSuperellipse(borderRadius: 28);

const kAuthFieldShape =
    LiquidRoundedSuperellipse(borderRadius: 10);

const kAuthAccent = Color(0xFF3DDC97);

/// Compact input hierarchy matching the LiquidGlassUi auth composition.
class AuthGlassFieldLabel extends StatelessWidget {
  const AuthGlassFieldLabel(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(left: 2, bottom: 6),
      child: Text(
        text.toUpperCase(),
        style: TextStyle(
          color: CupertinoColors.secondaryLabel.resolveFrom(context),
          fontSize: 12,
          fontWeight: FontWeight.w600,
          letterSpacing: 0.5,
        ),
      ),
    );
  }
}

/// Status feedback uses the same glass container system as the rest of the app.
class AuthGlassMessage extends StatelessWidget {
  const AuthGlassMessage({
    super.key,
    required this.text,
    this.error = true,
  });

  final String text;
  final bool error;

  @override
  Widget build(BuildContext context) {
    final color = error ? TechColors.statusRed : TechColors.statusGreen;

    return GlassContainer(
      useOwnLayer: true,
      quality: GlassQuality.standard,
      settings: LiquidGlassSettings(
        thickness: 12,
        blur: 6,
        glassColor: error
            ? const Color(0x59B71C1C)
            : const Color(0x591FA971),
        refractiveIndex: 1.1,
      ),
      shape: const LiquidRoundedSuperellipse(borderRadius: 10),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      child: Row(
        children: [
          Icon(
            error
                ? CupertinoIcons.exclamationmark_circle
                : CupertinoIcons.checkmark_circle,
            color: color,
            size: 15,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                color: color,
                fontSize: 16,
                height: 1.5,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Animated dark liquid background from the LiquidGlassUi auth experience.
