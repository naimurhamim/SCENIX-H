import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme/scenix_icons.dart';
import '../theme/scenix_theme.dart';
import '../theme/scenix_tokens.dart';

/// Ambient Black+Crimson (Dark) & White+Crimson (Light) glassmorphism backdrop.
class GlassBackdrop extends StatelessWidget {
  const GlassBackdrop({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final c = context.scenix;
    final dark = c.isDark;
    return Stack(
      fit: StackFit.expand,
      children: [
        RepaintBoundary(
          child: Stack(
            fit: StackFit.expand,
            children: [
              DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [c.bgTop, c.bg, c.bgBottom],
                  ),
                ),
              ),
              Positioned(
                top: -120,
                left: -90,
                child: _AmbientOrb(
                  size: dark ? 400 : 380,
                  color: c.orbCrimson.withValues(alpha: dark ? 0.19 : 0.08),
                ),
              ),
              Positioned(
                top: 120,
                right: -130,
                child: _AmbientOrb(
                  size: 420,
                  color: c.orbIndigo.withValues(alpha: dark ? 0.24 : 0.22),
                ),
              ),
              Positioned(
                bottom: -140,
                left: 60,
                child: _AmbientOrb(
                  size: dark ? 360 : 380,
                  color: c.orbCyan.withValues(alpha: dark ? 0.11 : 0.30),
                ),
              ),
            ],
          ),
        ),
        child,
      ],
    );
  }
}

class _AmbientOrb extends StatelessWidget {
  const _AmbientOrb({required this.size, required this.color});

  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: RadialGradient(
            colors: [color, color.withValues(alpha: 0)],
          ),
        ),
      ),
    );
  }
}

/// Apple Liquid Glass frosted container with specular cut-glass bevel rim,
/// dual shadows, and tactile spring press when [onTap] is provided.
///
/// Use `blur: 0` inside long scrolling lists/grids for 60fps performance,
/// and `blur: 10..20` on nav docks, top bars, hero pills, and modals.
class GlassContainer extends StatelessWidget {
  const GlassContainer({
    super.key,
    required this.child,
    this.padding,
    this.borderRadius = ScenixRadius.lg,
    this.blur = 0,
    this.elevated = false,
    this.borderColor,
    this.fillColor,
    this.onTap,
    this.specularRim = true,
  });

  final Widget child;
  final EdgeInsetsGeometry? padding;
  final double borderRadius;
  final double blur;
  final bool elevated;
  final Color? borderColor;
  final Color? fillColor;
  final VoidCallback? onTap;
  final bool specularRim;

