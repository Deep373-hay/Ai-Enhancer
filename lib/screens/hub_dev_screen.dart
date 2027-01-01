import 'dart:convert';
import 'package:material_ui/material_ui.dart';
import '../models/edit_models.dart';
import '../services/ai_engine.dart';
import '../services/native_bridge.dart';
import '../widgets/liquid_glass.dart';

class HubDevScreen extends StatefulWidget {
  final AppSettings settings;
  final EditParams currentParams;
  final MediaAsset? activeMedia;
  final ExportResult? lastExport;
  final Map<String, dynamic> diagnostics;
  final Set<String> installedPackages;
  final AiModelStatus modelStatus;
  final bool checkingUpdate;
  final VoidCallback onCheckForUpdate;
  final VoidCallback onDeleteModel;
  final ValueChanged<AppSettings> onSettingsChanged;
  final ValueChanged<String> onNotify;

  const HubDevScreen({
    super.key,
    required this.settings,
    required this.currentParams,
    required this.activeMedia,
    required this.lastExport,
    required this.diagnostics,
    required this.installedPackages,
    required this.modelStatus,
    required this.checkingUpdate,
    required this.onCheckForUpdate,
    required this.onDeleteModel,
    required this.onSettingsChanged,
    required this.onNotify,
  });

  @override
  State<HubDevScreen> createState() => _HubDevScreenState();
}

class _HubDevScreenState extends State<HubDevScreen> {
  late final TextEditingController _geminiKey;
  late final TextEditingController _openAiKey;
  late final TextEditingController _openRouterKey;
  late final TextEditingController _groqKey;
  String _appFilter = 'All';
  bool _showRawJson = false;

  @override
  void initState() {
    super.initState();
    _geminiKey = TextEditingController(text: widget.settings.geminiApiKey);
    _openAiKey = TextEditingController(text: widget.settings.openAiApiKey);
    _openRouterKey = TextEditingController(text: widget.settings.openRouterApiKey);
    _groqKey = TextEditingController(text: widget.settings.groqApiKey);
  }

  @override
  void dispose() {
    _geminiKey.dispose();
    _openAiKey.dispose();
    _openRouterKey.dispose();
    _groqKey.dispose();
    super.dispose();
  }

