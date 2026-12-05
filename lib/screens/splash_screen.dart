import 'dart:async';

import 'package:flutter/material.dart';

import '../theme/scenix_theme.dart';
import '../theme/scenix_tokens.dart';
import '../widgets/glass_surface.dart';

/// Animated glassmorphic splash displaying the custom SCENIX-H studio logo.
class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key, required this.onFinished});

  final VoidCallback onFinished;

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _scale;
  late final Animation<double> _fade;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 380),
    );
    _scale = CurvedAnimation(parent: _controller, curve: Curves.easeOutBack);
    _fade = CurvedAnimation(parent: _controller, curve: Curves.easeOut);
    _controller.forward();
    _timer = Timer(const Duration(milliseconds: 520), () {
      if (mounted) widget.onFinished();
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.scenix;
    return Scaffold(
      body: GlassBackdrop(
        child: Center(
          child: FadeTransition(
            opacity: _fade,
            child: ScaleTransition(
              scale: Tween<double>(begin: 0.85, end: 1.0).animate(_scale),
              child: GlassContainer(
                borderRadius: ScenixRadius.xl,
                blur: 18,
                elevated: true,
                padding: const EdgeInsets.symmetric(
                  horizontal: ScenixSpacing.xxl,
                  vertical: ScenixSpacing.xl,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const ScenixLogoMark(size: 92),
                    const SizedBox(height: ScenixSpacing.lg),
                    RichText(
                      text: TextSpan(
                        style: ScenixTheme.displayStyle(
                          fontSize: 26,
                          fontWeight: FontWeight.w900,
                          letterSpacing: 1.4,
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
                    const SizedBox(height: 6),
                    Text(
                      'ISP-Aware BDIX Cinema Hub',
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            color: c.accentCyan,
                            fontWeight: FontWeight.w600,
                          ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