  @override
  Widget build(BuildContext context) {
    final c = context.scenix;
    final dark = c.isDark;
    final effectiveFill =
        fillColor ?? (elevated ? c.glassFillElevated : c.glassFill);
    final effectiveBorder = borderColor ?? c.glassBorder;
    final useSpecular = fillColor == null;
    final topSheen = Color.alphaBlend(
      c.glassHighlight.withValues(alpha: dark ? 0.16 : 0.72),
      effectiveFill,
    );

    Widget buildShell(bool hovered, bool pressed, Alignment cursorAlign) {
      final radius = BorderRadius.circular(borderRadius);
      final content = Padding(
        padding: padding ?? EdgeInsets.zero,
        child: child,
      );

      final layered = Stack(
        fit: StackFit.passthrough,
        children: [
          content,
          if (onTap != null) ...[
            Positioned.fill(
              child: IgnorePointer(
                child: AnimatedOpacity(
                  opacity: (hovered && !pressed) ? 1.0 : 0.0,
                  duration: const Duration(milliseconds: 140),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: RadialGradient(
                        center: cursorAlign,
                        radius: 1.05,
                        colors: [
                          Colors.white.withValues(alpha: dark ? 0.11 : 0.42),
                          Colors.transparent,
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
            Positioned.fill(
              child: IgnorePointer(
                child: AnimatedOpacity(
                  opacity: pressed ? 1.0 : 0.0,
                  duration: const Duration(milliseconds: 90),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: (dark ? Colors.white : c.primary)
                          .withValues(alpha: dark ? 0.10 : 0.08),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ],
      );

      Widget shell = Container(
        decoration: BoxDecoration(
          color: useSpecular ? null : effectiveFill,
          gradient: useSpecular
              ? LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  stops: const [0.0, 0.55, 1.0],
                  colors: [
                    topSheen,
                    effectiveFill,
                    Color.alphaBlend(
                      c.orbIndigo.withValues(alpha: dark ? 0.05 : 0.03),
                      effectiveFill,
                    ),
                  ],
                )
              : null,
          borderRadius: radius,
          border: specularRim
              ? null
              : Border.all(color: effectiveBorder, width: 1),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: dark ? 0.34 : 0.08),
              blurRadius: pressed ? 3 : 6,
              offset: Offset(0, pressed ? 1 : 2),
            ),
            BoxShadow(
              color: c.glassShadow,
              blurRadius: blur > 0 ? (pressed ? 14 : 24) : (pressed ? 8 : 14),
              offset: Offset(0, blur > 0 ? (pressed ? 4 : 10) : (pressed ? 2 : 5)),
            ),
          ],
        ),
        clipBehavior: Clip.antiAlias,
        child: Material(type: MaterialType.transparency, child: layered),
      );

      if (specularRim) {
        shell = CustomPaint(
          foregroundPainter: _SpecularRimPainter(
            borderRadius: borderRadius,
            topHighlight: Colors.white.withValues(
              alpha: hovered ? (dark ? 0.34 : 0.90) : (dark ? 0.22 : 0.78),
            ),
            midColor: effectiveBorder,
            bottomTint: c.primary.withValues(alpha: dark ? 0.16 : 0.12),
          ),
          child: shell,
        );
      }

      if (blur <= 0) return shell;

      return RepaintBoundary(
        child: ClipRRect(
          borderRadius: radius,
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: blur, sigmaY: blur),
            child: shell,
          ),
        ),
      );
    }

    if (onTap == null) {
      return buildShell(false, false, Alignment.center);
    }

    return _LiquidTactileSurface(
      onTap: onTap!,
      pressScale: 0.985,
      hoverScale: 1.006,
      heavyHaptic: false,
      builder: (context, hovered, pressed, cursorAlign) =>
          buildShell(hovered, pressed, cursorAlign),
    );
  }
}

class _SpecularRimPainter extends CustomPainter {
  const _SpecularRimPainter({
    required this.borderRadius,
    required this.topHighlight,
    required this.midColor,
    required this.bottomTint,
  });

  final double borderRadius;
  final Color topHighlight;
  final Color midColor;
  final Color bottomTint;

  static const double _strokeWidth = 1.1;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final rect = Offset.zero & size;
    final maxR = math.min(size.width, size.height) / 2;
    final r = borderRadius.clamp(0.0, maxR);
    final outer = RRect.fromRectAndRadius(
      rect.deflate(_strokeWidth / 2),
      Radius.circular(r),
    );

    final rimPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = _strokeWidth
      ..shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        stops: const [0.0, 0.45, 1.0],
        colors: [topHighlight, midColor, bottomTint],
      ).createShader(rect);
    canvas.drawRRect(outer, rimPaint);

    // Subtle inner top cut-glass hairline reflection
    const innerInset = _strokeWidth + 0.65;
    if (size.width > innerInset * 4 && size.height > innerInset * 4) {
      final innerR = (r - 0.8).clamp(0.0, maxR);
      final inner = RRect.fromRectAndRadius(
        rect.deflate(innerInset),
        Radius.circular(innerR),
      );
      final innerPaint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.75
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.center,
          colors: [
            topHighlight.withValues(alpha: topHighlight.a * 0.42),
            Colors.transparent,
          ],
        ).createShader(rect);
      canvas.drawRRect(inner, innerPaint);
    }
  }

