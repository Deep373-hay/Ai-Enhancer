import 'dart:math' as math;
import 'dart:ui';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/scheduler.dart';
import '../models/edit_models.dart';

/// Animated deep-obsidian dark rainbow glowing aurora background.
/// Runs inside a RepaintBoundary for silky 60/120fps performance.
class RainbowAuroraBackground extends StatefulWidget {
  final double glowSpeed;
  final AiMode aiMode;
  final Widget child;

  const RainbowAuroraBackground({
    super.key,
    required this.glowSpeed,
    required this.aiMode,
    required this.child,
  });

  @override
  State<RainbowAuroraBackground> createState() => _RainbowAuroraBackgroundState();
}

class _RainbowAuroraBackgroundState extends State<RainbowAuroraBackground>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(vsync: this, duration: const Duration(seconds: 18))..repeat();
  }

  @override
  void didUpdateWidget(covariant RainbowAuroraBackground oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.glowSpeed <= 0.01) {
      _ctrl.stop();
    } else if (!_ctrl.isAnimating) {
      _ctrl.repeat();
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        const ColoredBox(color: Color(0xFF05050B)),
        RepaintBoundary(
          child: AnimatedBuilder(
            animation: _ctrl,
            builder: (context, _) {
              final t = _ctrl.value * widget.glowSpeed * 2 * math.pi;
              return CustomPaint(
                painter: _AuroraPainter(t: t, mode: widget.aiMode),
                size: Size.infinite,
              );
            },
          ),
        ),
        widget.child,
      ],
    );
  }
}

class _AuroraPainter extends CustomPainter {
  final double t;
  final AiMode mode;
  _AuroraPainter({required this.t, required this.mode});

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final r = math.max(w, h) * 0.62;

    // Subtle dark rainbow drifting orbs
    final orbs = [
      (Offset(w * (0.20 + 0.14 * math.sin(t)), h * (0.12 + 0.08 * math.cos(t * 0.9))), const Color(0xFF00F5D4), 0.20),
      (Offset(w * (0.86 + 0.12 * math.cos(t * 0.8)), h * (0.26 + 0.10 * math.sin(t))), const Color(0xFF3B82F6), 0.22),
      (Offset(w * (0.22 + 0.16 * math.cos(t * 0.7)), h * (0.76 + 0.10 * math.sin(t * 1.1))), const Color(0xFFEC4899), 0.18),
      (Offset(w * (0.78 + 0.13 * math.sin(t * 1.2)), h * (0.82 + 0.09 * math.cos(t * 0.6))), const Color(0xFFF59E0B), 0.16),
      (Offset(w * (0.52 + 0.18 * math.sin(t * 0.5)), h * (0.48 + 0.12 * math.cos(t * 0.8))), mode.primaryAccent, 0.14),
    ];

    for (final (center, color, alpha) in orbs) {
      final paint = Paint()
        ..shader = RadialGradient(
          colors: [color.withValues(alpha: alpha), color.withValues(alpha: 0.0)],
          stops: const [0.0, 1.0],
        ).createShader(Rect.fromCircle(center: center, radius: r));
      canvas.drawCircle(center, r, paint);
    }

    // Soft top vignette sheen
    final topSheen = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          Colors.white.withValues(alpha: 0.03),
          Colors.transparent,
          Colors.black.withValues(alpha: 0.35),
        ],
      ).createShader(Offset.zero & size);
    canvas.drawRect(Offset.zero & size, topSheen);
  }

  @override
  bool shouldRepaint(covariant _AuroraPainter oldDelegate) =>
      oldDelegate.t != t || oldDelegate.mode != mode;
}

