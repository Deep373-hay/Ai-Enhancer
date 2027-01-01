import 'dart:io';
import 'package:material_ui/material_ui.dart';
import '../models/edit_models.dart';
import '../widgets/liquid_glass.dart';
import '../widgets/media_views.dart';

/// Gemini / ChatGPT-style AI Photo & Video Generator screen (NO wipe slider!).
/// Upload Photo or Video -> optional prompt -> pick 2×/4×/4K/8K/16K -> Generate -> crisp Result Card.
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
  final VoidCallback onPickVideo;
  final VoidCallback onPickBatchPhotos;
  final VoidCallback onTryDemo;
  final ValueChanged<String> onGenerate;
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
    required this.onPickVideo,
    required this.onPickBatchPhotos,
    required this.onTryDemo,
    required this.onGenerate,
    required this.onCancelExport,
    required this.onSendToStudio,
    required this.onShareExport,
  });

  @override
  State<EnhanceScreen> createState() => _EnhanceScreenState();
}

class _EnhanceScreenState extends State<EnhanceScreen> {
  final TextEditingController _promptCtrl = TextEditingController();
  final ScrollController _scrollCtrl = ScrollController();
  bool _showOriginalInResult = false;

  @override
  void didUpdateWidget(covariant EnhanceScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.lastExport != null && widget.lastExport != oldWidget.lastExport) {
      setState(() => _showOriginalInResult = false);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_scrollCtrl.hasClients) {
          _scrollCtrl.animateTo(
            _scrollCtrl.position.maxScrollExtent,
            duration: const Duration(milliseconds: 420),
            curve: Curves.easeOutCubic,
          );
        }
      });
    }
  }

  @override
  void dispose() {
    _promptCtrl.dispose();
    _scrollCtrl.dispose();
    super.dispose();
  }

  ({int w, int h}) _computeOutputDims(MediaAsset m, ResolutionPreset preset) {
    if (m.width <= 0 || m.height <= 0) return (w: 0, h: 0);
    final maxCap = m.isVideo ? 7680 : 15360;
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
      return (w: (w ~/ 2) * 2, h: (h ~/ 2) * 2);
    }
    final longEdge = preset.longEdge;
    if (longEdge == null) return (w: m.width, h: m.height);
    final srcLong = m.width > m.height ? m.width : m.height;
    final targetLong = m.isVideo && longEdge > 7680 ? 7680 : longEdge;
    final scale = targetLong / srcLong;
    final w = ((m.width * scale).round() ~/ 2) * 2;
    final h = ((m.height * scale).round() ~/ 2) * 2;
    return (w: w.clamp(64, maxCap), h: h.clamp(64, maxCap));
  }

  String _mp(int w, int h) => ((w * h) / 1000000.0).toStringAsFixed(1);

  void _openZoomViewer(MediaAsset orig, ExportResult res) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => FullScreenZoomViewer(
          originalPath: orig.path,
          generatedPath: res.previewPath.isNotEmpty ? res.previewPath : orig.path,
          title: '${res.width}×${res.height} (${_mp(res.width, res.height)} MP)',
          subtitle: '${res.engineUsed.isNotEmpty ? res.engineUsed : "Enhanced"} • Pinch or tap 1×–8×',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final m = widget.media;
    final isVideo = m?.isVideo ?? false;
    final blur = widget.settings.glassBlur;
    final mode = widget.settings.aiMode;
    final accent = mode.primaryAccent;
    final engine = widget.settings.enhancerEngine;
    final hasGeminiKey = widget.settings.geminiApiKey.trim().isNotEmpty;
    final res = widget.lastExport;

    final presets = isVideo
        ? const [
            ResolutionPreset.x2,
            ResolutionPreset.r2k,
            ResolutionPreset.r4k,
            ResolutionPreset.r8k,
          ]
        : const [
            ResolutionPreset.x2,
            ResolutionPreset.x4,
            ResolutionPreset.r4k,
            ResolutionPreset.r8k,
            ResolutionPreset.r16k,
          ];

    final outDims = m != null ? _computeOutputDims(m, widget.params.resolution) : (w: 0, h: 0);
    final inMp = m != null && m.width > 0 ? (m.width * m.height) / 1000000.0 : 0.0;
    final outMp = outDims.w > 0 ? (outDims.w * outDims.h) / 1000000.0 : 0.0;
    final pxMult = (inMp > 0 && outMp > 0) ? (outMp / inMp) : 1.0;

    return ListView(
      controller: _scrollCtrl,
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 118),
      physics: const BouncingScrollPhysics(),
      children: [
        // Clean Hero Header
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
                    'AI Photo & Video Generator • 4K / 8K / 16K',
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.68),
                      fontSize: 11.4,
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
                color: const Color(0xFF34D399).withValues(alpha: 0.16),
                border: Border.all(color: const Color(0xFF34D399).withValues(alpha: 0.6), width: 0.8),
              ),
              child: const Text(
                'HD GENERATOR',
                style: TextStyle(
                  color: Color(0xFF34D399),
                  fontSize: 9.2,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.5,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),

        // Step 1: Upload Photo OR Video Card (Zero Wipe Slider!)
        LiquidGlassCard(
          blur: blur,
          radius: 26,
          rainbowRim: true,
          rimColors: mode.glowColors.map((c) => c.withValues(alpha: 0.7)).toList(),
          padding: const EdgeInsets.all(12),
          child: m != null
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(20),
                      child: Container(
                        height: isVideo ? 235 : 248,
                        width: double.infinity,
                        color: const Color(0xFF070910),
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            if (isVideo)
                              NativeVideoPreview(path: m.path, params: widget.params)
                            else
                              Image.file(
                                File(m.path),
                                fit: BoxFit.contain,
                                gaplessPlayback: true,
                                errorBuilder: (_, _, _) =>
                                    Image.asset('assets/sample_studio.jpg', fit: BoxFit.contain),
                              ),
                            Positioned(
                              left: 10,
                              top: 10,
                              child: _badge(
                                isVideo ? 'VIDEO INPUT' : 'PHOTO INPUT',
                                Colors.black.withValues(alpha: 0.72),
                                const Color(0xFF38BDF8),
                              ),
                            ),
                            if (m.width > 0)
                              Positioned(
                                right: 10,
                                top: 10,
                                child: _badge(
                                  '${m.width}×${m.height} • ${_mp(m.width, m.height)} MP',
                                  Colors.black.withValues(alpha: 0.72),
                                  Colors.white,
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          GlassChip(
                            label: 'Photo',
                            icon: Icons.add_photo_alternate_rounded,
                            onTap: widget.onPickPhoto,
                          ),
                          const SizedBox(width: 7),
                          GlassChip(
                            label: 'Video',
                            icon: Icons.videocam_rounded,
                            onTap: widget.onPickVideo,
                          ),
                          const SizedBox(width: 7),
                          GlassChip(
                            label: 'Batch',
                            icon: Icons.collections_rounded,
                            onTap: widget.onPickBatchPhotos,
                          ),
                          const SizedBox(width: 7),
                          GlassChip(
                            label: 'AI Studio',
                            icon: Icons.chat_bubble_outline_rounded,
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
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 24),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(20),
                    color: Colors.black.withValues(alpha: 0.28),
                  ),
                  child: Column(
                    children: [
                      Container(
                        width: 60,
                        height: 60,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          gradient: LinearGradient(
                            colors: mode.glowColors.map((c) => c.withValues(alpha: 0.34)).toList(),
                          ),
                          border: Border.all(color: Colors.white.withValues(alpha: 0.32)),
                        ),
                        child: const Icon(Icons.auto_awesome_rounded, color: Colors.white, size: 28),
                      ),
                      const SizedBox(height: 12),
                      const Text(
                        'Upload a Photo or Video',
                        style: TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w800),
                      ),
                      const SizedBox(height: 5),
                      Text(
                        'Generate crystal-sharp 4K / 8K / 16K output with huge real pixel boost — just like Gemini & ChatGPT.',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: Colors.white.withValues(alpha: 0.65), fontSize: 11.7, height: 1.35),
                      ),
                      const SizedBox(height: 16),
                      Row(
                        children: [
                          Expanded(
                            child: RainbowGlassButton(
                              label: 'Pick Photo',
                              icon: Icons.photo_rounded,
                              colors: mode.glowColors,
                              height: 46,
                              onPressed: widget.onPickPhoto,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: RainbowGlassButton(
                              label: 'Pick Video',
                              icon: Icons.videocam_rounded,
                              colors: const [Color(0xFF38BDF8), Color(0xFF818CF8)],
                              height: 46,
                              onPressed: widget.onPickVideo,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          GlassChip(
                            label: 'Batch Photos',
                            icon: Icons.collections_rounded,
                            onTap: widget.onPickBatchPhotos,
                          ),
                          const SizedBox(width: 8),
                          GlassChip(
                            label: 'Try Demo',
                            icon: Icons.auto_awesome_rounded,
                            accent: const Color(0xFFFBBF24),
                            selected: true,
                            onTap: widget.onTryDemo,
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
        ),
        const SizedBox(height: 12),

        // Step 2: Gemini/ChatGPT-style Prompt Box (Optional for Photos)
        if (!isVideo) ...[
          LiquidGlassCard(
            blur: blur,
            radius: 22,
            padding: const EdgeInsets.all(13),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Row(
                  children: [
                    Icon(Icons.auto_fix_high_rounded, color: Color(0xFF38BDF8), size: 16),
                    SizedBox(width: 6),
                    Text(
                      'AI Instruction (Optional)',
                      style: TextStyle(color: Colors.white, fontSize: 12.6, fontWeight: FontWeight.w700),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(14),
                    color: Colors.black.withValues(alpha: 0.34),
                    border: Border.all(color: Colors.white.withValues(alpha: 0.14)),
                  ),
                  child: TextField(
                    controller: _promptCtrl,
                    minLines: 1,
                    maxLines: 3,
                    style: const TextStyle(color: Colors.white, fontSize: 12.8),
                    decoration: InputDecoration(
                      border: InputBorder.none,
                      hintText: 'Leave blank for pure HD upscale, or type "Restore face, razor sharp eyes"...',
                      hintStyle: TextStyle(color: Colors.white.withValues(alpha: 0.42), fontSize: 12.0),
                      isDense: true,
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      'Ultra sharp HD, zero blur',
                      'Restore face & sharp eyes',
                      'Clean low-light noise',
                      'Crisp hair & cloth texture',
                    ].map((preset) {
                      return Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: GlassChip(
                          label: preset,
                          onTap: () => setState(() => _promptCtrl.text = preset),
                        ),
                      );
                    }).toList(),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
        ],

        // Step 3: Target Resolution & Megapixel Boost
        LiquidGlassCard(
          blur: blur,
          radius: 22,
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                isVideo ? 'Target Video Resolution' : 'Output Pixels & Resolution',
                style: const TextStyle(color: Colors.white, fontSize: 13.0, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 10),
              Row(
                children: presets.map((preset) {
                  final active = widget.params.resolution == preset;
                  return Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 2.5),
                      child: GestureDetector(
                        onTap: () => widget.onParamsChanged(
                          widget.params.copyWith(resolution: preset, colorLock: true),
                        ),
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 200),
                          padding: const EdgeInsets.symmetric(vertical: 10),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(14),
                            gradient: active
                                ? LinearGradient(
                                    colors: mode.glowColors.map((e) => e.withValues(alpha: 0.36)).toList(),
                                  )
                                : null,
                            color: active ? null : Colors.white.withValues(alpha: 0.06),
                            border: Border.all(
                              color: active ? accent.withValues(alpha: 0.92) : Colors.white.withValues(alpha: 0.12),
                              width: active ? 1.2 : 0.8,
                            ),
                          ),
                          child: Column(
                            children: [
                              Text(
                                preset.label,
                                style: TextStyle(
                                  color: active ? Colors.white : Colors.white70,
                                  fontSize: 14.2,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                preset.dimsHint,
                                style: TextStyle(
                                  color: active ? Colors.white.withValues(alpha: 0.86) : Colors.white38,
                                  fontSize: 8.8,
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
              if (m != null && m.width > 0 && outDims.w > 0) ...[
                const SizedBox(height: 10),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(12),
                    color: const Color(0xFF34D399).withValues(alpha: 0.11),
                    border: Border.all(color: const Color(0xFF34D399).withValues(alpha: 0.32)),
                  ),
                  child: Text(
                    isVideo
                        ? '${m.width}×${m.height}  →  ${outDims.w}×${outDims.h}  (2-Pass GPU BT.709 • Colors Locked)'
                        : '${m.width}×${m.height} (${_mp(m.width, m.height)} MP)  →  ${outDims.w}×${outDims.h} (${_mp(outDims.w, outDims.h)} MP • ${pxMult.toStringAsFixed(1)}× pixels)',
                    style: const TextStyle(
                      color: Color(0xFF6EE7B7),
                      fontSize: 11.0,
                      fontWeight: FontWeight.w700,
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 12),

        // Step 4: Engine & Quality Profile
        LiquidGlassCard(
          blur: blur,
          radius: 22,
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text(
                    'Generator Engine',
                    style: TextStyle(color: Colors.white, fontSize: 13.0, fontWeight: FontWeight.w700),
                  ),
                  Text(
                    widget.modelStatus.ready ? 'AI READY (${widget.modelStatus.sizeLabel})' : 'GPU READY',
                    style: TextStyle(
                      color: widget.modelStatus.ready ? const Color(0xFF34D399) : const Color(0xFFFBBF24),
                      fontSize: 9.6,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              if (!isVideo) ...[
                Wrap(
                  spacing: 7,
                  runSpacing: 7,
                  children: [
                    GlassChip(
                      label: 'Real-ESRGAN AI',
                      icon: Icons.memory_rounded,
                      accent: accent,
                      selected: engine == 'ai',
                      onTap: () => widget.onEngineChanged('ai'),
                    ),
                    GlassChip(
                      label: 'Fast 2-Pass GPU',
                      icon: Icons.bolt_rounded,
                      accent: const Color(0xFF00F5D4),
                      selected: engine == 'fast_gpu',
                      onTap: () => widget.onEngineChanged('fast_gpu'),
                    ),
                    GlassChip(
                      label: hasGeminiKey ? 'Gemini AI Gen' : 'Gemini Gen (Key)',
                      icon: Icons.auto_awesome_rounded,
                      accent: const Color(0xFFA78BFA),
                      selected: engine == 'gemini_gen',
                      onTap: () => widget.onEngineChanged('gemini_gen'),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  engine == 'gemini_gen'
                      ? (hasGeminiKey
                          ? 'Regenerates a crisp HD image via Gemini Image AI, then scales to your target ${widget.params.resolution.label} pixels.'
                          : 'Add your free Gemini API key in Hub & Dev to regenerate photos via Gemini Image AI, then upscale up to 16K.')
                      : (engine == 'ai'
                          ? 'Multi-scale Real-ESRGAN + original-detail fusion + BT.709 luma sharpening. Removes softness & boosts pixels with 0% color shift.'
                          : 'OpenGL 2-pass Catmull-Rom de-blocking + Anime4K edge reconstruction + multi-scale luma sharpening.'),
                  style: TextStyle(color: Colors.white.withValues(alpha: 0.62), fontSize: 10.9, height: 1.35),
                ),
                if (engine == 'ai' && !widget.modelStatus.ready && !widget.downloadingModel) ...[
                  const SizedBox(height: 10),
                  RainbowGlassButton(
                    label: 'Download Real-ESRGAN Model (~4.7 MB)',
                    icon: Icons.cloud_download_rounded,
                    colors: const [Color(0xFF34D399), Color(0xFF38BDF8)],
                    height: 42,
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
                      const SizedBox(width: 8),
                      GlassChip(label: 'Cancel', onTap: widget.onCancelModelDownload),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(widget.modelStatusText, style: const TextStyle(color: Colors.white70, fontSize: 10.8)),
                ],
                const SizedBox(height: 12),
              ] else ...[
                Text(
                  'Uses 2-Pass GPU super-resolution (Catmull-Rom + Anime4K Sobel + CAS) with HW/SW encoder fallback & upright portrait orientation fix.',
                  style: TextStyle(color: Colors.white.withValues(alpha: 0.64), fontSize: 11.0, height: 1.35),
                ),
                const SizedBox(height: 10),
              ],
              AiModePillSelector(
                current: mode,
                compact: true,
                onChanged: (next) {
                  widget.onModeChanged(next);
                  widget.onParamsChanged(
                    EditParams.autoEnhance(next, resolution: widget.params.resolution),
                  );
                },
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),

        // Primary Generate CTA (Gemini / ChatGPT style)
        RainbowGlassButton(
          label: widget.exporting
              ? '${(widget.exportProgress * 100).round()}%  Generating...'
              : m == null
                  ? 'Upload Photo or Video to Start'
                  : (isVideo
                      ? 'Generate ${widget.params.resolution.label} Enhanced Video'
                      : 'Generate ${widget.params.resolution.label} Enhanced Photo'),
          icon: Icons.auto_awesome_rounded,
          loading: widget.exporting,
          colors: mode.glowColors,
          height: 56,
          onPressed: m != null ? () => widget.onGenerate(_promptCtrl.text.trim()) : widget.onPickPhoto,
        ),

        if (widget.exporting) ...[
          const SizedBox(height: 10),
          LiquidGlassCard(
            blur: blur,
            radius: 18,
            padding: const EdgeInsets.all(13),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(99),
                        child: LinearProgressIndicator(
                          value: widget.exportProgress.clamp(0.03, 1.0),
                          minHeight: 7,
                          backgroundColor: Colors.white12,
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
                  style: TextStyle(color: Colors.white.withValues(alpha: 0.85), fontSize: 11.6, fontWeight: FontWeight.w600),
                ),
              ],
            ),
          ),
        ],

        // Step 5: Generated Result Card (Brand-new image/video card — NO wipe slider!)
        if (res != null && !widget.exporting) ...[
          const SizedBox(height: 16),
          LiquidGlassCard(
            blur: blur,
            radius: 26,
            rainbowRim: true,
            rimColors: const [Color(0xCC34D399), Color(0xCC38BDF8)],
            padding: const EdgeInsets.all(13),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    const Icon(Icons.check_circle_rounded, color: Color(0xFF34D399), size: 22),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        res.isVideo ? 'Generated Enhanced Video' : 'Generated HD Image',
                        style: const TextStyle(color: Colors.white, fontSize: 15.0, fontWeight: FontWeight.w800),
                      ),
                    ),
                    if (!res.isVideo && m != null)
                      Row(
                        children: [
                          _miniTab('Result', !_showOriginalInResult, () => setState(() => _showOriginalInResult = false)),
                          const SizedBox(width: 4),
                          _miniTab('Original', _showOriginalInResult, () => setState(() => _showOriginalInResult = true)),
                        ],
                      ),
                  ],
                ),
                const SizedBox(height: 10),
                GestureDetector(
                  onTap: (!res.isVideo && m != null)
                      ? () => _openZoomViewer(m, res)
                      : () => widget.onShareExport(res),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(18),
                    child: Container(
                      height: 290,
                      width: double.infinity,
                      color: const Color(0xFF070910),
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          if (res.previewPath.isNotEmpty && File(res.previewPath).existsSync() && !_showOriginalInResult)
                            Image.file(
                              File(res.previewPath),
                              key: ValueKey(res.previewPath),
                              fit: BoxFit.contain,
                              filterQuality: FilterQuality.high,
                              gaplessPlayback: true,
                            )
                          else if (m != null && !m.isVideo && File(m.path).existsSync())
                            Image.file(
                              File(m.path),
                              fit: BoxFit.contain,
                              gaplessPlayback: true,
                            )
                          else
                            const Center(
                              child: Icon(Icons.movie_filter_rounded, color: Color(0xFF38BDF8), size: 54),
                            ),
                          if (res.isVideo)
                            Center(
                              child: Container(
                                width: 58,
                                height: 58,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: Colors.black.withValues(alpha: 0.68),
                                  border: Border.all(color: Colors.white70, width: 1.4),
                                ),
                                child: const Icon(Icons.play_arrow_rounded, color: Colors.white, size: 34),
                              ),
                            ),
                          Positioned(
                            right: 10,
                            bottom: 10,
                            child: _badge(
                              res.isVideo ? 'TAP TO OPEN' : 'TAP TO ZOOM 10×',
                              Colors.black.withValues(alpha: 0.74),
                              const Color(0xFF00F5D4),
                            ),
                          ),
                          Positioned(
                            left: 10,
                            top: 10,
                            child: _badge(
                              _showOriginalInResult ? 'ORIGINAL' : '${res.width}×${res.height}',
                              _showOriginalInResult ? Colors.black54 : const Color(0xCC059669),
                              Colors.white,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(14),
                    color: Colors.white.withValues(alpha: 0.06),
                    border: Border.all(color: Colors.white.withValues(alpha: 0.12)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        res.inputWidth > 0
                            ? '${res.inputWidth}×${res.inputHeight} (${_mp(res.inputWidth, res.inputHeight)} MP)  →  ${res.width}×${res.height} (${_mp(res.width, res.height)} MP)'
                            : '${res.width}×${res.height} (${_mp(res.width, res.height)} MP)',
                        style: const TextStyle(color: Color(0xFF6EE7B7), fontSize: 12.0, fontWeight: FontWeight.w800),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${res.engineUsed.isNotEmpty ? res.engineUsed : "Enhanced"} • ${res.sizeLabel} • ${(res.elapsedMs / 1000).toStringAsFixed(1)}s • Saved to ${res.isVideo ? "Movies" : "Pictures"}/AiEnhancer',
                        style: TextStyle(color: Colors.white.withValues(alpha: 0.68), fontSize: 10.6),
                      ),
                      if (res.presetOrNote.isNotEmpty && res.isVideo) ...[
                        const SizedBox(height: 3),
                        Text(
                          res.presetOrNote,
                          style: const TextStyle(color: Color(0xFFFBBF24), fontSize: 10.5),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: RainbowGlassButton(
                        label: res.isVideo ? 'Play / Share Video' : 'Open / Share HD',
                        icon: Icons.share_rounded,
                        colors: const [Color(0xFF34D399), Color(0xFF38BDF8)],
                        height: 44,
                        onPressed: () => widget.onShareExport(res),
                      ),
                    ),
                    const SizedBox(width: 8),
                    if (!res.isVideo && m != null)
                      GlassChip(
                        label: 'Zoom',
                        icon: Icons.zoom_in_rounded,
                        selected: true,
                        accent: const Color(0xFF00F5D4),
                        onTap: () => _openZoomViewer(m, res),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  Widget _badge(String text, Color bg, Color fg) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(99),
          color: bg,
          border: Border.all(color: Colors.white.withValues(alpha: 0.24), width: 0.7),
        ),
        child: Text(
          text,
          style: TextStyle(color: fg, fontSize: 9.8, fontWeight: FontWeight.w800, letterSpacing: 0.4),
        ),
      );

  Widget _miniTab(String label, bool active, VoidCallback onTap) => GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(99),
            color: active ? const Color(0xFF34D399).withValues(alpha: 0.24) : Colors.white10,
            border: Border.all(color: active ? const Color(0xFF34D399) : Colors.white24),
          ),
          child: Text(
            label,
            style: TextStyle(
              color: active ? Colors.white : Colors.white60,
              fontSize: 10.2,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
      );
}
