import 'package:material_ui/material_ui.dart';
import '../models/edit_models.dart';
import '../widgets/liquid_glass.dart';
import '../widgets/media_views.dart';

class EnhanceScreen extends StatefulWidget {
  final MediaAsset? media;
  final EditParams params;
  final AppSettings settings;
  final AiModelStatus modelStatus;
  final bool downloadingModel;
  final double modelProgress;
  final String modelStatusText;
  final bool exporting;
  final double exportProgress;
  final String exportStatus;
  final ExportResult? lastExport;
  final ValueChanged<EditParams> onParamsChanged;
  final ValueChanged<AiMode> onModeChanged;
  final ValueChanged<String> onEngineChanged;
  final VoidCallback onDownloadModel;
  final VoidCallback onCancelModelDownload;
  final VoidCallback onPickPhoto;
  final VoidCallback onPickBatchPhotos;
  final VoidCallback onTryDemo;
  final VoidCallback onExport;
  final VoidCallback onCancelExport;
  final VoidCallback onSendToStudio;
  final ValueChanged<ExportResult> onShareExport;

  const EnhanceScreen({
    super.key,
    required this.media,
    required this.params,
    required this.settings,
    required this.modelStatus,
    required this.downloadingModel,
    required this.modelProgress,
    required this.modelStatusText,
    required this.exporting,
    required this.exportProgress,
    required this.exportStatus,
    required this.lastExport,
    required this.onParamsChanged,
    required this.onModeChanged,
    required this.onEngineChanged,
    required this.onDownloadModel,
    required this.onCancelModelDownload,
    required this.onPickPhoto,
    required this.onPickBatchPhotos,
    required this.onTryDemo,
    required this.onExport,
    required this.onCancelExport,
    required this.onSendToStudio,
    required this.onShareExport,
  });

  @override
  State<EnhanceScreen> createState() => _EnhanceScreenState();
}

class _EnhanceScreenState extends State<EnhanceScreen> {
  bool _showFineControls = false;

  String _predictedDims(MediaAsset m, ResolutionPreset preset) {
    if (m.width <= 0 || m.height <= 0) return m.resolutionTag;
    const maxCap = 15360;
    final factor = preset.scaleFactor;
    if (factor != null) {
      var w = m.width * factor;
      var h = m.height * factor;
      final longSide = w > h ? w : h;
      if (longSide > maxCap) {
        final s = maxCap / longSide;
        w = (w * s).round();
        h = (h * s).round();
      }
      w = (w ~/ 2) * 2;
      h = (h ~/ 2) * 2;
      return '$w×$h';
    }
    final longEdge = preset.longEdge;
    if (longEdge == null) return m.resolutionTag;
    final srcLong = m.width > m.height ? m.width : m.height;
    final scale = longEdge / srcLong;
    final w = ((m.width * scale).round() ~/ 2) * 2;
    final h = ((m.height * scale).round() ~/ 2) * 2;
    return '$w×$h';
  }

