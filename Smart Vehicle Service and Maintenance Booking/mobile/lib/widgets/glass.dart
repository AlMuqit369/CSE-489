import 'dart:ui';

import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// Glassmorphism building blocks: a soft colourful [GlassBackground] behind
/// every page, see-through [Glass] panels on top of it, and [Frosted] for
/// anything that floats over other content (nav bar, dialogs, map cards).
///
/// Blurring is expensive, so scrolling cards only use [Glass]: behind them is
/// the already-smooth background, where a blur would not be visible anyway.

/// Pastel gradient with soft colour glows. Added to every page by
/// [GlassPageTransitionsBuilder], so scaffolds stay transparent.
class GlassBackground extends StatelessWidget {
  const GlassBackground({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.passthrough,
      children: [
        const Positioned.fill(
          child: RepaintBoundary(child: CustomPaint(painter: _BackgroundPainter())),
        ),
        child,
      ],
    );
  }
}

class _BackgroundPainter extends CustomPainter {
  const _BackgroundPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    canvas.drawRect(
      rect,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFFF3EDE1), Color(0xFFF2E6D6), Color(0xFFF4E4D6)],
        ).createShader(rect),
    );
    void glow(double x, double y, double radius, Color color) {
      final circle = Rect.fromCircle(
        center: Offset(size.width * x, size.height * y),
        radius: size.longestSide * radius,
      );
      canvas.drawRect(
        rect,
        Paint()
          ..shader = RadialGradient(colors: [color, color.withValues(alpha: 0)]).createShader(circle),
      );
    }

    glow(0.95, 0.06, 0.38, const Color(0x9984B0A2));
    glow(0.02, 0.38, 0.34, const Color(0x3DF4B13B));
    glow(1.0, 0.68, 0.34, const Color(0x40E08A5E));
    glow(0.1, 1.0, 0.36, const Color(0x8C7FAA9C));
  }

  @override
  bool shouldRepaint(_BackgroundPainter oldDelegate) => false;
}

/// The platform's normal page transition, with [GlassBackground] on the page.
class GlassPageTransitionsBuilder extends PageTransitionsBuilder {
  const GlassPageTransitionsBuilder(this.inner);

  final PageTransitionsBuilder inner;

  static PageTransitionsTheme theme() => PageTransitionsTheme(
        builders: {
          for (final MapEntry(:key, :value) in const PageTransitionsTheme().builders.entries)
            key: GlassPageTransitionsBuilder(value),
        },
      );

  @override
  Duration get transitionDuration => inner.transitionDuration;

  @override
  Duration get reverseTransitionDuration => inner.reverseTransitionDuration;

  @override
  DelegatedTransitionBuilder? get delegatedTransition => inner.delegatedTransition;

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) =>
      inner.buildTransitions(route, context, animation, secondaryAnimation, GlassBackground(child: child));

  @override
  bool operator ==(Object other) => other is GlassPageTransitionsBuilder && other.inner == inner;

  @override
  int get hashCode => inner.hashCode;
}

/// Blurs whatever is painted behind [child].
class Frosted extends StatelessWidget {
  const Frosted({super.key, required this.child, this.radius = const BorderRadius.all(Radius.circular(20))});

  final Widget child;
  final BorderRadius radius;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: radius,
      child: BackdropFilter(filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16), child: child),
    );
  }
}

/// A see-through white panel with a bright edge and a soft shadow.
class Glass extends StatelessWidget {
  const Glass({
    super.key,
    required this.child,
    this.radius = const BorderRadius.all(Radius.circular(20)),
    this.shadow = true,
  });

  final Widget child;
  final BorderRadius radius;
  final bool shadow;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xC7FFFFFF), Color(0x80FFFFFF)],
        ),
        borderRadius: radius,
        border: Border.all(color: const Color(0xD9FFFFFF), width: 1.2),
        boxShadow: [
          if (shadow)
            // Outer only: a normal shadow would show through the panel.
            const BoxShadow(color: Color(0x240F3D3A), blurRadius: 16, blurStyle: BlurStyle.outer),
        ],
      ),
      // Transparent Material so ink splashes render on top of the panel.
      child: Material(type: MaterialType.transparency, child: child),
    );
  }
}

/// [showDialog] with the page behind it frosted.
Future<T?> showGlassDialog<T>({required BuildContext context, required WidgetBuilder builder}) {
  final navigator = Navigator.of(context, rootNavigator: true);
  final themes = InheritedTheme.capture(from: context, to: navigator.context);
  return showGeneralDialog<T>(
    context: context,
    barrierDismissible: true,
    barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
    barrierColor: const Color(0x330F3D3A),
    pageBuilder: (_, _, _) => SafeArea(child: themes.wrap(Builder(builder: builder))),
    transitionBuilder: (_, animation, _, child) {
      // The blur grows with the animation; inside the fade it would only
      // appear once the fade has finished.
      final t = CurvedAnimation(parent: animation, curve: Curves.easeOut);
      return AnimatedBuilder(
        animation: t,
        builder: (_, child) => BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 10 * t.value, sigmaY: 10 * t.value),
          child: child,
        ),
        child: FadeTransition(opacity: t, child: child),
      );
    },
  );
}

/// [showModalBottomSheet] as a frosted panel with a drag handle.
Future<T?> showGlassSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool isScrollControlled = false,
}) {
  const radius = BorderRadius.vertical(top: Radius.circular(28));
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: isScrollControlled,
    backgroundColor: Colors.transparent,
    elevation: 0,
    barrierColor: const Color(0x4D0F3D3A),
    builder: (context) => Frosted(
      radius: radius,
      child: Glass(
        radius: radius,
        shadow: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 36,
              height: 4,
              margin: const EdgeInsets.symmetric(vertical: 14),
              decoration: BoxDecoration(color: AppColors.muted, borderRadius: BorderRadius.circular(2)),
            ),
            Flexible(child: builder(context)),
          ],
        ),
      ),
    ),
  );
}

/// Bottom space covered by the floating nav bar (or the system bar), so the
/// end of a page's list can scroll clear of it.
double bottomInset(BuildContext context) => MediaQuery.paddingOf(context).bottom;
