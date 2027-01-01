import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import '../models/edit_models.dart';

/// Interactive Before / After comparison wipe slider for Photo Enhance mode.
/// Shows the REAL AI-upscaled output photo when [enhancedPreviewPath] is provided
/// (zero fake color/brightness filters) with 1× / 2× / 4× Zoom Inspect!
class BeforeAfterPreview extends StatefulWidget {
  final MediaAsset media;
  final EditParams params;
  final String? enhancedPreviewPath;
  final String enhancedBadge;
  final double height;

  const BeforeAfterPreview({
    super.key,
    required this.media,
    required this.params,
    this.enhancedPreviewPath,
    required this.enhancedBadge,
    this.height = 290,
  });

  @override
  State<BeforeAfterPreview> createState() => _BeforeAfterPreviewState();
}

class _BeforeAfterPreviewState extends State<BeforeAfterPreview> {
  double _split = 0.52;
  double _zoom = 1.0;

  @override
  Widget build(BuildContext context) {
    final enhancedPath = widget.enhancedPreviewPath;
    final hasRealEnhanced = enhancedPath != null &&
        enhancedPath.isNotEmpty &&
        File(enhancedPath).existsSync();

    return LayoutBuilder(
      builder: (context, constraints) {
        final w = constraints.maxWidth;
        final h = widget.height;
        final file = File(widget.media.path);

        Widget buildOriginal() {
          return widget.media.isDemo && !file.existsSync()
              ? Image.asset('assets/sample_studio.jpg', fit: BoxFit.contain, width: w, height: h)
              : Image.file(
                  file,
                  fit: BoxFit.contain,
                  width: w,
                  height: h,
                  gaplessPlayback: true,
                  errorBuilder: (_, _, _) => Image.asset('assets/sample_studio.jpg', fit: BoxFit.contain, width: w, height: h),
                );
        }

        Widget buildEnhanced() {
          if (hasRealEnhanced) {
            return Image.file(
              File(enhancedPath),
              fit: BoxFit.contain,
              width: w,
              height: h,
              filterQuality: FilterQuality.high,
              gaplessPlayback: true,
            );
          }
          // When Color Lock is on and not yet processed, show the TRUE untouched original (no fake brightness trick!)
          if (widget.params.colorLock) {
            return buildOriginal();
          }
          return ColorFiltered(
            colorFilter: ColorFilter.matrix(widget.params.toColorMatrix()),
            child: buildOriginal(),
          );
        }

        Widget zoomed(Widget child) {
          if (_zoom <= 1.01) return child;
          return Transform.scale(
            scale: _zoom,
            alignment: Alignment.center,
            child: child,
          );
        }

        return GestureDetector(
          onHorizontalDragUpdate: (d) {
            setState(() => _split = (_split + d.delta.dx / w).clamp(0.04, 0.96));
          },
          onTapDown: (d) {
            setState(() => _split = (d.localPosition.dx / w).clamp(0.04, 0.96));
          },
          child: ClipRRect(
            borderRadius: BorderRadius.circular(24),
            child: Container(
              width: w,
              height: h,
              color: const Color(0xFF070910),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  // Enhanced (right side — real AI upscaled output!)
                  zoomed(buildEnhanced()),
                  // Original (left side clipped layer)
                  ClipRect(
                    clipper: _LeftSplitClipper(_split),
                    child: zoomed(buildOriginal()),
                  ),
                  // Split hairline
                  Positioned(
                    left: w * _split - 1,
                    top: 0,
                    bottom: 0,
                    child: Container(
                      width: 2,
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [
                            Colors.white.withValues(alpha: 0.95),
                            const Color(0xFF38BDF8),
                            Colors.white.withValues(alpha: 0.95),
                          ],
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.6),
                            blurRadius: 8,
                          ),
                        ],
                      ),
                    ),
                  ),
                  // Liquid glass handle knob
                  Positioned(
                    left: w * _split - 18,
                    top: h * 0.5 - 18,
                    child: Container(
                      width: 36,
                      height: 36,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: Colors.black.withValues(alpha: 0.62),
                        border: Border.all(color: Colors.white.withValues(alpha: 0.85), width: 1.4),
                        boxShadow: [
                          BoxShadow(
                            color: const Color(0xFF38BDF8).withValues(alpha: 0.35),
                            blurRadius: 12,
                          ),
                        ],
                      ),
                      child: const Icon(Icons.compare_arrows_rounded, color: Colors.white, size: 18),
                    ),
                  ),
                  // Corner labels
                  Positioned(
                    left: 10,
                    top: 10,
                    child: _badge('ORIGINAL', Colors.black54, Colors.white70),
                  ),
                  Positioned(
                    right: 10,
                    top: 10,
                    child: _badge(
                      hasRealEnhanced ? widget.enhancedBadge : 'PREVIEW (${widget.params.resolution.label})',
                      hasRealEnhanced ? const Color(0xCC059669) : const Color(0xAA0EA5E9),
                      Colors.white,
                    ),
                  ),
                  // Zoom Inspect toggle (1x / 2x / 4x) to compare razor-sharp pixels!
                  Positioned(
                    right: 10,
                    bottom: 10,
                    child: GestureDetector(
                      onTap: () {
                        setState(() {
                          _zoom = _zoom == 1.0 ? 2.0 : (_zoom == 2.0 ? 4.0 : 1.0);
                        });
                      },
                      child: _badge(
                        'ZOOM ${_zoom.round()}×',
                        Colors.black.withValues(alpha: 0.72),
                        const Color(0xFF00F5D4),
                      ),
                    ),
                  ),
                  if (!hasRealEnhanced && widget.params.colorLock)
                    Positioned(
                      left: 10,
                      bottom: 10,
                      child: _badge('TAP UPSCALE FOR REAL AI', Colors.black.withValues(alpha: 0.68), Colors.white70),
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _badge(String text, Color bg, Color fg) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(99),
          color: bg,
          border: Border.all(color: Colors.white.withValues(alpha: 0.25), width: 0.7),
        ),
        child: Text(
          text,
          style: TextStyle(color: fg, fontSize: 10, fontWeight: FontWeight.w800, letterSpacing: 0.5),
        ),
      );
}