  @override
  bool shouldRepaint(_SpecularRimPainter oldDelegate) =>
      borderRadius != oldDelegate.borderRadius ||
      topHighlight != oldDelegate.topHighlight ||
      midColor != oldDelegate.midColor ||
      bottomTint != oldDelegate.bottomTint;
}

class _LiquidTactileSurface extends StatefulWidget {
  const _LiquidTactileSurface({
    required this.onTap,
    required this.pressScale,
    required this.hoverScale,
    required this.heavyHaptic,
    required this.builder,
    this.hoverElevationY = 0,
    this.onHoverStart,
    this.onPressStart,
  });

  final VoidCallback onTap;
  final double pressScale;
  final double hoverScale;
  final double hoverElevationY;
  final bool heavyHaptic;
  final VoidCallback? onHoverStart;
  final VoidCallback? onPressStart;
  final Widget Function(
    BuildContext context,
    bool hovered,
    bool pressed,
    Alignment cursorAlign,
  ) builder;

  @override
  State<_LiquidTactileSurface> createState() => _LiquidTactileSurfaceState();
}

class _LiquidTactileSurfaceState extends State<_LiquidTactileSurface> {
  bool _hovered = false;
  bool _pressed = false;
  Alignment _cursorAlign = Alignment.topLeft;

  void _updateCursor(Offset localPos) {
    final box = context.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize || box.size.isEmpty) return;
    final dx = ((localPos.dx / box.size.width) * 2 - 1).clamp(-1.0, 1.0);
    final dy = ((localPos.dy / box.size.height) * 2 - 1).clamp(-1.0, 1.0);
    if ((dx - _cursorAlign.x).abs() > 0.02 ||
        (dy - _cursorAlign.y).abs() > 0.02) {
      setState(() => _cursorAlign = Alignment(dx, dy));
    }
  }

  void _triggerHaptic() {
    try {
      if (widget.heavyHaptic) {
        HapticFeedback.lightImpact();
      } else {
        HapticFeedback.selectionClick();
      }
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final scale = _pressed
        ? widget.pressScale
        : (_hovered ? widget.hoverScale : 1.0);
    final translateY = (!_pressed && _hovered) ? widget.hoverElevationY : 0.0;

    return Semantics(
      button: true,
      enabled: true,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (e) {
          setState(() => _hovered = true);
          _updateCursor(e.localPosition);
          widget.onHoverStart?.call();
        },
        onHover: (e) => _updateCursor(e.localPosition),
        onExit: (_) => setState(() {
          _hovered = false;
          _pressed = false;
        }),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (d) {
            setState(() => _pressed = true);
            _updateCursor(d.localPosition);
            widget.onPressStart?.call();
          },
          onTapUp: (_) => setState(() => _pressed = false),
          onTapCancel: () => setState(() => _pressed = false),
          onTap: () {
            _triggerHaptic();
            widget.onTap();
          },
          child: AnimatedContainer(
            duration: Duration(milliseconds: _pressed ? 95 : 240),
            curve: _pressed ? Curves.easeOutCubic : Curves.easeOutBack,
            transform: Matrix4.translationValues(0.0, translateY, 0.0),
            child: AnimatedScale(
              scale: scale,
              duration: Duration(milliseconds: _pressed ? 95 : 260),
              curve: _pressed ? Curves.easeOutCubic : Curves.easeOutBack,
              child: widget.builder(context, _hovered, _pressed, _cursorAlign),
            ),
          ),
        ),
      ),
    );
  }
}

/// Circular Liquid Glass action button with tactile spring squash,
/// cursor spotlight & specular cut-glass rim.
class GlassCircleButton extends StatelessWidget {
  const GlassCircleButton({
    super.key,
    required this.icon,
    required this.onTap,
    required this.tooltip,
    this.size = 44,
    this.blur = 12,
    this.iconColor,
    this.badgeText,
  });

  final IconData icon;
  final VoidCallback onTap;
  final String tooltip;
  final double size;
  final double blur;
  final Color? iconColor;
  final String? badgeText;

