import 'package:material_ui/material_ui.dart';
import '../models/edit_models.dart';
import '../widgets/liquid_glass.dart';
import '../widgets/media_views.dart';

class StudioChatScreen extends StatefulWidget {
  final MediaAsset? media;
  final EditParams params;
  final AppSettings settings;
  final List<ChatMessage> messages;
  final bool thinking;
  final bool exporting;
  final double exportProgress;
  final String exportStatus;
  final bool canUndo;
  final ValueChanged<String> onSendPrompt;
  final ValueChanged<EditParams> onParamsChanged;
  final ValueChanged<EditParams> onRestoreSnapshot;
  final ValueChanged<AiMode> onModeChanged;
  final VoidCallback onUndo;
  final VoidCallback onReset;
  final VoidCallback onPickPhoto;
  final VoidCallback onPickVideo;
  final VoidCallback onTryDemo;
  final VoidCallback onExport;
  final ValueChanged<String> onAskGeminiFree;
  final ValueChanged<String> onAskChatGptFree;

  const StudioChatScreen({
    super.key,
    required this.media,
    required this.params,
    required this.settings,
    required this.messages,
    required this.thinking,
    required this.exporting,
    required this.exportProgress,
    required this.exportStatus,
    required this.canUndo,
    required this.onSendPrompt,
    required this.onParamsChanged,
    required this.onRestoreSnapshot,
    required this.onModeChanged,
    required this.onUndo,
    required this.onReset,
    required this.onPickPhoto,
    required this.onPickVideo,
    required this.onTryDemo,
    required this.onExport,
    required this.onAskGeminiFree,
    required this.onAskChatGptFree,
  });

  @override
  State<StudioChatScreen> createState() => _StudioChatScreenState();
}

class _StudioChatScreenState extends State<StudioChatScreen> {
  final TextEditingController _input = TextEditingController();
  final ScrollController _scroll = ScrollController();
  bool _previewCollapsed = false;

