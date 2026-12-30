import 'dart:async';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'models/edit_models.dart';
import 'screens/enhance_screen.dart';
import 'screens/hub_dev_screen.dart';
import 'screens/studio_chat_screen.dart';
import 'services/ai_engine.dart';
import 'services/native_bridge.dart';
import 'widgets/liquid_glass.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: Brightness.light,
      systemNavigationBarColor: Colors.transparent,
      systemNavigationBarIconBrightness: Brightness.light,
    ),
  );
  runApp(const AiEnhancerApp());
}

class AiEnhancerApp extends StatelessWidget {
  const AiEnhancerApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Ai Enhancer',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        brightness: Brightness.dark,
        scaffoldBackgroundColor: const Color(0xFF05050B),
        fontFamily: 'Roboto',
        useMaterial3: true,
        colorScheme: const ColorScheme.dark(
          primary: Color(0xFF38BDF8),
          secondary: Color(0xFF00F5D4),
          surface: Color(0xFF0A0D18),
        ),
      ),
      home: const AiEnhancerShell(),
    );
  }
}

class AiEnhancerShell extends StatefulWidget {
  const AiEnhancerShell({super.key});

  @override
  State<AiEnhancerShell> createState() => _AiEnhancerShellState();
}

class _AiEnhancerShellState extends State<AiEnhancerShell> {
  int _tabIndex = 0;
  AppSettings _settings = const AppSettings();
  MediaAsset? _media;
  EditParams _params = EditParams.autoEnhance(AiMode.argon, resolution: ResolutionPreset.r8k);
  final List<EditParams> _undoStack = [];
  final List<ChatMessage> _messages = [];
  bool _thinking = false;
  bool _exporting = false;
  double _exportProgress = 0.0;
  String _exportStatus = '';
  ExportResult? _lastExport;
  Map<String, dynamic> _diagnostics = const {'developer': 'Deep'};
  Set<String> _installedApps = <String>{};
  StreamSubscription<ProgressEvent>? _progressSub;

  @override
  void initState() {
    super.initState();
    _messages.add(
      ChatMessage(
        id: 'welcome',
        isUser: false,
        aiMode: AiMode.argon,
        providerBadge: 'Ai Enhancer • Developed by Deep',
        text:
            'Welcome! Ami Ai Enhancer — sudhu **Photo & Video Editing (up to 8K & 16K)** er jonno banano.\n\n'
            '• Photo ba Video add koro (+ icon)\n'
            '• English, বাংলা বা Banglish e bolo kemon edit lagbe\n'
            '• Free Local AI built-in — ar proyojon hole Gemini, ChatGPT, OpenRouter, Groq & free editing apps (Snapseed, CapCut, VN, Photopea) Hub theke connect korte paro!',
        time: DateTime.now(),
      ),
    );
    _bootstrap();
  }

  Future<void> _bootstrap() async {
    _progressSub = NativeBridge.progressStream.listen((ev) {
      if (mounted && _exporting) {
        setState(() {
          _exportProgress = ev.progress;
          _exportStatus = ev.message;
        });
      }
    });

    final loaded = await NativeBridge.loadSettings();
    final diag = await NativeBridge.getDeviceDiagnostics();
    final pkgs = kConnectedApps.map((a) => a.packageName).whereType<String>().toList();
    final installed = await NativeBridge.checkInstalledApps(pkgs);
    final shared = await NativeBridge.consumeSharedMedia();

    if (!mounted) return;
    setState(() {
      _settings = loaded;
      _diagnostics = diag;
      _installedApps = installed;
      if (shared != null) {
        _media = shared;
        _tabIndex = shared.isVideo ? 1 : 0;
      }
    });
  }