  void _saveKeys() {
    widget.onSettingsChanged(
      widget.settings.copyWith(
        geminiApiKey: _geminiKey.text.trim(),
        openAiApiKey: _openAiKey.text.trim(),
        openRouterApiKey: _openRouterKey.text.trim(),
        groqApiKey: _groqKey.text.trim(),
      ),
    );
    widget.onNotify('AI API keys saved locally on your device!');
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.settings;
    final mode = s.aiMode;
    final accent = mode.primaryAccent;
    final blur = s.glassBlur;

    final filteredApps = _appFilter == 'All'
        ? kConnectedApps
        : kConnectedApps.where((a) => a.category == _appFilter).toList();

    final rawJson = const JsonEncoder.withIndent('  ').convert(widget.currentParams.toMap(aiMode: mode));

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 110),
      physics: const BouncingScrollPhysics(),
      children: [
        const Text(
          'Free AI Hub & Developer',
          style: TextStyle(color: Colors.white, fontSize: 21, fontWeight: FontWeight.w800, letterSpacing: -0.4),
        ),
        const SizedBox(height: 3),
        Text(
          'Connect free AI models, editing apps & Deep\'s engine tuning',
          style: TextStyle(color: Colors.white.withValues(alpha: 0.65), fontSize: 11.8),
        ),
        const SizedBox(height: 16),

        // Hero Developer Attribution Plaque + Gemini-style AI Mode Selector
        LiquidGlassCard(
          blur: blur,
          radius: 26,
          rainbowRim: true,
          rimColors: const [
            Color(0xCC00F5D4),
            Color(0xCC38BDF8),
            Color(0xCCA78BFA),
            Color(0xCCFB7185),
            Color(0xCCFBBF24),
          ],
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(14),
                    child: Image.asset('assets/app_logo.png', width: 46, height: 46),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'DEVELOPER OPTIONS',
                          style: TextStyle(
                            color: Color(0xFF00F5D4),
                            fontSize: 10,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 1.1,
                          ),
                        ),
                        const SizedBox(height: 2),
                        const Text(
                          'Developed by Deep',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 18.5,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -0.3,
                          ),
                        ),
                        Text(
                          'Ai Enhancer v1.3.0 • AI Photo & Video Generator',
                          style: TextStyle(color: Colors.white.withValues(alpha: 0.62), fontSize: 11),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: GlassChip(
                      label: widget.checkingUpdate ? 'Checking...' : 'Check for Updates',
                      icon: Icons.system_update_rounded,
                      selected: true,
                      accent: const Color(0xFF34D399),
                      onTap: widget.checkingUpdate ? null : widget.onCheckForUpdate,
                    ),
                  ),
                  const SizedBox(width: 8),
                  GlassChip(
                    label: 'Tile ${s.aiTileSize}px',
                    icon: Icons.grid_view_rounded,
                    onTap: () {
                      final next = s.aiTileSize == 128 ? 160 : (s.aiTileSize == 160 ? 192 : 128);
                      widget.onSettingsChanged(s.copyWith(aiTileSize: next));
                      widget.onNotify('Real-ESRGAN tile size set to ${next}px.');
                    },
                  ),
                ],
              ),
              if (widget.modelStatus.ready) ...[
                const SizedBox(height: 8),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Flexible(
                      child: Text(
                        'Model stored permanently (${widget.modelStatus.sizeLabel})',
                        style: const TextStyle(color: Color(0xFF34D399), fontSize: 10.8, fontWeight: FontWeight.w600),
                      ),
                    ),
                    GestureDetector(
                      onTap: widget.onDeleteModel,
                      child: const Text(
                        'Remove Model',
                        style: TextStyle(color: Color(0xFFFB7185), fontSize: 10.8, fontWeight: FontWeight.w700),
                      ),
                    ),
                  ],
                ),
              ],
              const SizedBox(height: 14),
              const Text(
                'AI Mode (Gemini-Style Editing Core)',
                style: TextStyle(color: Colors.white, fontSize: 12.6, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 8),
              AiModePillSelector(
                current: mode,
                onChanged: (next) => widget.onSettingsChanged(s.copyWith(aiMode: next)),
              ),
              const SizedBox(height: 10),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(11),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(16),
                  color: Colors.black.withValues(alpha: 0.32),
                  border: Border.all(color: Colors.white.withValues(alpha: 0.1), width: 0.8),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _kv('Active Kernel', mode.kernelName, accent),
                    _kv('Gemini Model', mode.geminiModel, Colors.white),
                    _kv('ChatGPT Model', mode.openaiModel, Colors.white),
                    _kv('OpenRouter Free', mode.openRouterModel, const Color(0xFF34D399)),
                    _kv('Groq Free Fast', mode.groqModel, const Color(0xFFFBBF24)),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),

        // Free AI Models & API Linking
        LiquidGlassCard(
          blur: blur,
          radius: 24,
          padding: const EdgeInsets.all(15),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text(
                    'Connected AI Brain',
                    style: TextStyle(color: Colors.white, fontSize: 14.5, fontWeight: FontWeight.w800),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(99),
                      color: const Color(0xFF34D399).withValues(alpha: 0.18),
                    ),
                    child: const Text(
                      'FREE FIRST',
                      style: TextStyle(color: Color(0xFF34D399), fontSize: 9.5, fontWeight: FontWeight.w800),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                'Zero keys needed for Local Free AI. Optionally add free Gemini, OpenRouter, or Groq keys — or your ChatGPT key — for cloud vision editing.',
                style: TextStyle(color: Colors.white.withValues(alpha: 0.65), fontSize: 11.4, height: 1.35),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: AiProvider.values.map((prov) {
                  return GlassChip(
                    label: prov.shortLabel,
                    selected: s.aiProvider == prov,
                    accent: accent,
                    onTap: () => widget.onSettingsChanged(s.copyWith(aiProvider: prov)),
                  );
                }).toList(),
              ),
              const SizedBox(height: 14),
              _keyField(
                label: 'Google Gemini API Key (FREE Tier)',
                hint: 'AIza...  (get free at aistudio.google.com)',
                ctrl: _geminiKey,
                url: 'https://aistudio.google.com/apikey',
              ),
              const SizedBox(height: 10),
              _keyField(
                label: 'OpenAI ChatGPT API Key',
                hint: 'sk-...  (optional — Free Web Bridge also built in)',
                ctrl: _openAiKey,
                url: 'https://platform.openai.com/api-keys',
              ),
              const SizedBox(height: 10),
              _keyField(
                label: 'OpenRouter Key (FREE Vision & Edit Models)',
                hint: 'sk-or-...  (Gemma 3, Llama Vision, DeepSeek Free)',
                ctrl: _openRouterKey,
                url: 'https://openrouter.ai/keys',
              ),
              const SizedBox(height: 10),
              _keyField(
                label: 'Groq API Key (FREE Ultra-Fast)',
                hint: 'gsk_...  (Llama 3.3 instant editing)',
                ctrl: _groqKey,
                url: 'https://console.groq.com/keys',
              ),
              const SizedBox(height: 14),
              RainbowGlassButton(
                label: 'Save Keys Locally on Device',
                icon: Icons.verified_user_rounded,
                colors: mode.glowColors,
                height: 46,
                onPressed: _saveKeys,
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),

        // All Free Editing Apps & AI Tools Bridge Hub
        LiquidGlassCard(
          blur: blur,
          radius: 24,
          padding: const EdgeInsets.all(15),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Connected Free Editing Apps',
                style: TextStyle(color: Colors.white, fontSize: 14.5, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 4),
              Text(
                'Tap to open free — or send your exported 8K/16K photo/video straight into Snapseed, CapCut, VN, Lightroom, Photopea & more!',
                style: TextStyle(color: Colors.white.withValues(alpha: 0.65), fontSize: 11.4, height: 1.35),
              ),
              const SizedBox(height: 10),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: ['All', 'AI', 'Photo', 'Video', 'Upscale', 'Web'].map((cat) {
                    return Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: GlassChip(
                        label: cat,
                        selected: _appFilter == cat,
                        accent: accent,
                        onTap: () => setState(() => _appFilter = cat),
                      ),
                    );
                  }).toList(),
                ),
              ),
              const SizedBox(height: 12),
              ...filteredApps.map((app) {
                final installed = app.packageName != null && widget.installedPackages.contains(app.packageName);
                return Container(
                  margin: const EdgeInsets.only(bottom: 8),
                  padding: const EdgeInsets.all(11),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(18),
                    color: Colors.white.withValues(alpha: 0.055),
                    border: Border.all(
                      color: installed ? const Color(0x6634D399) : Colors.white.withValues(alpha: 0.11),
                      width: 0.8,
                    ),
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 38,
                        height: 38,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(12),
                          gradient: LinearGradient(
                            colors: [
                              accent.withValues(alpha: 0.30),
                              const Color(0xFFA78BFA).withValues(alpha: 0.18),
                            ],
                          ),
                        ),
                        child: Icon(
                          switch (app.category) {
                            'AI' => Icons.auto_awesome_rounded,
                            'Video' => Icons.movie_edit,
                            'Upscale' => Icons.high_quality_rounded,
                            'Web' => Icons.public_rounded,
                            _ => Icons.photo_filter_rounded,
                          },
                          color: Colors.white,
                          size: 19,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Flexible(
                                  child: Text(
                                    app.name,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w700),
                                  ),
                                ),
                                const SizedBox(width: 6),
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                  decoration: BoxDecoration(
                                    borderRadius: BorderRadius.circular(99),
                                    color: installed
                                        ? const Color(0x3334D399)
                                        : Colors.white.withValues(alpha: 0.10),
                                  ),
                                  child: Text(
                                    installed ? 'LINKED' : app.priceBadge,
                                    style: TextStyle(
                                      color: installed ? const Color(0xFF34D399) : Colors.white70,
                                      fontSize: 8.5,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 2),
                            Text(
                              app.tagline,
                              style: TextStyle(color: Colors.white.withValues(alpha: 0.6), fontSize: 10.8),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 6),
                      GlassChip(
                        label: widget.lastExport != null && installed ? 'Send' : 'Open',
                        accent: accent,
                        selected: installed,
                        onTap: () async {
                          if (widget.lastExport != null && app.packageName != null && installed) {
                            await NativeBridge.shareUri(
                              uri: widget.lastExport!.savedUri,
                              mimeType: widget.lastExport!.isVideo ? 'video/mp4' : 'image/jpeg',
                              packageName: app.packageName,
                            );
                          } else if (app.packageName != null) {
                            await NativeBridge.openAppOrStore(
                              packageName: app.packageName!,
                              fallbackUrl: app.webUrl,
                            );
                          } else {
                            await NativeBridge.copyAndOpenUrl(url: app.webUrl);
                          }
                        },
                      ),
                    ],
                  ),
                );
              }),
            ],
          ),
        ),
        const SizedBox(height: 14),

        // Glass Performance, FPS & Diagnostics (Developer Options)
        LiquidGlassCard(
          blur: blur,
          radius: 24,
          padding: const EdgeInsets.all(15),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Display, Glass & Diagnostics',
                style: TextStyle(color: Colors.white, fontSize: 14.5, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 10),
              GlassSliderRow(
                label: 'i27 Liquid Glass Blur',
                value: s.glassBlur,
                min: 4,
                max: 32,
                accent: accent,
                valueText: '${s.glassBlur.round()} px',
                onChanged: (v) => widget.onSettingsChanged(s.copyWith(glassBlur: v)),
              ),
              GlassSliderRow(
                label: 'Rainbow Glow Animation Speed',
                value: s.glowSpeed,
                min: 0,
                max: 2.5,
                accent: const Color(0xFFFB7185),
                valueText: s.glowSpeed <= 0.05 ? 'Static' : '${s.glowSpeed.toStringAsFixed(1)}×',
                onChanged: (v) => widget.onSettingsChanged(s.copyWith(glowSpeed: v)),
              ),
              SwitchListTile.adaptive(
                contentPadding: EdgeInsets.zero,
                title: const Text('Live FPS Monitor Badge', style: TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w600)),
                subtitle: const Text('Displays real-time frame rate top-right', style: TextStyle(color: Colors.white54, fontSize: 11)),
                activeThumbColor: const Color(0xFF00F5D4),
                value: s.showFps,
                onChanged: (v) => widget.onSettingsChanged(s.copyWith(showFps: v)),
              ),
              const Divider(color: Colors.white12, height: 18),
              ...widget.diagnostics.entries.map(
                (e) => _kv(
                  _prettyKey(e.key),
                  e.value.toString(),
                  e.key == 'developer' ? const Color(0xFFFBBF24) : Colors.white70,
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  GlassChip(
                    label: _showRawJson ? 'Hide Edit JSON' : 'Inspect Edit JSON',
                    icon: Icons.data_object_rounded,
                    onTap: () => setState(() => _showRawJson = !_showRawJson),
                  ),
                  const SizedBox(width: 8),
                  GlassChip(
                    label: 'Copy Recipe',
                    icon: Icons.copy_rounded,
                    onTap: () async {
                      await NativeBridge.copyText(rawJson);
                      widget.onNotify('Copied active edit recipe JSON!');
                    },
                  ),
                ],
              ),
              if (_showRawJson) ...[
                const SizedBox(height: 10),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(14),
                    color: Colors.black.withValues(alpha: 0.48),
                  ),
                  child: SelectableText(
                    rawJson,
                    style: const TextStyle(color: Color(0xFF00F5D4), fontSize: 10.5, fontFamily: 'monospace'),
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 14),

        // GitHub Release / APK Update Card
        LiquidGlassCard(
          blur: blur,
          radius: 22,
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              const Icon(Icons.cloud_download_rounded, color: Color(0xFF38BDF8), size: 28),
              const SizedBox(width: 10),
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'GitHub APK Releases',
                      style: TextStyle(color: Colors.white, fontSize: 13.2, fontWeight: FontWeight.w700),
                    ),
                    Text(
                      'Deep373-hay/Ai-Enhancer • Developed by Deep',
                      style: TextStyle(color: Colors.white60, fontSize: 10.8),
                    ),
                  ],
                ),
              ),
              GlassChip(
                label: 'Open ↗',
                selected: true,
                accent: const Color(0xFF38BDF8),
                onTap: () => NativeBridge.copyAndOpenUrl(url: 'https://github.com/Deep373-hay/Ai-Enhancer/releases'),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _keyField({
    required String label,
    required String hint,
    required TextEditingController ctrl,
    required String url,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Flexible(
              child: Text(label, style: const TextStyle(color: Colors.white, fontSize: 11.8, fontWeight: FontWeight.w600)),
            ),
            GestureDetector(
              onTap: () => NativeBridge.copyAndOpenUrl(url: url),
              child: const Text(
                'Get Key ↗',
                style: TextStyle(color: Color(0xFF38BDF8), fontSize: 11, fontWeight: FontWeight.w700),
              ),
            ),
          ],
        ),
        const SizedBox(height: 5),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            color: Colors.black.withValues(alpha: 0.34),
            border: Border.all(color: Colors.white.withValues(alpha: 0.14), width: 0.8),
          ),
          child: TextField(
            controller: ctrl,
            obscureText: true,
            style: const TextStyle(color: Colors.white, fontSize: 12.2),
            decoration: InputDecoration(
              border: InputBorder.none,
              hintText: hint,
              hintStyle: const TextStyle(color: Colors.white38, fontSize: 11.2),
              isDense: true,
              contentPadding: const EdgeInsets.symmetric(vertical: 11),
            ),
          ),
        ),
      ],
    );
  }

  Widget _kv(String k, String v, Color vc) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 2.5),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 118,
              child: Text(k, style: const TextStyle(color: Colors.white54, fontSize: 11)),
            ),
            Expanded(
              child: Text(v, style: TextStyle(color: vc, fontSize: 11.2, fontWeight: FontWeight.w600)),
            ),
          ],
        ),
      );

  String _prettyKey(String k) => switch (k) {
        'totalRamMb' => 'Total RAM (MB)',
        'availRamMb' => 'Free RAM (MB)',
        'maxHeapMb' => 'Heap Limit (MB)',
        'maxVideoEncoder' => 'Max Video HW',
        'photo16kPipeline' => '16K Pipeline',
        'appVersion' => 'App Version',
        _ => k[0].toUpperCase() + k.substring(1),
      };
}