/// iOS 27 ("i27") frosted liquid glass surface with specular top rim & optional rainbow glow border.
class LiquidGlassCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final EdgeInsetsGeometry? margin;
  final double radius;
  final double blur;
  final double opacity;
  final bool rainbowRim;
  final List<Color>? rimColors;
  final double rimWidth;

  const LiquidGlassCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.margin,
    this.radius = 24,
    this.blur = 18,
    this.opacity = 0.08,
    this.rainbowRim = false,
    this.rimColors,
    this.rimWidth = 1.15,
  });

  @override
  Widget build(BuildContext context) {
    final borderRadius = BorderRadius.circular(radius);
    final inner = ClipRRect(
      borderRadius: borderRadius,
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: blur, sigmaY: blur),
        child: Container(
          padding: padding,
          decoration: BoxDecoration(
            borderRadius: borderRadius,
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                Colors.white.withValues(alpha: opacity + 0.055),
                Colors.white.withValues(alpha: opacity),
                const Color(0xFF0A0D18).withValues(alpha: 0.38),
              ],
              stops: const [0.0, 0.42, 1.0],
            ),
            border: rainbowRim
                ? null
                : Border.all(
                    color: Colors.white.withValues(alpha: 0.16),
                    width: 0.9,
                  ),
          ),
          child: child,
        ),
      ),
    );

    final wrapped = rainbowRim
        ? Container(
            padding: EdgeInsets.all(rimWidth),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(radius + rimWidth),
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: rimColors ??
                    const [
                      Color(0xAA00F5D4),
                      Color(0xAA38BDF8),
                      Color(0xAAA78BFA),
                      Color(0xAAFB7185),
                      Color(0xAAFBBF24),
                    ],
              ),
              boxShadow: [
                BoxShadow(
                  color: (rimColors?.first ?? const Color(0xFF38BDF8)).withValues(alpha: 0.18),
                  blurRadius: 20,
                  spreadRadius: -4,
                ),
              ],
            ),
            child: inner,
          )
        : inner;

    return margin != null ? Padding(padding: margin!, child: wrapped) : wrapped;
  }
}

/// Primary glowing liquid-glass action button with dark rainbow shimmer.
class RainbowGlassButton extends StatelessWidget {
  final String label;
  final IconData? icon;
  final VoidCallback? onPressed;
  final bool loading;
  final List<Color>? colors;
  final double height;

  const RainbowGlassButton({
    super.key,
    required this.label,
    this.icon,
    this.onPressed,
    this.loading = false,
    this.colors,
    this.height = 52,
  });