  @override
  Widget build(BuildContext context) {
    final m = widget.media;
    final blur = widget.settings.glassBlur;
    final mode = widget.settings.aiMode;
    final accent = mode.primaryAccent;
    final isPhotoReady = m != null && !m.isVideo;
    final useAi = widget.settings.enhancerEngine == 'ai';
    final realPreview = (widget.lastExport != null && !widget.lastExport!.isVideo && widget.lastExport!.previewPath.isNotEmpty)
        ? widget.lastExport!.previewPath
        : null;

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 110),
      physics: const BouncingScrollPhysics(),
      children: [
        // Hero Header
        Row(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(14),
              child: Image.asset('assets/app_logo.png', width: 42, height: 42, fit: BoxFit.cover),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Ai Enhancer',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 20,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.4,
                    ),
                  ),
                  Text(
                    'Real 2× / 4× / 8K / 16K • Original Colors',
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.65),
                      fontSize: 11.6,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(99),
                color: (widget.params.colorLock ? const Color(0xFF34D399) : const Color(0xFFFBBF24))
                    .withValues(alpha: 0.16),
                border: Border.all(
                  color: (widget.params.colorLock ? const Color(0xFF34D399) : const Color(0xFFFBBF24))
                      .withValues(alpha: 0.6),
                  width: 0.8,
                ),
              ),
              child: Text(
                widget.params.colorLock ? 'COLOR LOCK' : 'CUSTOM COLOR',
                style: TextStyle(
                  color: widget.params.colorLock ? const Color(0xFF34D399) : const Color(0xFFFBBF24),
                  fontSize: 9.5,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.6,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),

        // Real Before / After Comparison Viewer with 1x/2x/4x Zoom Inspect
        LiquidGlassCard(
          blur: blur,
          radius: 28,
          rainbowRim: true,
          rimColors: mode.glowColors.map((c) => c.withValues(alpha: 0.72)).toList(),
          padding: const EdgeInsets.all(10),
          child: isPhotoReady
              ? Column(
                  children: [
                    BeforeAfterPreview(
                      key: ValueKey('${m.path}_${realPreview ?? "orig"}_${widget.lastExport?.elapsedMs ?? 0}'),
                      media: m,
                      params: widget.params,
                      enhancedPreviewPath: realPreview,
                      enhancedBadge: realPreview != null
                          ? '${widget.lastExport!.width}×${widget.lastExport!.height}'
                          : '${widget.params.resolution.label} • ${useAi && widget.modelStatus.ready ? "AI" : "GPU"}',
                      height: 286,
                    ),
                    const SizedBox(height: 10),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              '${m.resolutionTag}  →  ${_predictedDims(m, widget.params.resolution)}',
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 11.8,
                                fontWeight: FontWeight.w700,
                                fontFeatures: [FontFeature.tabularFigures()],
                              ),
                            ),
                          ),
                          GlassChip(
                            label: 'Change',
                            icon: Icons.photo_library_rounded,
                            onTap: widget.onPickPhoto,
                          ),
                          const SizedBox(width: 6),
                          GlassChip(
                            label: 'Batch',
                            icon: Icons.collections_rounded,
                            onTap: widget.onPickBatchPhotos,
                          ),
                          const SizedBox(width: 6),
                          GlassChip(
                            label: 'Edit',
                            icon: Icons.auto_fix_high_rounded,
                            accent: accent,
                            selected: true,
                            onTap: widget.onSendToStudio,
                          ),
                        ],
                      ),
                    ),
                  ],
                )
              : Container(
                  height: 268,
                  width: double.infinity,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(22),
                    color: Colors.black.withValues(alpha: 0.28),
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Container(
                        width: 64,
                        height: 64,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          gradient: LinearGradient(
                            colors: mode.glowColors.map((c) => c.withValues(alpha: 0.30)).toList(),
                          ),
                          border: Border.all(color: Colors.white.withValues(alpha: 0.32), width: 1.0),
                        ),
                        child: const Icon(Icons.high_quality_rounded, color: Colors.white, size: 30),
                      ),
                      const SizedBox(height: 14),
                      const Text(
                        'Upscale Resolution 2× & 4×',
                        style: TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w800),
                      ),
                      const SizedBox(height: 5),
                      Text(
                        'Real-ESRGAN 4× AI • Zero color shift • Pixel-sharp edges',
                        style: TextStyle(color: Colors.white.withValues(alpha: 0.62), fontSize: 11.8),
                      ),
                      const SizedBox(height: 18),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        child: Row(
                          children: [
                            Expanded(
                              child: RainbowGlassButton(
                                label: 'Pick Photo',
                                icon: Icons.add_photo_alternate_rounded,
                                colors: mode.glowColors,
                                height: 46,
                                onPressed: widget.onPickPhoto,
                              ),
                            ),
                            const SizedBox(width: 8),
                            GlassChip(
                              label: 'Batch',
                              icon: Icons.collections_rounded,
                              onTap: widget.onPickBatchPhotos,
                            ),
                            const SizedBox(width: 8),
                            GlassChip(
                              label: 'Demo',
                              icon: Icons.auto_awesome_rounded,
                              accent: const Color(0xFFFBBF24),
                              selected: true,
                              onTap: widget.onTryDemo,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
        ),
        const SizedBox(height: 14),

        // Real AI Engine vs Fast 2-Pass GPU Shader selector + Model downloader
        LiquidGlassCard(
          blur: blur,
          radius: 24,
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text(
                    'Upscaler AI Engine',
                    style: TextStyle(color: Colors.white, fontSize: 13.2, fontWeight: FontWeight.w700),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(99),
                      color: (widget.modelStatus.ready ? const Color(0xFF34D399) : const Color(0xFFFBBF24))
                          .withValues(alpha: 0.16),
                    ),
                    child: Text(
                      widget.modelStatus.ready ? 'AI READY (${widget.modelStatus.sizeLabel})' : 'DOWNLOAD NEEDED',
                      style: TextStyle(
                        color: widget.modelStatus.ready ? const Color(0xFF34D399) : const Color(0xFFFBBF24),
                        fontSize: 9.4,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: GlassChip(
                      label: 'Real-ESRGAN 4× AI',
                      icon: Icons.memory_rounded,
                      accent: accent,
                      selected: useAi,
                      onTap: () => widget.onEngineChanged('ai'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: GlassChip(
                      label: 'Fast 2-Pass GPU',
                      icon: Icons.bolt_rounded,
                      accent: const Color(0xFF00F5D4),
                      selected: !useAi,
                      onTap: () => widget.onEngineChanged('fast_gpu'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 9),
              Text(
                useAi
                    ? 'Full-resolution strip-streamed ONNX Real-ESRGAN (${widget.settings.aiTileSize}px tiles, <40 MB RAM). Reconstructs sharp edges & detail without changing colors.'
                    : 'Pass 1: 16-tap Catmull-Rom + de-blocking. Pass 2: Anime4K Sobel edge reconstruction + luma-only CAS boost with zero color shift.',
                style: TextStyle(color: Colors.white.withValues(alpha: 0.64), fontSize: 11.1, height: 1.35),
              ),
              if (useAi && !widget.modelStatus.ready && !widget.downloadingModel) ...[
                const SizedBox(height: 10),
                RainbowGlassButton(
                  label: 'Download Real-ESRGAN 4× Model (~4.7 MB)',
                  icon: Icons.cloud_download_rounded,
                  colors: const [Color(0xFF34D399), Color(0xFF38BDF8)],
                  height: 44,
                  onPressed: widget.onDownloadModel,
                ),
              ],
              if (widget.downloadingModel) ...[
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(99),
                        child: LinearProgressIndicator(
                          value: widget.modelProgress.clamp(0.02, 1.0),
                          minHeight: 6,
                          backgroundColor: Colors.white12,
                          valueColor: const AlwaysStoppedAnimation(Color(0xFF34D399)),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    GlassChip(
                      label: 'Cancel',
                      onTap: widget.onCancelModelDownload,
                    ),
                  ],
                ),
                const SizedBox(height: 5),
                Text(
                  widget.modelStatusText,
                  style: const TextStyle(color: Colors.white70, fontSize: 11),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 12),

        // Scale Multiplier / Resolution Picker (2x, 4x, 8K, 16K) + Color Lock toggle
        LiquidGlassCard(
          blur: blur,
          radius: 24,
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text(
                    'Upscale Multiplier / Target',
                    style: TextStyle(color: Colors.white, fontSize: 13.2, fontWeight: FontWeight.w700),
                  ),
                  Text(
                    widget.params.colorLock ? '0% color shift' : 'Custom color active',
                    style: TextStyle(
                      color: widget.params.colorLock ? const Color(0xFF34D399) : const Color(0xFFFBBF24),
                      fontSize: 10.6,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  ResolutionPreset.x2,
                  ResolutionPreset.x4,
                  ResolutionPreset.r8k,
                  ResolutionPreset.r16k,
                ].map((preset) {
                  final active = widget.params.resolution == preset;
                  final isAiScale = preset == ResolutionPreset.x2 || preset == ResolutionPreset.x4;
                  return Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 3),
                      child: GestureDetector(
                        onTap: () => widget.onParamsChanged(widget.params.copyWith(resolution: preset)),
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 220),
                          padding: const EdgeInsets.symmetric(vertical: 11),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(16),
                            gradient: active
                                ? LinearGradient(
                                    colors: isAiScale
                                        ? mode.glowColors.map((e) => e.withValues(alpha: 0.36)).toList()
                                        : [accent.withValues(alpha: 0.28), accent.withValues(alpha: 0.14)],
                                  )
                                : null,
                            color: active ? null : Colors.white.withValues(alpha: 0.06),
                            border: Border.all(
                              color: active ? accent.withValues(alpha: 0.9) : Colors.white.withValues(alpha: 0.12),
                              width: active ? 1.2 : 0.8,
                            ),
                          ),
                          child: Column(
                            children: [
                              Text(
                                preset.label,
                                style: TextStyle(
                                  color: active ? Colors.white : Colors.white70,
                                  fontSize: 15.5,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                preset.dimsHint,
                                style: TextStyle(
                                  color: active ? Colors.white.withValues(alpha: 0.85) : Colors.white38,
                                  fontSize: 9.5,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  );
                }).toList(),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: GlassChip(
                      label: widget.params.colorLock ? 'Color Lock: ON' : 'Color Lock: OFF',
                      icon: widget.params.colorLock ? Icons.lock_rounded : Icons.lock_open_rounded,
                      accent: const Color(0xFF34D399),
                      selected: widget.params.colorLock,
                      onTap: () {
                        final nextLock = !widget.params.colorLock;
                        widget.onParamsChanged(
                          nextLock
                              ? EditParams.autoEnhance(mode, resolution: widget.params.resolution)
                              : widget.params.copyWith(colorLock: false),
                        );
                      },
                    ),
                  ),
                  const SizedBox(width: 8),
                  GlassChip(
                    label: _showFineControls ? 'Hide' : 'Detail Tune',
                    icon: Icons.tune_rounded,
                    selected: _showFineControls,
                    onTap: () => setState(() => _showFineControls = !_showFineControls),
                  ),
                ],
              ),
            ],
          ),
        ),

        if (_showFineControls) ...[
          const SizedBox(height: 12),
          LiquidGlassCard(
            blur: blur,
            radius: 24,
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  widget.params.colorLock
                      ? 'Pure detail & de-block controls (color sliders locked at 0).'
                      : 'Color Lock is OFF — color edits will apply on export.',
                  style: TextStyle(color: Colors.white.withValues(alpha: 0.6), fontSize: 10.8),
                ),
                const SizedBox(height: 6),
                GlassSliderRow(
                  label: 'Edge Sharpness (GPU Fallback)',
                  value: widget.params.sharpness,
                  min: 0,
                  max: 100,
                  accent: accent,
                  onChanged: (v) => widget.onParamsChanged(widget.params.copyWith(sharpness: v)),
                ),
                GlassSliderRow(
                  label: 'Noise / De-block Strength',
                  value: widget.params.denoise,
                  min: 0,
                  max: 100,
                  accent: accent,
                  onChanged: (v) => widget.onParamsChanged(widget.params.copyWith(denoise: v)),
                ),
                if (!widget.params.colorLock) ...[
                  GlassSliderRow(
                    label: 'Exposure',
                    value: widget.params.exposure,
                    min: -100,
                    max: 100,
                    accent: const Color(0xFFFBBF24),
                    onChanged: (v) => widget.onParamsChanged(widget.params.copyWith(exposure: v)),
                  ),
                  GlassSliderRow(
                    label: 'Vibrance',
                    value: widget.params.vibrance,
                    min: -100,
                    max: 100,
                    accent: const Color(0xFFFBBF24),
                    onChanged: (v) => widget.onParamsChanged(widget.params.copyWith(vibrance: v)),
                  ),
                ],
              ],
            ),
          ),
        ],

        const SizedBox(height: 12),

        // AI Mode selector (Neon / Argon / Helium)
        LiquidGlassCard(
          blur: blur,
          radius: 24,
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text(
                    'Processing Profile',
                    style: TextStyle(color: Colors.white, fontSize: 13.2, fontWeight: FontWeight.w700),
                  ),
                  Text(
                    mode.tagline,
                    style: TextStyle(color: accent, fontSize: 11.2, fontWeight: FontWeight.w700),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              AiModePillSelector(
                current: mode,
                onChanged: (next) {
                  widget.onModeChanged(next);
                  widget.onParamsChanged(
                    widget.params.colorLock
                        ? EditParams.autoEnhance(next, resolution: widget.params.resolution)
                        : widget.params,
                  );
                },
              ),
            ],
          ),
        ),

        const SizedBox(height: 14),

        // Export CTA + Progress / Cancel
        RainbowGlassButton(
          label: widget.exporting
              ? '${(widget.exportProgress * 100).round()}%  Upscaling...'
              : 'Upscale & Save ${widget.params.resolution.label} (${widget.params.colorLock ? "Original Colors" : "Custom Color"})',
          icon: Icons.high_quality_rounded,
          loading: widget.exporting,
          colors: mode.glowColors,
          height: 56,
          onPressed: isPhotoReady ? widget.onExport : widget.onPickPhoto,
        ),

        if (widget.exporting) ...[
          const SizedBox(height: 10),
          LiquidGlassCard(
            blur: blur,
            radius: 18,
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(99),
                        child: LinearProgressIndicator(
                          value: widget.exportProgress.clamp(0.02, 1.0),
                          minHeight: 6,
                          backgroundColor: Colors.white.withValues(alpha: 0.12),
                          valueColor: AlwaysStoppedAnimation(accent),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    GlassChip(
                      label: 'Cancel',
                      icon: Icons.close_rounded,
                      accent: const Color(0xFFFB7185),
                      onTap: widget.onCancelExport,
                    ),
                  ],
                ),
                const SizedBox(height: 7),
                Text(
                  widget.exportStatus,
                  style: TextStyle(color: Colors.white.withValues(alpha: 0.78), fontSize: 11.5),
                ),
              ],
            ),
          ),
        ],

        if (widget.lastExport != null && !widget.lastExport!.isVideo && !widget.exporting) ...[
          const SizedBox(height: 12),
          LiquidGlassCard(
            blur: blur,
            radius: 22,
            rainbowRim: true,
            rimColors: const [Color(0x9934D399), Color(0x9938BDF8)],
            padding: const EdgeInsets.all(14),
            child: Row(
              children: [
                const Icon(Icons.check_circle_rounded, color: Color(0xFF34D399), size: 28),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        widget.lastExport!.inputWidth > 0
                            ? '${widget.lastExport!.inputWidth}×${widget.lastExport!.inputHeight} → ${widget.lastExport!.width}×${widget.lastExport!.height}'
                            : 'Saved ${widget.lastExport!.width}×${widget.lastExport!.height}',
                        style: const TextStyle(color: Colors.white, fontSize: 12.6, fontWeight: FontWeight.w700),
                      ),
                      Text(
                        '${widget.lastExport!.engineUsed.isNotEmpty ? widget.lastExport!.engineUsed : "Saved"} • ${widget.lastExport!.sizeLabel} • ${(widget.lastExport!.elapsedMs / 1000).toStringAsFixed(1)}s',
                        style: TextStyle(color: Colors.white.withValues(alpha: 0.65), fontSize: 10.8),
                      ),
                    ],
                  ),
                ),
                GlassChip(
                  label: 'Share',
                  icon: Icons.share_rounded,
                  selected: true,
                  accent: const Color(0xFF34D399),
                  onTap: () => widget.onShareExport(widget.lastExport!),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}