class _LeftSplitClipper extends CustomClipper<Rect> {
  final double split;
  _LeftSplitClipper(this.split);

  @override
  Rect getClip(Size size) => Rect.fromLTRB(0, 0, size.width * split, size.height);

  @override
  bool shouldReclip(covariant _LeftSplitClipper oldClipper) => oldClipper.split != split;
}

/// Full-screen pinch-to-zoom inspector (1×–10×) with clean Generated / Original toggle pills.
class FullScreenZoomViewer extends StatefulWidget {
  final String originalPath;
  final String generatedPath;
  final String title;
  final String subtitle;

  const FullScreenZoomViewer({
    super.key,
    required this.originalPath,
    required this.generatedPath,
    required this.title,
    required this.subtitle,
  });

  @override
  State<FullScreenZoomViewer> createState() => _FullScreenZoomViewerState();
}

class _FullScreenZoomViewerState extends State<FullScreenZoomViewer> {
  final TransformationController _tx = TransformationController();
  bool _showOriginal = false;
  double _zoom = 1.0;

  @override
  void dispose() {
    _tx.dispose();
    super.dispose();
  }

  void _setZoom(double z) {
    setState(() {
      _zoom = z;
      _tx.value = Matrix4.identity()..scaleByDouble(z, z, 1.0, 1.0);
    });
  }