  @override
  Widget build(BuildContext context) {
    final activeColors = colors ??
        const [
          Color(0xFF00F5D4),
          Color(0xFF38BDF8),
          Color(0xFFA78BFA),
          Color(0xFFFB7185),
        ];
    final disabled = onPressed == null || loading;
    return Opacity(
      opacity: disabled && !loading ? 0.52 : 1.0,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: disabled ? null : onPressed,
          borderRadius: BorderRadius.circular(height * 0.5),
          child: Ink(
            height: height,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(height * 0.5),
              gradient: LinearGradient(
                begin: Alignment.centerLeft,
                end: Alignment.centerRight,
                colors: activeColors,
              ),
              boxShadow: [
                BoxShadow(
                  color: activeColors.first.withValues(alpha: 0.30),
                  blurRadius: 20,
                  offset: const Offset(0, 6),
                  spreadRadius: -4,
                ),
              ],
            ),
            child: Container(
              margin: const EdgeInsets.all(1.5),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(height * 0.5),
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Colors.black.withValues(alpha: 0.25),
                    Colors.black.withValues(alpha: 0.55),
                  ],
                ),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  if (loading)
                    const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2.2,
                        valueColor: AlwaysStoppedAnimation(Colors.white),
                      ),
                    )
                  else if (icon != null)
                    Icon(icon, color: Colors.white, size: 19),
                  if (loading || icon != null) const SizedBox(width: 8),
                  Text(
                    label,
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w700,
                      fontSize: 14.5,
                      letterSpacing: 0.2,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Compact frosted pill chip button.
class GlassChip extends StatelessWidget {
  final String label;
  final IconData? icon;
  final bool selected;
  final Color? accent;
  final VoidCallback? onTap;

  const GlassChip({
    super.key,
    required this.label,
    this.icon,
    this.selected = false,
    this.accent,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final c = accent ?? const Color(0xFF38BDF8);
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(99),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 8),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(99),
            color: selected ? c.withValues(alpha: 0.22) : Colors.white.withValues(alpha: 0.08),
            border: Border.all(
              color: selected ? c.withValues(alpha: 0.85) : Colors.white.withValues(alpha: 0.14),
              width: selected ? 1.2 : 0.8,
            ),
            boxShadow: selected
                ? [BoxShadow(color: c.withValues(alpha: 0.25), blurRadius: 12, spreadRadius: -3)]
                : null,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[
                Icon(icon, size: 14, color: selected ? Colors.white : Colors.white70),
                const SizedBox(width: 5),
              ],
              Text(
                label,
                style: TextStyle(
                  color: selected ? Colors.white : Colors.white.withValues(alpha: 0.84),
                  fontSize: 12.2,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Gemini-style AI Mode switcher: Neon / Argon / Helium.
class AiModePillSelector extends StatelessWidget {
  final AiMode current;
  final ValueChanged<AiMode> onChanged;
  final bool compact;

  const AiModePillSelector({
    super.key,
    required this.current,
    required this.onChanged,
    this.compact = false,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(99),
        color: Colors.black.withValues(alpha: 0.36),
        border: Border.all(color: Colors.white.withValues(alpha: 0.14), width: 0.8),
      ),
      child: Row(
        mainAxisSize: compact ? MainAxisSize.min : MainAxisSize.max,
        children: AiMode.values.map((mode) {
          final active = mode == current;
          final icon = switch (mode) {
            AiMode.neon => Icons.bolt_rounded,
            AiMode.argon => Icons.auto_awesome_rounded,
            AiMode.helium => Icons.blur_on_rounded,
          };
          final pill = GestureDetector(
            onTap: () => onChanged(mode),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 240),
              curve: Curves.easeOutCubic,
              padding: EdgeInsets.symmetric(
                horizontal: compact ? 10 : 12,
                vertical: compact ? 6 : 9,
              ),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(99),
                gradient: active
                    ? LinearGradient(colors: mode.glowColors.map((e) => e.withValues(alpha: 0.36)).toList())
                    : null,
                border: active
                    ? Border.all(color: mode.primaryAccent.withValues(alpha: 0.85), width: 1.0)
                    : null,
                boxShadow: active
                    ? [
                        BoxShadow(
                          color: mode.primaryAccent.withValues(alpha: 0.28),
                          blurRadius: 12,
                          spreadRadius: -3,
                        )
                      ]
                    : null,
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(icon, size: compact ? 13 : 15, color: active ? Colors.white : Colors.white60),
                  const SizedBox(width: 4),
                  Text(
                    mode.label,
                    style: TextStyle(
                      color: active ? Colors.white : Colors.white70,
                      fontSize: compact ? 11.5 : 12.8,
                      fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                    ),
                  ),
                ],
              ),
            ),
          );
          return compact ? pill : Expanded(child: pill);
        }).toList(),
      ),
    );
  }
}

/// Floating iOS 27 liquid glass bottom dock capsule.
class GlassBottomDock extends StatelessWidget {
  final int currentIndex;
  final ValueChanged<int> onTap;
  final double blur;
  final AiMode aiMode;

  const GlassBottomDock({
    super.key,
    required this.currentIndex,
    required this.onTap,
    required this.blur,
    required this.aiMode,
  });