  @override
  void dispose() {
    _progressSub?.cancel();
    super.dispose();
  }

  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        behavior: SnackBarBehavior.floating,
        margin: const EdgeInsets.fromLTRB(18, 0, 18, 92),
        backgroundColor: const Color(0xEE111626),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(color: _settings.aiMode.primaryAccent.withValues(alpha: 0.55), width: 0.9),
        ),
        content: Text(msg, style: const TextStyle(color: Colors.white, fontSize: 12.6, fontWeight: FontWeight.w600)),
        duration: const Duration(seconds: 3),
      ),
    );
  }

  void _updateSettings(AppSettings next) {
    setState(() => _settings = next);
    NativeBridge.saveSettings(next);
  }

  void _setParams(EditParams next, {bool recordUndo = false}) {
    setState(() {
      if (recordUndo) {
        _undoStack.add(_params);
        if (_undoStack.length > 20) _undoStack.removeAt(0);
      }
      _params = next;
    });
  }

  Future<void> _pickMedia(String type, {int? switchTab}) async {
    try {
      final picked = await NativeBridge.pickMedia(type: type);
      if (picked != null && mounted) {
        setState(() {
          _media = picked;
          _undoStack.clear();
          _params = picked.isVideo
              ? EditParams.neutral.copyWith(resolution: ResolutionPreset.r4k, trimEndMs: picked.durationMs)
              : EditParams.autoEnhance(_settings.aiMode, resolution: ResolutionPreset.r8k);
          if (switchTab != null) {
            _tabIndex = switchTab;
          } else if (picked.isVideo) {
            _tabIndex = 1;
          }
        });
        _toast('Loaded ${picked.isVideo ? "video" : "photo"} (${picked.resolutionTag})');
      }
    } catch (e) {
      _toast('Could not pick media: $e');
    }
  }

  Future<void> _tryDemoPhoto() async {
    try {
      final demo = await NativeBridge.loadDemoPhoto();
      if (!mounted) return;
      setState(() {
        _media = demo;
        _params = EditParams.autoEnhance(_settings.aiMode, resolution: ResolutionPreset.r8k);
      });
      _toast('Loaded Kolkata demo photo — slide Before/After!');
    } catch (e) {
      _toast('Demo load error: $e');
    }
  }

  Future<void> _sendPrompt(String prompt) async {
    final userMsg = ChatMessage(
      id: 'u_${DateTime.now().microsecondsSinceEpoch}',
      isUser: true,
      aiMode: _settings.aiMode,
      text: prompt,
      time: DateTime.now(),
    );
    setState(() {
      _messages.add(userMsg);
      _thinking = true;
    });

    final resp = await AiEngine.processPrompt(
      prompt: prompt,
      settings: _settings,
      currentParams: _params,
      media: _media,
    );

    if (!mounted) return;
    EditParams? snapshot;
    if (resp.editPatch.isNotEmpty || resp.resetFirst) {
      _undoStack.add(_params);
      if (_undoStack.length > 20) _undoStack.removeAt(0);
      final updated = _params.mergeJson(resp.editPatch, resetFirst: resp.resetFirst);
      _params = updated;
      snapshot = updated;
    }

    setState(() {
      _thinking = false;
      _messages.add(
        ChatMessage(
          id: 'a_${DateTime.now().microsecondsSinceEpoch}',
          isUser: false,
          aiMode: _settings.aiMode,
          providerBadge: resp.providerUsed,
          text: resp.reply,
          appliedChips: resp.changedLabels,
          snapshotParams: snapshot,
          rawPromptForBridge: prompt,
          time: DateTime.now(),
        ),
      );
    });
  }

  Future<void> _exportCurrent() async {
    final m = _media;
    if (m == null || _exporting) return;
    setState(() {
      _exporting = true;
      _exportProgress = 0.04;
      _exportStatus = m.isVideo ? 'Starting hardware video pipeline...' : 'Starting ${ _params.resolution.label.toUpperCase()} streaming pipeline...';
    });

    try {
      final result = m.isVideo
          ? await NativeBridge.exportVideo(path: m.path, params: _params, aiMode: _settings.aiMode)
          : await NativeBridge.exportPhoto(path: m.path, params: _params, aiMode: _settings.aiMode);
      if (!mounted) return;
      setState(() {
        _exporting = false;
        _exportProgress = 1.0;
        _lastExport = result;
      });
      _toast(
        result.isVideo
            ? 'Saved MP4 ${result.width}×${result.height} (${result.sizeLabel}) to Movies/AiEnhancer!'
            : 'Saved ${result.presetOrNote} ${result.width}×${result.height} (${result.sizeLabel})!',
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _exporting = false;
        _exportStatus = '';
      });
      _toast('Export failed: ${e.toString().replaceFirst("PlatformException(", "")}');
    }
  }

  Future<void> _bridgeExternalAi(String url, String prompt, String name) async {
    final fullPrompt =
        'Act as an 8K/16K Photo & Video Editor assistant for Ai Enhancer. Return ONLY JSON {"reply":"...","edits":{exposure,brightness,contrast,saturation,vibrance,warmth,tint,highlights,shadows,sharpness,clarity,denoise,vignette,fade,sepia,grain,grayscale,aspectRatio,resolution,speed,mute}} for this edit request: $prompt';
    await NativeBridge.copyAndOpenUrl(url: url, copyText: fullPrompt);
    _toast('Copied JSON edit prompt — paste into $name free, then paste reply back here!');
  }

  @override
  Widget build(BuildContext context) {
    final screens = [
      EnhanceScreen(
        media: _media,
        params: _params,
        settings: _settings,
        exporting: _exporting,
        exportProgress: _exportProgress,
        exportStatus: _exportStatus,
        lastExport: _lastExport,
        onParamsChanged: (p) => _setParams(p),
        onModeChanged: (m) => _updateSettings(_settings.copyWith(aiMode: m)),
        onPickPhoto: () => _pickMedia('image', switchTab: 0),
        onTryDemo: _tryDemoPhoto,
        onExport: _exportCurrent,
        onSendToStudio: () => setState(() => _tabIndex = 1),
        onShareExport: (r) => NativeBridge.shareUri(
          uri: r.savedUri,
          mimeType: r.isVideo ? 'video/mp4' : 'image/jpeg',
        ),
      ),
      StudioChatScreen(
        media: _media,
        params: _params,
        settings: _settings,
        messages: _messages,
        thinking: _thinking,
        exporting: _exporting,
        exportProgress: _exportProgress,
        exportStatus: _exportStatus,
        canUndo: _undoStack.isNotEmpty,
        onSendPrompt: _sendPrompt,
        onParamsChanged: (p) => _setParams(p),
        onRestoreSnapshot: (p) {
          _setParams(p, recordUndo: true);
          _toast('Applied edit snapshot!');
        },
        onModeChanged: (m) => _updateSettings(_settings.copyWith(aiMode: m)),
        onUndo: () {
          if (_undoStack.isEmpty) return;
          setState(() => _params = _undoStack.removeLast());
        },
        onReset: () => _setParams(EditParams.neutral, recordUndo: true),
        onPickPhoto: () => _pickMedia('image', switchTab: 1),
        onPickVideo: () => _pickMedia('video', switchTab: 1),
        onTryDemo: _tryDemoPhoto,
        onExport: _exportCurrent,
        onAskGeminiFree: (p) => _bridgeExternalAi('https://gemini.google.com/', p, 'Gemini'),
        onAskChatGptFree: (p) => _bridgeExternalAi('https://chatgpt.com/', p, 'ChatGPT'),
      ),
      HubDevScreen(
        settings: _settings,
        currentParams: _params,
        activeMedia: _media,
        lastExport: _lastExport,
        diagnostics: _diagnostics,
        installedPackages: _installedApps,
        onSettingsChanged: _updateSettings,
        onNotify: _toast,
      ),
    ];

    return Scaffold(
      resizeToAvoidBottomInset: true,
      body: RainbowAuroraBackground(
        glowSpeed: _settings.glowSpeed,
        aiMode: _settings.aiMode,
        child: SafeArea(
          bottom: false,
          child: Stack(
            children: [
              IndexedStack(index: _tabIndex, children: screens),
              if (_settings.showFps)
                const Positioned(
                  right: 14,
                  top: 6,
                  child: FpsCounterBadge(),
                ),
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: SafeArea(
                  top: false,
                  child: GlassBottomDock(
                    currentIndex: _tabIndex,
                    onTap: (i) => setState(() => _tabIndex = i),
                    blur: _settings.glassBlur,
                    aiMode: _settings.aiMode,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