  @override
  Widget build(BuildContext context) {
    final activePath = _showOriginal ? widget.originalPath : widget.generatedPath;
    final f = File(activePath);

    return Scaffold(
      backgroundColor: const Color(0xFF04060D),
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
              child: Row(
                children: [
                  IconButton(
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close_rounded, color: Colors.white),
                  ),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          widget.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(color: Colors.white, fontSize: 14.5, fontWeight: FontWeight.w800),
                        ),
                        Text(
                          widget.subtitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(color: Color(0xFF94A3B8), fontSize: 11.2),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            // Clean tab pills (no wipe slider!)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(
                children: [
                  Expanded(
                    child: _pill('Generated HD', !_showOriginal, const Color(0xFF34D399), () {
                      setState(() => _showOriginal = false);
                    }),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _pill('Original', _showOriginal, const Color(0xFF38BDF8), () {
                      setState(() => _showOriginal = true);
                    }),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),
            Expanded(
              child: InteractiveViewer(
                transformationController: _tx,
                minScale: 1.0,
                maxScale: 10.0,
                onInteractionEnd: (_) {
                  setState(() => _zoom = _tx.value.getMaxScaleOnAxis().clamp(1.0, 10.0));
                },
                child: Center(
                  child: f.existsSync()
                      ? Image.file(
                          f,
                          fit: BoxFit.contain,
                          filterQuality: FilterQuality.high,
                          gaplessPlayback: true,
                        )
                      : Image.asset('assets/sample_studio.jpg', fit: BoxFit.contain),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [1.0, 2.0, 4.0, 8.0].map((z) {
                  final active = (_zoom - z).abs() < 0.35;
                  return Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 5),
                    child: GestureDetector(
                      onTap: () => _setZoom(z),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(99),
                          color: active ? const Color(0xFF00F5D4).withValues(alpha: 0.22) : Colors.white10,
                          border: Border.all(
                            color: active ? const Color(0xFF00F5D4) : Colors.white24,
                          ),
                        ),
                        child: Text(
                          '${z.round()}×',
                          style: TextStyle(
                            color: active ? const Color(0xFF00F5D4) : Colors.white70,
                            fontSize: 12,
                            fontWeight: FontWeight.w800,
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
      ),
    );
  }

  Widget _pill(String label, bool active, Color accent, VoidCallback onTap) => GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 9),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(99),
            color: active ? accent.withValues(alpha: 0.22) : Colors.white10,
            border: Border.all(color: active ? accent : Colors.white24),
          ),
          child: Text(
            label,
            style: TextStyle(
              color: active ? Colors.white : Colors.white60,
              fontSize: 12.2,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
      );
}

/// Live photo/video preview for Studio AI Chat mode.
class LiveMediaPreview extends StatelessWidget {
  final MediaAsset? media;
  final EditParams params;
  final double height;
  final VoidCallback? onPickPhoto;
  final VoidCallback? onPickVideo;
  final VoidCallback? onTryDemo;

  const LiveMediaPreview({
    super.key,
    required this.media,
    required this.params,
    this.height = 220,
    this.onPickPhoto,
    this.onPickVideo,
    this.onTryDemo,
  });

  @override
  Widget build(BuildContext context) {
    final m = media;
    if (m == null) {
      return Container(
        height: height,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(22),
          color: Colors.black.withValues(alpha: 0.34),
          border: Border.all(color: Colors.white.withValues(alpha: 0.14), width: 0.9),
        ),
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.perm_media_rounded, color: Colors.white60, size: 32),
              const SizedBox(height: 8),
              const Text(
                'Add a Photo or Video to Edit',
                style: TextStyle(color: Colors.white, fontSize: 13.5, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                alignment: WrapAlignment.center,
                children: [
                  _miniAction('Photo', Icons.photo_rounded, onPickPhoto),
                  _miniAction('Video', Icons.videocam_rounded, onPickVideo),
                  _miniAction('Demo', Icons.auto_awesome_rounded, onTryDemo),
                ],
              ),
            ],
          ),
        ),
      );
    }

    Widget content = m.isVideo
        ? NativeVideoPreview(path: m.path, params: params)
        : ColorFiltered(
            colorFilter: ColorFilter.matrix(params.toColorMatrix()),
            child: Transform(
              alignment: Alignment.center,
              transform: Matrix4.identity()
                ..rotateZ(params.rotation * math.pi / 180.0)
                ..scaleByDouble(params.flipH ? -1.0 : 1.0, params.flipV ? -1.0 : 1.0, 1.0, 1.0),
              child: Image.file(
                File(m.path),
                fit: BoxFit.contain,
                gaplessPlayback: true,
                errorBuilder: (_, _, _) => Image.asset('assets/sample_studio.jpg', fit: BoxFit.contain),
              ),
            ),
          );

    if (params.aspectNumeric != null && !m.isVideo) {
      content = AspectRatio(
        aspectRatio: params.aspectNumeric!,
        child: ClipRect(child: content),
      );
    }

    return ClipRRect(
      borderRadius: BorderRadius.circular(22),
      child: Container(
        height: height,
        width: double.infinity,
        color: Colors.black.withValues(alpha: 0.6),
        child: Stack(
          alignment: Alignment.center,
          children: [
            Positioned.fill(child: Center(child: content)),
            if (params.vignette > 1 && !m.isVideo)
              IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: RadialGradient(
                      radius: 0.92,
                      colors: [
                        Colors.transparent,
                        Colors.black.withValues(alpha: (params.vignette / 100.0 * 0.65).clamp(0.0, 0.7)),
                      ],
                    ),
                  ),
                ),
              ),
            if (params.watermarkText.isNotEmpty)
              Positioned(
                right: 12,
                bottom: m.isVideo ? 46 : 12,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(99),
                    color: Colors.black.withValues(alpha: 0.50),
                    border: Border.all(color: Colors.white.withValues(alpha: 0.4), width: 0.8),
                  ),
                  child: Text(
                    params.watermarkText,
                    style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w700),
                  ),
                ),
              ),
            Positioned(
              left: 10,
              top: 10,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(99),
                  color: Colors.black.withValues(alpha: 0.62),
                  border: Border.all(color: Colors.white.withValues(alpha: 0.2), width: 0.7),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      m.isVideo ? Icons.videocam_rounded : Icons.photo_rounded,
                      size: 11,
                      color: const Color(0xFF00F5D4),
                    ),
                    const SizedBox(width: 4),
                    Text(
                      '${m.resolutionTag} → ${params.resolution.label}',
                      style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w700),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _miniAction(String label, IconData icon, VoidCallback? onTap) => GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(99),
            color: Colors.white.withValues(alpha: 0.12),
            border: Border.all(color: Colors.white.withValues(alpha: 0.22), width: 0.8),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 13, color: Colors.white),
              const SizedBox(width: 5),
              Text(label, style: const TextStyle(color: Colors.white, fontSize: 11.5, fontWeight: FontWeight.w600)),
            ],
          ),
        ),
      );
}

