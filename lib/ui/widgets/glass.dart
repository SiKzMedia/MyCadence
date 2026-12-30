import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import '../../core/app_theme.dart';

/// Colourful light spots behind the interface in the Liquid glass design.
///
/// They give the frosted panes something to blur and tint. In the Classic
/// design this paints nothing; the plain canvas stays.
class LiquidBackdrop extends StatelessWidget {
  const LiquidBackdrop({super.key});

  @override
  Widget build(BuildContext context) {
    if (!AppLook.glass) return const SizedBox.shrink();
    final accent = AppColors.accent;
    final warm = Color.lerp(accent, AppColors.rose, 0.72)!;
    final cool = Color.lerp(accent, const Color(0xFF5B8CFF), 0.82)!;
    final k = AppLook.glassTint;
    double a(double value) => (value * k).clamp(0.0, 0.85).toDouble();
    return IgnorePointer(
      child: ClipRect(
        child: ColoredBox(
          color: AppColors.canvas,
          child: Stack(
            fit: StackFit.expand,
            children: <Widget>[
              Positioned(
                top: -170,
                left: -110,
                width: 600,
                height: 600,
                child: _Blob(color: accent.withValues(alpha: a(0.55))),
              ),
              Positioned(
                top: -60,
                right: -150,
                width: 640,
                height: 640,
                child: _Blob(color: cool.withValues(alpha: a(0.46))),
              ),
              Positioned(
                bottom: -220,
                left: 60,
                width: 680,
                height: 680,
                child: _Blob(color: warm.withValues(alpha: a(0.42))),
              ),
              Positioned(
                bottom: -120,
                right: -80,
                width: 460,
                height: 460,
                child: _Blob(color: accent.withValues(alpha: a(0.30))),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Blob extends StatelessWidget {
  const _Blob({required this.color});

  final Color color;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: RadialGradient(
          colors: <Color>[color, color.withValues(alpha: 0)],
        ),
      ),
    );
  }
}

/// Frosted glass pane of the Liquid glass design.
///
/// Blurs what is behind it, lays a translucent dark tint with a soft light
/// gradient on top and draws a fine bright rim. In the Classic design it
/// returns [child] unchanged.
class GlassPane extends StatelessWidget {
  const GlassPane({
    super.key,
    required this.child,
    this.borderRadius = BorderRadius.zero,
    this.tint,
    this.sigma,
    this.rim = true,
  });

  final Widget child;
  final BorderRadius borderRadius;

  /// Overrides the pane tint. The default is the `panelTop` token; pass
  /// [Colors.transparent] when the parent already paints a glass fill.
  final Color? tint;

  /// Overrides the blur radius of the glass setting.
  final double? sigma;

  /// Draws the bright rim and the light sheen around the pane.
  final bool rim;

  @override
  Widget build(BuildContext context) {
    if (!AppLook.glass) return child;
    final k = AppLook.glassTint;
    final blur = sigma ?? AppLook.glassFrost.sigma;
    final top = tint ?? AppColors.panelTop;
    final bottom = tint ?? AppColors.panelBottom;
    return ClipRRect(
      borderRadius: borderRadius,
      child: BackdropFilter(
        filter: ui.ImageFilter.blur(sigmaX: blur, sigmaY: blur),
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: borderRadius,
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: <Color>[top, bottom],
            ),
          ),
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: borderRadius,
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                stops: const <double>[0, 0.32, 1],
                colors: <Color>[
                  Colors.white.withValues(
                    alpha: (0.13 * k).clamp(0.0, 1.0).toDouble(),
                  ),
                  Colors.white.withValues(alpha: 0),
                  Colors.white.withValues(
                    alpha: (0.035 * k).clamp(0.0, 1.0).toDouble(),
                  ),
                ],
              ),
              border: rim
                  ? Border.all(
                      color: Colors.white.withValues(
                        alpha: (0.24 * k).clamp(0.0, 1.0).toDouble(),
                      ),
                    )
                  : null,
            ),
            child: child,
          ),
        ),
      ),
    );
  }
}