  @override
  Widget build(BuildContext context) {
    final c = context.scenix;
    final dark = c.isDark;
    final topSheen = Color.alphaBlend(
      c.glassHighlight.withValues(alpha: dark ? 0.18 : 0.78),
      c.glassFillElevated,
    );

    return Tooltip(
      message: tooltip,
      child: _LiquidTactileSurface(
        onTap: onTap,
        pressScale: 0.92,
        hoverScale: 1.045,
        hoverElevationY: -2.0,
        heavyHaptic: false,
        builder: (context, hovered, pressed, cursorAlign) {
          Widget disc = Container(
            width: size,
            height: size,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [topSheen, c.glassFillElevated],
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: dark ? 0.36 : 0.08),
                  blurRadius: pressed ? 2 : 5,
                  offset: Offset(0, pressed ? 1 : 2),
                ),
                BoxShadow(
                  color: (hovered || pressed)
                      ? c.primary.withValues(alpha: dark ? 0.34 : 0.22)
                      : c.glassShadow,
                  blurRadius: pressed ? 10 : (hovered ? 18 : 12),
                  offset: Offset(0, pressed ? 2 : (hovered ? 6 : 4)),
                ),
              ],
            ),
            clipBehavior: Clip.antiAlias,
            child: Stack(
              fit: StackFit.expand,
              children: [
                Center(
                  child: Icon(
                    icon,
                    size: size * 0.45,
                    color: iconColor ?? c.textPrimary,
                  ),
                ),
                IgnorePointer(
                  child: AnimatedOpacity(
                    opacity: hovered ? 1.0 : 0.0,
                    duration: const Duration(milliseconds: 140),
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: RadialGradient(
                          center: cursorAlign,
                          radius: 0.95,
                          colors: [
                            Colors.white.withValues(alpha: dark ? 0.22 : 0.52),
                            Colors.transparent,
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                IgnorePointer(
                  child: AnimatedOpacity(
                    opacity: pressed ? 1.0 : 0.0,
                    duration: const Duration(milliseconds: 85),
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: (dark ? Colors.white : c.primary)
                            .withValues(alpha: dark ? 0.16 : 0.12),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          );

          disc = CustomPaint(
            foregroundPainter: _SpecularRimPainter(
              borderRadius: size / 2,
              topHighlight: Colors.white.withValues(
                alpha: hovered ? (dark ? 0.44 : 0.95) : (dark ? 0.28 : 0.82),
              ),
              midColor: hovered
                  ? c.primary.withValues(alpha: 0.45)
                  : c.glassBorder,
              bottomTint: c.primary.withValues(alpha: dark ? 0.22 : 0.15),
            ),
            child: disc,
          );

          if (blur > 0) {
            disc = RepaintBoundary(
              child: ClipOval(
                child: BackdropFilter(
                  filter: ImageFilter.blur(sigmaX: blur, sigmaY: blur),
                  child: disc,
                ),
              ),
            );
          }

          return Stack(
            clipBehavior: Clip.none,
            children: [
              disc,
              if (badgeText != null && badgeText!.isNotEmpty)
                Positioned(
                  top: -3,
                  right: -3,
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                    decoration: BoxDecoration(
                      color: c.primary,
                      borderRadius: BorderRadius.circular(ScenixRadius.pill),
                      border: Border.all(color: c.bg, width: 1.5),
                    ),
                    child: Text(
                      badgeText!,
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                            color: Colors.white,
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                          ),
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

/// Floating Liquid Glass pill button with tactile spring squash,
/// cursor-tracking spotlight, specular rim, and Crimson gradient selection.
class GlassPillButton extends StatelessWidget {
  const GlassPillButton({
    super.key,
    required this.label,
    required this.onTap,
    this.icon,
    this.selected = false,
    this.accentColor,
    this.blur = 0,
  });

  final String label;
  final VoidCallback onTap;
  final IconData? icon;
  final bool selected;
  final Color? accentColor;
  final double blur;

  @override
  Widget build(BuildContext context) {
    final c = context.scenix;
    final dark = c.isDark;
    final activeColor = accentColor ?? c.primary;
    final useCrimsonGradient = selected && accentColor == null;
    final radius = BorderRadius.circular(ScenixRadius.pill);

    return _LiquidTactileSurface(
      onTap: onTap,
      pressScale: 0.945,
      hoverScale: 1.025,
      hoverElevationY: -1.5,
      heavyHaptic: false,
      builder: (context, hovered, pressed, cursorAlign) {
        final unselectedTop = Color.alphaBlend(
          c.glassHighlight.withValues(alpha: dark ? 0.16 : 0.74),
          c.glassFillElevated,
        );
        final selectedTop = Color.alphaBlend(
          Colors.white.withValues(alpha: 0.16),
          c.primary,
        );

        Widget content = Container(
          decoration: BoxDecoration(
            color: useCrimsonGradient ? null : (selected ? activeColor : null),
            gradient: useCrimsonGradient
                ? LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    stops: const [0.0, 0.42, 1.0],
                    colors: [selectedTop, c.primary, c.primaryGradientEnd],
                  )
                : (!selected
                    ? LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [unselectedTop, c.glassFill],
                      )
                    : LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [
                          Color.alphaBlend(
                            Colors.white.withValues(alpha: 0.18),
                            activeColor,
                          ),
                          activeColor,
                        ],
                      )),
            borderRadius: radius,
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: dark ? 0.30 : 0.07),
                blurRadius: pressed ? 2 : 5,
                offset: Offset(0, pressed ? 1 : 2),
              ),
              if (selected)
                BoxShadow(
                  color: activeColor.withValues(
                    alpha: dark ? (hovered ? 0.50 : 0.38) : 0.28,
                  ),
                  blurRadius: pressed ? 8 : (hovered ? 20 : 14),
                  offset: Offset(0, pressed ? 2 : 6),
                )
              else
                BoxShadow(
                  color: hovered
                      ? c.primary.withValues(alpha: dark ? 0.24 : 0.14)
                      : c.glassShadow,
                  blurRadius: pressed ? 6 : (hovered ? 16 : 10),
                  offset: Offset(0, pressed ? 2 : (hovered ? 6 : 4)),
                ),
            ],
          ),
          clipBehavior: Clip.antiAlias,
          child: Stack(
            children: [
              Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (icon != null) ...[
                      Icon(
                        icon,
                        size: 16,
                        color: selected ? Colors.white : c.textPrimary,
                      ),
                      const SizedBox(width: 6),
                    ],
                    Flexible(
                      child: Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.labelLarge?.copyWith(
                              color: selected ? Colors.white : c.textPrimary,
                              fontWeight: FontWeight.w600,
                            ),
                      ),
                    ),
                  ],
                ),
              ),
              Positioned.fill(
                child: IgnorePointer(
                  child: AnimatedOpacity(
                    opacity: hovered ? 1.0 : 0.0,
                    duration: const Duration(milliseconds: 140),
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: RadialGradient(
                          center: cursorAlign,
                          radius: 0.95,
                          colors: [
                            Colors.white.withValues(
                              alpha: selected ? 0.20 : (dark ? 0.16 : 0.44),
                            ),
                            Colors.transparent,
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              Positioned.fill(
                child: IgnorePointer(
                  child: AnimatedOpacity(
                    opacity: pressed ? 1.0 : 0.0,
                    duration: const Duration(milliseconds: 85),
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: (selected || dark ? Colors.white : activeColor)
                            .withValues(alpha: selected ? 0.18 : 0.12),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        );

        content = CustomPaint(
          foregroundPainter: _SpecularRimPainter(
            borderRadius: ScenixRadius.pill,
            topHighlight: Colors.white.withValues(
              alpha: selected
                  ? 0.45
                  : (hovered ? (dark ? 0.38 : 0.92) : (dark ? 0.24 : 0.78)),
            ),
            midColor: selected
                ? activeColor.withValues(alpha: 0.65)
                : (hovered ? c.primary.withValues(alpha: 0.45) : c.glassBorder),
            bottomTint: (selected ? activeColor : c.primary)
                .withValues(alpha: selected ? 0.45 : (dark ? 0.16 : 0.12)),
          ),
          child: content,
        );

        if (blur > 0) {
          content = RepaintBoundary(
            child: ClipRRect(
              borderRadius: radius,
              child: BackdropFilter(
                filter: ImageFilter.blur(sigmaX: blur, sigmaY: blur),
                child: content,
              ),
            ),
          );
        }

        return content;
      },
    );
  }
}

/// Floating Crimson Liquid Glass CTA button with tactile spring squash,
/// cursor spotlight, cut-glass bevel rim, and diagonal sheen sweep.
class ScenixPrimaryButton extends StatefulWidget {
  const ScenixPrimaryButton({
    super.key,
    required this.label,
    required this.onTap,
    this.icon,
  });

  final String label;
  final VoidCallback onTap;
  final IconData? icon;

  @override
  State<ScenixPrimaryButton> createState() => _ScenixPrimaryButtonState();
}

class _ScenixPrimaryButtonState extends State<ScenixPrimaryButton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _sheenCtrl;

  @override
  void initState() {
    super.initState();
    _sheenCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 620),
    );
  }

  @override
  void dispose() {
    _sheenCtrl.dispose();
    super.dispose();
  }

  void _triggerSheen() {
    if (_sheenCtrl.status != AnimationStatus.forward) {
      _sheenCtrl.forward(from: 0);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.scenix;
    final radius = BorderRadius.circular(ScenixRadius.pill);
    final topCrimson = Color.alphaBlend(
      Colors.white.withValues(alpha: 0.16),
      c.primary,
    );

    return _LiquidTactileSurface(
      onTap: widget.onTap,
      pressScale: 0.945,
      hoverScale: 1.025,
      hoverElevationY: -2.0,
      heavyHaptic: true,
      onHoverStart: _triggerSheen,
      onPressStart: _triggerSheen,
      builder: (context, hovered, pressed, cursorAlign) {
        final shell = Container(
          decoration: BoxDecoration(
            borderRadius: radius,
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              stops: const [0.0, 0.4, 1.0],
              colors: [topCrimson, c.primary, c.primaryGradientEnd],
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.32),
                blurRadius: pressed ? 2 : 6,
                offset: Offset(0, pressed ? 1 : 3),
              ),
              BoxShadow(
                color: c.primary.withValues(
                  alpha: pressed ? 0.28 : (hovered ? 0.56 : 0.38),
                ),
                blurRadius: pressed ? 10 : (hovered ? 24 : 16),
                offset: Offset(0, pressed ? 3 : (hovered ? 8 : 6)),
              ),
            ],
          ),
          clipBehavior: Clip.antiAlias,
          child: Stack(
            children: [
              Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (widget.icon != null) ...[
                      Icon(widget.icon, size: 20, color: Colors.white),
                      const SizedBox(width: 8),
                    ],
                    Text(
                      widget.label,
                      style: Theme.of(context).textTheme.labelLarge?.copyWith(
                            color: Colors.white,
                            fontWeight: FontWeight.w700,
                          ),
                    ),
                  ],
                ),
              ),
              Positioned.fill(
                child: IgnorePointer(
                  child: AnimatedBuilder(
                    animation: _sheenCtrl,
                    builder: (context, _) {
                      final t = _sheenCtrl.value;
                      if (t <= 0.001 || t >= 0.999) {
                        return const SizedBox.shrink();
                      }
                      final center = -1.35 + (t * 2.7);
                      return DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment(center - 0.55, -0.8),
                            end: Alignment(center + 0.55, 0.8),
                            colors: [
                              Colors.transparent,
                              Colors.white.withValues(alpha: 0.28),
                              Colors.transparent,
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ),
              Positioned.fill(
                child: IgnorePointer(
                  child: AnimatedOpacity(
                    opacity: hovered ? 1.0 : 0.0,
                    duration: const Duration(milliseconds: 140),
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: RadialGradient(
                          center: cursorAlign,
                          radius: 0.9,
                          colors: [
                            Colors.white.withValues(alpha: 0.22),
                            Colors.transparent,
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              Positioned.fill(
                child: IgnorePointer(
                  child: AnimatedOpacity(
                    opacity: pressed ? 1.0 : 0.0,
                    duration: const Duration(milliseconds: 85),
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.16),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        );

        return CustomPaint(
          foregroundPainter: _SpecularRimPainter(
            borderRadius: ScenixRadius.pill,
            topHighlight: Colors.white.withValues(alpha: hovered ? 0.55 : 0.38),
            midColor: c.primary.withValues(alpha: 0.65),
            bottomTint: c.primaryGradientEnd,
          ),
          child: shell,
        );
      },
    );
  }
}

/// Custom SCENIX-H studio logo mark with crisp fallback painter.
class ScenixLogoMark extends StatelessWidget {
  const ScenixLogoMark({super.key, this.size = 42, this.showWordmark = false});

  final double size;
  final bool showWordmark;

  @override
  Widget build(BuildContext context) {
    final c = context.scenix;
    final icon = Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: BorderRadius.circular(size * 0.26),
        border: Border.all(color: c.glassBorder, width: 1),
        boxShadow: [
          BoxShadow(
            color: c.orbCrimson.withValues(alpha: 0.22),
            blurRadius: 16,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: Transform.scale(
        scale: 1.24,
        child: Image.asset(
          'assets/images/app_logo.png',
          fit: BoxFit.cover,
          errorBuilder: (_, _, _) => Icon(
            ScenixIcons.playCircle,
            color: c.primary,
            size: size * 0.65,
          ),
        ),
      ),
    );

    if (!showWordmark) return icon;

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        icon,
        const SizedBox(width: 10),
        RichText(
          text: TextSpan(
            style: ScenixTheme.displayStyle(
              fontSize: Theme.of(context).textTheme.titleLarge?.fontSize ?? 21,
              fontWeight: FontWeight.w900,
              letterSpacing: 1.1,
              color: c.textPrimary,
            ),
            children: [
              const TextSpan(text: 'SCENIX'),
              TextSpan(
                text: '-H',
                style: TextStyle(color: c.primary),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Ping latency badge colored green/amber/red based on BDIX response time.
class PingBadge extends StatelessWidget {
  const PingBadge({super.key, required this.pingMs, this.compact = false});

  final int pingMs;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final c = context.scenix;
    final color = pingMs < 80
        ? c.success
        : (pingMs < 300 ? c.warning : c.danger);
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 6 : 8,
        vertical: compact ? 2 : 4,
      ),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(ScenixRadius.pill),
        border: Border.all(color: color.withValues(alpha: 0.45)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 6,
            height: 6,
            decoration: BoxDecoration(shape: BoxShape.circle, color: color),
          ),
          const SizedBox(width: 5),
          Text(
            '${pingMs}ms',
            style: ScenixTheme.tabular(
              Theme.of(context).textTheme.labelSmall?.copyWith(
                    color: color,
                    fontWeight: FontWeight.w700,
                    fontSize: compact ? 10 : 11,
                  ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Compact badge highlighting Dubbed / Dual Audio / Subtitle availability.
class DubSubBadge extends StatelessWidget {
  const DubSubBadge({
    super.key,
    required this.label,
    this.isCyan = false,
    this.onImage = false,
    this.icon,
  });

  final String label;
  final bool isCyan;
  final bool onImage;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final c = context.scenix;
    final color = isCyan ? c.accentCyan : c.primary;
    final darkSurface = c.isDark || onImage;
    final fg = darkSurface ? Colors.white : color;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: darkSurface ? (onImage ? 0.34 : 0.22) : 0.12),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(
          color: color.withValues(alpha: darkSurface ? 0.55 : 0.36),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 11, color: fg),
            const SizedBox(width: 4),
          ],
          Text(
            label,
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  color: fg,
                  fontSize: 10,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.75,
                ),
          ),
        ],
      ),
    );
  }
}