/// Native TextureView Video Player wrapper synced with live color grading, speed & mute.
class NativeVideoPreview extends StatefulWidget {
  final String path;
  final EditParams params;
  const NativeVideoPreview({super.key, required this.path, required this.params});

  @override
  State<NativeVideoPreview> createState() => _NativeVideoPreviewState();
}

class _NativeVideoPreviewState extends State<NativeVideoPreview> {
  MethodChannel? _vc;
  bool _playing = true;
  int _posMs = 0;
  int _durMs = 1000;
  Timer? _pollTimer;

  @override
  void didUpdateWidget(covariant NativeVideoPreview oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.path != widget.path) {
      _vc?.invokeMethod('setSource', {'path': widget.path});
    }
    if (oldWidget.params.mute != widget.params.mute) {
      _vc?.invokeMethod('setMuted', {'muted': widget.params.mute});
    }
    if ((oldWidget.params.speed - widget.params.speed).abs() > 0.01) {
      _vc?.invokeMethod('setSpeed', {'speed': widget.params.speed});
    }
    _syncMatrix();
  }

  void _syncMatrix() {
    // Color grading preview is rendered once via Flutter ColorFiltered above AndroidView
    // to match the exported MP4 shader accurately without double-filtering on API 31+.
  }

  void _onPlatformViewCreated(int id) {
    _vc = MethodChannel('com.ai.enhancer/video_view_$id');
    _vc!.setMethodCallHandler((call) async {
      if (call.method == 'onPrepared' && mounted) {
        final args = call.arguments as Map?;
        setState(() {
          _durMs = ((args?['durationMs'] as num?)?.toInt() ?? 1000).clamp(1, 36000000);
          _playing = true;
        });
        _vc?.invokeMethod('setMuted', {'muted': widget.params.mute});
        _vc?.invokeMethod('setSpeed', {'speed': widget.params.speed});
        _syncMatrix();
      }
    });
    _pollTimer?.cancel();
    _pollTimer = Timer.periodic(const Duration(milliseconds: 350), (_) async {
      if (!mounted || _vc == null) return;
      try {
        final st = await _vc!.invokeMethod<Map<dynamic, dynamic>>('getPosition');
        if (st != null && mounted) {
          setState(() {
            _posMs = (st['positionMs'] as num?)?.toInt() ?? 0;
            final d = (st['durationMs'] as num?)?.toInt() ?? 0;
            if (d > 0) _durMs = d;
            _playing = st['isPlaying'] as bool? ?? _playing;
          });
        }
      } catch (_) {}
    });
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    super.dispose();
  }

  String _fmt(int ms) {
    final s = (ms / 1000).floor();
    return '${(s ~/ 60).toString().padLeft(2, '0')}:${(s % 60).toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        ColorFiltered(
          colorFilter: ColorFilter.matrix(widget.params.toColorMatrix()),
          child: Transform(
            alignment: Alignment.center,
            transform: Matrix4.identity()
              ..rotateZ(widget.params.rotation * math.pi / 180.0)
              ..scaleByDouble(widget.params.flipH ? -1.0 : 1.0, widget.params.flipV ? -1.0 : 1.0, 1.0, 1.0),
            child: AndroidView(
              viewType: 'com.ai.enhancer/video_preview',
              creationParams: {'path': widget.path},
              creationParamsCodec: const StandardMessageCodec(),
              onPlatformViewCreated: _onPlatformViewCreated,
            ),
          ),
        ),
        Positioned(
          left: 8,
          right: 8,
          bottom: 8,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(99),
              color: Colors.black.withValues(alpha: 0.65),
              border: Border.all(color: Colors.white.withValues(alpha: 0.16), width: 0.7),
            ),
            child: Row(
              children: [
                GestureDetector(
                  onTap: () {
                    if (_playing) {
                      _vc?.invokeMethod('pause');
                    } else {
                      _vc?.invokeMethod('play');
                    }
                    setState(() => _playing = !_playing);
                  },
                  child: Icon(_playing ? Icons.pause_rounded : Icons.play_arrow_rounded, color: Colors.white, size: 20),
                ),
                const SizedBox(width: 6),
                Text(_fmt(_posMs), style: const TextStyle(color: Colors.white70, fontSize: 10)),
                Expanded(
                  child: SliderTheme(
                    data: SliderTheme.of(context).copyWith(
                      trackHeight: 2.2,
                      thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 5),
                      activeTrackColor: const Color(0xFF00F5D4),
                      inactiveTrackColor: Colors.white24,
                      thumbColor: Colors.white,
                      overlayShape: SliderComponentShape.noOverlay,
                    ),
                    child: Slider(
                      value: _posMs.clamp(0, _durMs).toDouble(),
                      min: 0,
                      max: _durMs.toDouble(),
                      onChanged: (v) {
                        setState(() => _posMs = v.round());
                        _vc?.invokeMethod('seekTo', {'ms': v.round()});
                      },
                    ),
                  ),
                ),
                Text(_fmt(_durMs), style: const TextStyle(color: Colors.white70, fontSize: 10)),
                const SizedBox(width: 6),
                Icon(
                  widget.params.mute ? Icons.volume_off_rounded : Icons.volume_up_rounded,
                  size: 15,
                  color: widget.params.mute ? const Color(0xFFFB7185) : Colors.white70,
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