  @override
  Widget build(BuildContext context) {
    final items = const [
      (Icons.high_quality_rounded, 'Enhance'),
      (Icons.auto_fix_high_rounded, 'AI Studio'),
      (Icons.hub_rounded, 'Hub & Dev'),
    ];
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 14),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(99),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: blur + 4, sigmaY: blur + 4),
          child: Container(
            height: 64,
            padding: const EdgeInsets.all(6),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(99),
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  Colors.white.withValues(alpha: 0.16),
                  Colors.white.withValues(alpha: 0.06),
                  const Color(0xFF070912).withValues(alpha: 0.55),
                ],
              ),
              border: Border.all(color: Colors.white.withValues(alpha: 0.22), width: 1.0),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.45),
                  blurRadius: 24,
                  offset: const Offset(0, 10),
                ),
              ],
            ),
            child: Row(
              children: List.generate(items.length, (i) {
                final active = i == currentIndex;
                final (icon, label) = items[i];
                return Expanded(
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => onTap(i),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 240),
                      curve: Curves.easeOutCubic,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(99),
                        gradient: active
                            ? LinearGradient(
                                colors: aiMode.glowColors.map((e) => e.withValues(alpha: 0.30)).toList(),
                              )
                            : null,
                        border: active
                            ? Border.all(color: Colors.white.withValues(alpha: 0.32), width: 0.9)
                            : null,
                      ),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            icon,
                            size: 20,
                            color: active ? Colors.white : Colors.white60,
                          ),
                          const SizedBox(height: 2),
                          Text(
                            label,
                            style: TextStyle(
                              fontSize: 10.5,
                              fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                              color: active ? Colors.white : Colors.white60,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              }),
            ),
          ),
        ),
      ),
    );
  }
}

/// Optional live FPS counter overlay enabled via Developer Options.
class FpsCounterBadge extends StatefulWidget {
  const FpsCounterBadge({super.key});

  @override
  State<FpsCounterBadge> createState() => _FpsCounterBadgeState();
}

class _FpsCounterBadgeState extends State<FpsCounterBadge> {
  int _frames = 0;
  double _fps = 60;
  Duration? _lastReport;
  Ticker? _ticker;

  @override
  void initState() {
    super.initState();
    _ticker = Ticker((elapsed) {
      _frames++;
      final last = _lastReport;
      if (last == null) {
        _lastReport = elapsed;
        return;
      }
      final diff = (elapsed - last).inMilliseconds;
      if (diff >= 500) {
        if (mounted) {
          setState(() {
            _fps = (_frames * 1000.0 / diff).clamp(1.0, 240.0);
          });
        }
        _frames = 0;
        _lastReport = elapsed;
      }
    })..start();
  }

  @override
  void dispose() {
    _ticker?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(99),
          color: Colors.black.withValues(alpha: 0.65),
          border: Border.all(color: const Color(0xFF00F5D4).withValues(alpha: 0.6), width: 0.8),
        ),
        child: Text(
          '${_fps.round()} FPS',
          style: const TextStyle(
            color: Color(0xFF00F5D4),
            fontSize: 10,
            fontWeight: FontWeight.w700,
            fontFeatures: [FontFeature.tabularFigures()],
          ),
        ),
      ),
    );
  }
}

/// Smooth labeled glass slider row.
class GlassSliderRow extends StatelessWidget {
  final String label;
  final double value;
  final double min;
  final double max;
  final Color accent;
  final ValueChanged<double> onChanged;
  final String? valueText;

  const GlassSliderRow({
    super.key,
    required this.label,
    required this.value,
    required this.min,
    required this.max,
    required this.accent,
    required this.onChanged,
    this.valueText,
  });

  @override
  Widget build(BuildContext context) {
    final text = valueText ?? value.round().toString();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              label,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 12.2,
                fontWeight: FontWeight.w600,
              ),
            ),
            Text(
              text,
              style: TextStyle(
                color: accent,
                fontSize: 11.8,
                fontWeight: FontWeight.w700,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
        SliderTheme(
          data: SliderTheme.of(context).copyWith(
            activeTrackColor: accent,
            inactiveTrackColor: Colors.white.withValues(alpha: 0.14),
            thumbColor: Colors.white,
            overlayColor: accent.withValues(alpha: 0.18),
            trackHeight: 3.2,
            thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7.2),
          ),
          child: Slider(
            value: value.clamp(min, max),
            min: min,
            max: max,
            onChanged: onChanged,
          ),
        ),
      ],
    );
  }
}