  @override
  void didUpdateWidget(covariant StudioChatScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.messages.length != widget.messages.length || widget.thinking != oldWidget.thinking) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_scroll.hasClients) {
          _scroll.animateTo(
            _scroll.position.maxScrollExtent,
            duration: const Duration(milliseconds: 280),
            curve: Curves.easeOutCubic,
          );
        }
      });
    }
  }

  @override
  void dispose() {
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _submit([String? override]) {
    final text = (override ?? _input.text).trim();
    if (text.isEmpty || widget.thinking) return;
    if (override == null) _input.clear();
    widget.onSendPrompt(text);
  }

  void _openManualToolsSheet() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          final p = widget.params;
          final accent = widget.settings.aiMode.primaryAccent;
          void update(EditParams next) {
            widget.onParamsChanged(next);
            setSheetState(() {});
          }

          return DraggableScrollableSheet(
            initialChildSize: 0.68,
            maxChildSize: 0.9,
            minChildSize: 0.42,
            builder: (_, ctrl) => LiquidGlassCard(
              blur: widget.settings.glassBlur + 6,
              radius: 28,
              rainbowRim: true,
              padding: const EdgeInsets.fromLTRB(18, 12, 18, 22),
              child: ListView(
                controller: ctrl,
                children: [
                  Center(
                    child: Container(
                      width: 38,
                      height: 4,
                      decoration: BoxDecoration(
                        color: Colors.white30,
                        borderRadius: BorderRadius.circular(99),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        'Pro Manual Controls',
                        style: TextStyle(color: Colors.white, fontSize: 16.5, fontWeight: FontWeight.w800),
                      ),
                      GlassChip(label: 'Reset', icon: Icons.restart_alt_rounded, onTap: () {
                        widget.onReset();
                        setSheetState(() {});
                      }),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: ['original', '1:1', '4:5', '9:16', '16:9', '21:9'].map((ar) {
                      return GlassChip(
                        label: ar == 'original' ? 'Orig Crop' : ar,
                        selected: p.aspectRatio == ar,
                        accent: accent,
                        onTap: () => update(p.copyWith(aspectRatio: ar)),
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      GlassChip(
                        label: 'Rotate 90°',
                        icon: Icons.rotate_right_rounded,
                        onTap: () => update(p.copyWith(rotation: (p.rotation + 90) % 360)),
                      ),
                      GlassChip(
                        label: 'Mirror',
                        icon: Icons.flip_rounded,
                        selected: p.flipH,
                        accent: accent,
                        onTap: () => update(p.copyWith(flipH: !p.flipH)),
                      ),
                      GlassChip(
                        label: 'B&W',
                        selected: p.grayscale,
                        accent: accent,
                        onTap: () => update(p.copyWith(grayscale: !p.grayscale)),
                      ),
                      if (widget.media?.isVideo == true)
                        GlassChip(
                          label: p.mute ? 'Muted' : 'Mute',
                          icon: p.mute ? Icons.volume_off_rounded : Icons.volume_up_rounded,
                          selected: p.mute,
                          accent: const Color(0xFFFB7185),
                          onTap: () => update(p.copyWith(mute: !p.mute)),
                        ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  GlassSliderRow(
                    label: 'Exposure',
                    value: p.exposure,
                    min: -100,
                    max: 100,
                    accent: accent,
                    onChanged: (v) => update(p.copyWith(exposure: v)),
                  ),
                  GlassSliderRow(
                    label: 'Brightness',
                    value: p.brightness,
                    min: -100,
                    max: 100,
                    accent: accent,
                    onChanged: (v) => update(p.copyWith(brightness: v)),
                  ),
                  GlassSliderRow(
                    label: 'Contrast',
                    value: p.contrast,
                    min: -100,
                    max: 100,
                    accent: accent,
                    onChanged: (v) => update(p.copyWith(contrast: v)),
                  ),
                  GlassSliderRow(
                    label: 'Saturation',
                    value: p.saturation,
                    min: -100,
                    max: 100,
                    accent: accent,
                    onChanged: (v) => update(p.copyWith(saturation: v)),
                  ),
                  GlassSliderRow(
                    label: 'Warmth (Temp)',
                    value: p.warmth,
                    min: -100,
                    max: 100,
                    accent: const Color(0xFFFBBF24),
                    onChanged: (v) => update(p.copyWith(warmth: v)),
                  ),
                  GlassSliderRow(
                    label: 'Tint (Green/Magenta)',
                    value: p.tint,
                    min: -100,
                    max: 100,
                    accent: const Color(0xFFFB7185),
                    onChanged: (v) => update(p.copyWith(tint: v)),
                  ),
                  GlassSliderRow(
                    label: 'Sharpness',
                    value: p.sharpness,
                    min: 0,
                    max: 100,
                    accent: accent,
                    onChanged: (v) => update(p.copyWith(sharpness: v)),
                  ),
                  GlassSliderRow(
                    label: 'Vignette',
                    value: p.vignette,
                    min: 0,
                    max: 100,
                    accent: accent,
                    onChanged: (v) => update(p.copyWith(vignette: v)),
                  ),
                  GlassSliderRow(
                    label: 'Matte Fade',
                    value: p.fade,
                    min: 0,
                    max: 100,
                    accent: accent,
                    onChanged: (v) => update(p.copyWith(fade: v)),
                  ),
                  GlassSliderRow(
                    label: 'Sepia Vintage',
                    value: p.sepia,
                    min: 0,
                    max: 100,
                    accent: const Color(0xFFF59E0B),
                    onChanged: (v) => update(p.copyWith(sepia: v)),
                  ),
                  GlassSliderRow(
                    label: 'Film Grain',
                    value: p.grain,
                    min: 0,
                    max: 100,
                    accent: accent,
                    onChanged: (v) => update(p.copyWith(grain: v)),
                  ),
                  if (widget.media?.isVideo == true)
                    GlassSliderRow(
                      label: 'Video Speed',
                      value: p.speed,
                      min: 0.25,
                      max: 3.0,
                      accent: const Color(0xFF00F5D4),
                      valueText: '${p.speed.toStringAsFixed(2)}×',
                      onChanged: (v) => update(p.copyWith(speed: v)),
                    ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  void _showMediaPickerSheet() {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Padding(
        padding: const EdgeInsets.all(16),
        child: LiquidGlassCard(
          blur: widget.settings.glassBlur + 6,
          radius: 26,
          rainbowRim: true,
          padding: const EdgeInsets.all(18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'Import Media to AI Studio',
                style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 14),
              RainbowGlassButton(
                label: 'Pick Photo (up to 16K Export)',
                icon: Icons.photo_rounded,
                height: 48,
                colors: widget.settings.aiMode.glowColors,
                onPressed: () {
                  Navigator.pop(ctx);
                  widget.onPickPhoto();
                },
              ),
              const SizedBox(height: 10),
              RainbowGlassButton(
                label: 'Pick Video (GLES Color Grade / Speed / Trim)',
                icon: Icons.videocam_rounded,
                height: 48,
                colors: const [Color(0xFF38BDF8), Color(0xFF818CF8), Color(0xFFEC4899)],
                onPressed: () {
                  Navigator.pop(ctx);
                  widget.onPickVideo();
                },
              ),
              const SizedBox(height: 10),
              GlassChip(
                label: 'Load Kolkata Neon Demo Photo',
                icon: Icons.auto_awesome_rounded,
                accent: const Color(0xFFFBBF24),
                selected: true,
                onTap: () {
                  Navigator.pop(ctx);
                  widget.onTryDemo();
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final mode = widget.settings.aiMode;
    final accent = mode.primaryAccent;
    final isVideo = widget.media?.isVideo ?? false;

    final quickChips = isVideo
        ? const [
            '4K cinematic film look',
            'Slow mo 0.5x moody dark',
            'Speed 2x vibrant pop',
            'Crop 9:16 reel',
            'Mute audio + golden hour',
            'B&W noir contrast',
            'Rotate 90°',
            'Watermark Deep',
          ]
        : const [
            '8K ultra enhance',
            '16K master sharp',
            'Cinematic teal amber',
            'Golden hour sunset glow',
            'Cyberpunk neon look',
            'HDR pop vibrant',
            'Moody dark aesthetic',
            'Portrait soft glow',
            'Vintage Kodak film',
            'B&W noir contrast',
            'Crop 9:16 reel',
            'Watermark Deep',
          ];

    return Column(
      children: [
        // Top header strip
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
          child: Row(
            children: [
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'AI Studio Chat',
                      style: TextStyle(color: Colors.white, fontSize: 19, fontWeight: FontWeight.w800, letterSpacing: -0.3),
                    ),
                    Text(
                      'Photo & Video Editor • ChatGPT + Gemini Free',
                      style: TextStyle(color: Colors.white60, fontSize: 11),
                    ),
                  ],
                ),
              ),
              AiModePillSelector(
                current: mode,
                compact: true,
                onChanged: widget.onModeChanged,
              ),
            ],
          ),
        ),

        // Pinned collapsible live media preview
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14),
          child: LiquidGlassCard(
            blur: widget.settings.glassBlur,
            radius: 24,
            rainbowRim: widget.media != null,
            rimColors: mode.glowColors.map((e) => e.withValues(alpha: 0.6)).toList(),
            padding: const EdgeInsets.all(8),
            child: Column(
              children: [
                if (!_previewCollapsed)
                  LiveMediaPreview(
                    media: widget.media,
                    params: widget.params,
                    height: isVideo ? 205 : 190,
                    onPickPhoto: widget.onPickPhoto,
                    onPickVideo: widget.onPickVideo,
                    onTryDemo: widget.onTryDemo,
                  ),
                const SizedBox(height: 6),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      GlassChip(
                        label: _previewCollapsed ? 'Show Preview' : 'Hide',
                        icon: _previewCollapsed ? Icons.expand_more_rounded : Icons.expand_less_rounded,
                        onTap: () => setState(() => _previewCollapsed = !_previewCollapsed),
                      ),
                      const SizedBox(width: 6),
                      GlassChip(
                        label: 'Media',
                        icon: Icons.perm_media_rounded,
                        onTap: _showMediaPickerSheet,
                      ),
                      const SizedBox(width: 6),
                      GlassChip(
                        label: 'Tools',
                        icon: Icons.tune_rounded,
                        onTap: _openManualToolsSheet,
                      ),
                      const SizedBox(width: 6),
                      GlassChip(
                        label: 'Undo',
                        icon: Icons.undo_rounded,
                        onTap: widget.canUndo ? widget.onUndo : null,
                      ),
                      const SizedBox(width: 6),
                      GlassChip(
                        label: widget.exporting
                            ? '${(widget.exportProgress * 100).round()}%'
                            : (isVideo ? 'Export MP4' : 'Export ${widget.params.resolution.label}'),
                        icon: Icons.download_rounded,
                        selected: true,
                        accent: const Color(0xFF34D399),
                        onTap: widget.media != null && !widget.exporting ? widget.onExport : _showMediaPickerSheet,
                      ),
                    ],
                  ),
                ),
                if (widget.exporting) ...[
                  const SizedBox(height: 6),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(99),
                    child: LinearProgressIndicator(
                      value: widget.exportProgress.clamp(0.02, 1.0),
                      minHeight: 4,
                      backgroundColor: Colors.white12,
                      valueColor: AlwaysStoppedAnimation(accent),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(height: 8),

        // ChatGPT-style conversation stream
        Expanded(
          child: ListView.builder(
            controller: _scroll,
            physics: const BouncingScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(14, 4, 14, 10),
            itemCount: widget.messages.length + (widget.thinking ? 1 : 0),
            itemBuilder: (context, idx) {
              if (idx >= widget.messages.length) {
                return Align(
                  alignment: Alignment.centerLeft,
                  child: LiquidGlassCard(
                    blur: widget.settings.glassBlur,
                    radius: 18,
                    margin: const EdgeInsets.only(bottom: 10),
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(strokeWidth: 2, valueColor: AlwaysStoppedAnimation(accent)),
                        ),
                        const SizedBox(width: 10),
                        Text(
                          '${mode.label} AI crafting edit...',
                          style: const TextStyle(color: Colors.white70, fontSize: 12.2),
                        ),
                      ],
                    ),
                  ),
                );
              }
              final msg = widget.messages[idx];
              return _ChatBubble(
                msg: msg,
                blur: widget.settings.glassBlur,
                onRestore: msg.snapshotParams != null ? () => widget.onRestoreSnapshot(msg.snapshotParams!) : null,
                onAskGemini: msg.rawPromptForBridge != null ? () => widget.onAskGeminiFree(msg.rawPromptForBridge!) : null,
                onAskChatGpt: msg.rawPromptForBridge != null ? () => widget.onAskChatGptFree(msg.rawPromptForBridge!) : null,
              );
            },
          ),
        ),

        // Quick-edit suggestion chips
        SizedBox(
          height: 36,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            itemCount: quickChips.length,
            separatorBuilder: (_, _) => const SizedBox(width: 6),
            itemBuilder: (_, i) => GlassChip(
              label: quickChips[i],
              onTap: () => _submit(quickChips[i]),
            ),
          ),
        ),
        const SizedBox(height: 8),

        // Floating glass composer positioned above the bottom dock
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 0, 14, 92),
          child: LiquidGlassCard(
            blur: widget.settings.glassBlur + 4,
            radius: 28,
            rainbowRim: true,
            rimColors: mode.glowColors.map((e) => e.withValues(alpha: 0.65)).toList(),
            padding: const EdgeInsets.fromLTRB(6, 5, 6, 5),
            child: Row(
              children: [
                IconButton(
                  onPressed: _showMediaPickerSheet,
                  icon: const Icon(Icons.add_circle_outline_rounded, color: Colors.white, size: 22),
                  tooltip: 'Add photo or video',
                ),
                Expanded(
                  child: TextField(
                    controller: _input,
                    style: const TextStyle(color: Colors.white, fontSize: 13.5),
                    textInputAction: TextInputAction.send,
                    onSubmitted: (_) => _submit(),
                    maxLines: 2,
                    minLines: 1,
                    decoration: InputDecoration(
                      border: InputBorder.none,
                      hintText: 'Ask ${mode.label} AI: "8K cinematic warm glow..."',
                      hintStyle: TextStyle(color: Colors.white.withValues(alpha: 0.45), fontSize: 12.6),
                      isDense: true,
                    ),
                  ),
                ),
                const SizedBox(width: 4),
                GestureDetector(
                  onTap: () => _submit(),
                  child: Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: LinearGradient(colors: mode.glowColors),
                    ),
                    child: const Icon(Icons.arrow_upward_rounded, color: Color(0xFF05050B), size: 21),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _ChatBubble extends StatelessWidget {
  final ChatMessage msg;
  final double blur;
  final VoidCallback? onRestore;
  final VoidCallback? onAskGemini;
  final VoidCallback? onAskChatGpt;

  const _ChatBubble({
    required this.msg,
    required this.blur,
    this.onRestore,
    this.onAskGemini,
    this.onAskChatGpt,
  });

  @override
  Widget build(BuildContext context) {
    final accent = msg.aiMode.primaryAccent;
    if (msg.isUser) {
      return Align(
        alignment: Alignment.centerRight,
        child: Container(
          constraints: BoxConstraints(maxWidth: MediaQuery.of(context).size.width * 0.78),
          margin: const EdgeInsets.only(bottom: 10),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            borderRadius: const BorderRadius.only(
              topLeft: Radius.circular(20),
              topRight: Radius.circular(20),
              bottomLeft: Radius.circular(20),
              bottomRight: Radius.circular(6),
            ),
            gradient: LinearGradient(
              colors: msg.aiMode.glowColors.map((e) => e.withValues(alpha: 0.32)).toList(),
            ),
            border: Border.all(color: Colors.white.withValues(alpha: 0.25), width: 0.9),
          ),
          child: Text(
            msg.text,
            style: const TextStyle(color: Colors.white, fontSize: 13.2, height: 1.35),
          ),
        ),
      );
    }

    return Align(
      alignment: Alignment.centerLeft,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: MediaQuery.of(context).size.width * 0.88),
        child: LiquidGlassCard(
          blur: blur,
          radius: 20,
          margin: const EdgeInsets.only(bottom: 10),
          padding: const EdgeInsets.all(13),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.auto_awesome_rounded, size: 13, color: accent),
                  const SizedBox(width: 5),
                  Text(
                    msg.providerBadge ?? 'Ai Enhancer ${msg.aiMode.label}',
                    style: TextStyle(color: accent, fontSize: 10.5, fontWeight: FontWeight.w800, letterSpacing: 0.3),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                msg.text,
                style: TextStyle(color: Colors.white.withValues(alpha: 0.92), fontSize: 12.9, height: 1.4),
              ),
              if (msg.appliedChips.isNotEmpty) ...[
                const SizedBox(height: 8),
                Wrap(
                  spacing: 5,
                  runSpacing: 5,
                  children: msg.appliedChips
                      .map(
                        (c) => Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(99),
                            color: accent.withValues(alpha: 0.16),
                            border: Border.all(color: accent.withValues(alpha: 0.45), width: 0.7),
                          ),
                          child: Text(c, style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w600)),
                        ),
                      )
                      .toList(),
                ),
              ],
              if (onRestore != null || onAskGemini != null || onAskChatGpt != null) ...[
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    if (onRestore != null)
                      _tinyLink('Apply', Icons.replay_rounded, onRestore!),
                    if (onAskGemini != null)
                      _tinyLink('Gemini Free ↗', Icons.open_in_new_rounded, onAskGemini!),
                    if (onAskChatGpt != null)
                      _tinyLink('ChatGPT Free ↗', Icons.open_in_new_rounded, onAskChatGpt!),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _tinyLink(String label, IconData icon, VoidCallback onTap) => GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(99),
            color: Colors.white.withValues(alpha: 0.08),
            border: Border.all(color: Colors.white.withValues(alpha: 0.14), width: 0.7),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 11, color: Colors.white70),
              const SizedBox(width: 4),
              Text(label, style: const TextStyle(color: Colors.white70, fontSize: 10.2, fontWeight: FontWeight.w600)),
            ],
          ),
        ),
      );
}
