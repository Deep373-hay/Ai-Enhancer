import 'dart:async';
import 'dart:io';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'models/edit_models.dart';
import 'screens/enhance_screen.dart';
import 'screens/hub_dev_screen.dart';
import 'screens/studio_chat_screen.dart';
import 'services/ai_engine.dart';
import 'services/gemini_image_service.dart';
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
          surface: Color(0xFF10131F),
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

class _AiEnhancerShellState extends State<AiEnhancerShell> with WidgetsBindingObserver {
  int _tabIndex = 0;
  AppSettings _settings = const AppSettings();
  MediaAsset? _media;
  EditParams _params = EditParams.autoEnhance(AiMode.argon, resolution: ResolutionPreset.x4);
  final List<EditParams> _undoStack = [];
  final List<ChatMessage> _messages = [];

  AiModelStatus _modelStatus = const AiModelStatus();
  bool _downloadingModel = false;
  double _modelProgress = 0.0;
  String _modelStatusText = '';

  bool _thinking = false;
  bool _exporting = false;
  double _exportProgress = 0.0;
  String _exportStatus = '';
  ExportResult? _lastExport;

  bool _checkingUpdate = false;
  DateTime? _lastUpdateCheck;
  bool _updateSheetOpen = false;
  double _updateDlProgress = 0.0;
  int _updateDlBytes = 0;
  int _updateTotalBytes = 0;
  String? _updateError;
  bool _updateDownloading = false;
  bool _updateReadyToInstall = false;
  StateSetter? _updateSheetSetState;

  Map<String, dynamic> _diagnostics = const {'developer': 'Deep'};
  Set<String> _installedApps = <String>{};
  StreamSubscription<BridgeEvent>? _eventSub;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _messages.add(
      ChatMessage(
        id: 'welcome',
        isUser: false,
        aiMode: AiMode.argon,
        providerBadge: 'Ai Enhancer • Developed by Deep',
        text:
            'Welcome! I am Ai Enhancer — built exclusively for Photo & Video Editing with true 2× / 4× Real-ESRGAN AI up to 8K & 16K.\n\n'
            '• Enhance tab keeps Color Lock ON by default — boosts resolution & crisp edges with zero color change\n'
            '• AI Studio lets you apply creative edits naturally (cinematic, golden hour, B&W, slow motion, mute, crop)\n'
            '• Real-ESRGAN 4× ONNX AI & 2-Pass GPU super-resolution run offline in the background, plus free Gemini, ChatGPT, OpenRouter & Groq links in Hub & Dev.',
        time: DateTime.now(),
      ),
    );
    _bootstrap();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      final last = _lastUpdateCheck;
      if (last == null || DateTime.now().difference(last) > const Duration(minutes: 30)) {
        _checkForUpdate(manual: false);
      }
    }
  }

  Future<void> _bootstrap() async {
    _eventSub = NativeBridge.eventStream.listen(_handleBridgeEvent);

    final loaded = await NativeBridge.loadSettings();
    final modelStat = await NativeBridge.getAiModelStatus();
    final diag = await NativeBridge.getDeviceDiagnostics();
    final pkgs = kConnectedApps.map((a) => a.packageName).whereType<String>().toList();
    final installed = await NativeBridge.checkInstalledApps(pkgs);
    final shared = await NativeBridge.consumeSharedMedia();

    if (!mounted) return;
    setState(() {
      _settings = loaded;
      _modelStatus = modelStat;
      _diagnostics = diag;
      _installedApps = installed;
      if (shared != null) {
        _media = shared;
        _lastExport = null;
        _tabIndex = shared.isVideo ? 1 : 0;
        if (!shared.isVideo) {
          _params = EditParams.autoEnhance(loaded.aiMode, resolution: ResolutionPreset.x4);
        }
      }
    });

    // Automatic silent startup update check (root level)
    unawaited(_checkForUpdate(manual: false));
  }

  void _handleBridgeEvent(BridgeEvent ev) {
    if (!mounted) return;
    switch (ev.event) {
      case 'progress':
        setState(() {
          _exporting = true;
          _exportProgress = ev.progress;
          _exportStatus = ev.message;
        });
        break;
      case 'done':
        final d = ev.data;
        final isVideo = d['isVideo'] as bool? ?? false;
        final previewPath = d['previewPath'] as String? ?? '';
        if (previewPath.isNotEmpty) {
          FileImage(File(previewPath)).evict();
        }
        final result = ExportResult(
          savedUri: d['savedUri'] as String? ?? '',
          fileName: d['fileName'] as String? ?? (isVideo ? 'AiEnhancer.mp4' : 'AiEnhancer.jpg'),
          width: (d['width'] as num?)?.toInt() ?? 0,
          height: (d['height'] as num?)?.toInt() ?? 0,
          inputWidth: (d['inputWidth'] as num?)?.toInt() ?? 0,
          inputHeight: (d['inputHeight'] as num?)?.toInt() ?? 0,
          fileSizeBytes: (d['fileSizeBytes'] as num?)?.toInt() ?? 0,
          elapsedMs: (d['elapsedMs'] as num?)?.toInt() ?? 0,
          mode: d['mode'] as String? ?? _settings.aiMode.name,
          presetOrNote: (isVideo ? d['note'] : d['qualityPreset']) as String? ?? '',
          engineUsed: d['engineUsed'] as String? ?? '',
          previewPath: previewPath,
          isVideo: isVideo,
        );
        final batchCount = (d['batchCount'] as num?)?.toInt();
        setState(() {
          _exporting = false;
          _exportProgress = 1.0;
          _lastExport = result;
        });
        if (batchCount != null && batchCount > 1) {
          _toast('Batch complete: saved $batchCount photos to Pictures/AiEnhancer!');
        } else if (result.isVideo) {
          _toast('Saved MP4 ${result.width}×${result.height} (${result.sizeLabel}) to Movies/AiEnhancer!');
        } else {
          final dims = result.inputWidth > 0
              ? '${result.inputWidth}×${result.inputHeight} → ${result.width}×${result.height}'
              : '${result.width}×${result.height}';
          final eng = result.engineUsed.isNotEmpty ? ' • ${result.engineUsed}' : '';
          _toast('Saved $dims$eng (${result.sizeLabel})!');
        }
        break;
      case 'cancelled':
        setState(() {
          _exporting = false;
          _exportProgress = 0.0;
          _exportStatus = '';
        });
        _toast('Enhancement cancelled.');
        break;
      case 'error':
        setState(() {
          _exporting = false;
          _exportProgress = 0.0;
          _exportStatus = '';
        });
        _toast('Export failed: ${ev.message}');
        break;
      case 'model_progress':
        setState(() {
          _downloadingModel = true;
          _modelProgress = ev.progress;
          _modelStatusText = ev.message;
        });
        break;
      case 'update_progress':
        _updateDlBytes = ev.downloadedBytes;
        _updateTotalBytes = ev.totalBytes;
        _updateDlProgress = ev.progress;
        _updateSheetSetState?.call(() {});
        break;
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _eventSub?.cancel();
    super.dispose();
  }

  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        behavior: SnackBarBehavior.floating,
        margin: const EdgeInsets.fromLTRB(18, 0, 18, 92),
        backgroundColor: const Color(0xFF141928),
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

  Future<void> _downloadAiModel() async {
    if (_downloadingModel) return;
    setState(() {
      _downloadingModel = true;
      _modelProgress = 0.02;
      _modelStatusText = 'Connecting to Hugging Face...';
    });
    try {
      final status = await NativeBridge.downloadAiModel();
      if (!mounted) return;
      setState(() {
        _downloadingModel = false;
        _modelStatus = status;
        _modelStatusText = '';
      });
      _toast('Real-ESRGAN 4× model downloaded and saved permanently!');
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _downloadingModel = false;
        _modelStatusText = '';
      });
      _toast('Model download failed: ${e.toString().replaceFirst("PlatformException(", "")}');
    }
  }

  Future<void> _deleteAiModel() async {
    await NativeBridge.deleteAiModel();
    final st = await NativeBridge.getAiModelStatus();
    if (!mounted) return;
    setState(() => _modelStatus = st);
    _toast('Removed Real-ESRGAN model from local storage.');
  }

  Future<void> _pickMedia(String type, {int? switchTab}) async {
    try {
      final picked = await NativeBridge.pickMedia(type: type);
      if (picked != null && mounted) {
        setState(() {
          _media = picked;
          _lastExport = null;
          _undoStack.clear();
          final isBigPhoto = !picked.isVideo && (picked.width >= 2400 || picked.height >= 2400);
          _params = picked.isVideo
              ? EditParams.neutral.copyWith(resolution: ResolutionPreset.r4k, colorLock: true, trimEndMs: picked.durationMs)
              : EditParams.autoEnhance(
                  _settings.aiMode,
                  resolution: isBigPhoto ? ResolutionPreset.r8k : ResolutionPreset.x4,
                );
          if (switchTab != null) {
            _tabIndex = switchTab;
          } else if (picked.isVideo) {
            _tabIndex = 0;
          }
        });
        _toast('Loaded ${picked.isVideo ? "video" : "photo"} (${picked.resolutionTag})');
      }
    } catch (e) {
      _toast('Could not pick media: $e');
    }
  }

  Future<void> _pickBatchAndEnhance() async {
    if (_exporting) return;
    try {
      final assets = await NativeBridge.pickBatchPhotos();
      if (assets.isEmpty || !mounted) return;
      setState(() {
        _exporting = true;
        _exportProgress = 0.03;
        _exportStatus = 'Starting batch enhancement for ${assets.length} photos...';
      });
      await NativeBridge.startEnhancementJob(
        kind: 'batch',
        paths: assets.map((a) => a.path).toList(),
        params: _params,
        settings: _settings,
      );
      _toast('Batch started in background (${assets.length} photos). You can lock the screen safely.');
    } catch (e) {
      if (!mounted) return;
      setState(() => _exporting = false);
      _toast('Batch start failed: $e');
    }
  }

  Future<void> _tryDemoPhoto() async {
    try {
      final demo = await NativeBridge.loadDemoPhoto();
      if (!mounted) return;
      setState(() {
        _media = demo;
        _lastExport = null;
        _params = EditParams.autoEnhance(_settings.aiMode, resolution: ResolutionPreset.x4);
      });
      _toast('Loaded demo photo — pick 2× or 4× and tap Upscale to compare real pixels!');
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

  Future<void> _exportCurrent({String prompt = '', bool fromGenerator = false}) async {
    final m = _media;
    if (m == null || _exporting) return;

    final activeParams = fromGenerator ? _params.copyWith(colorLock: true) : _params;

    // Optional Gemini native image-to-image generation followed by 4K/8K/16K pixel boost
    if (!m.isVideo && _settings.enhancerEngine == 'gemini_gen') {
      if (_settings.geminiApiKey.trim().isEmpty) {
        final choice = await showDialog<String>(
          context: context,
          builder: (ctx) => AlertDialog(
            backgroundColor: const Color(0xFF10131F),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
            title: const Text(
              'Gemini API Key Needed',
              style: TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w800),
            ),
            content: const Text(
              'To regenerate photos with Gemini Image AI (like the Gemini app), add your Gemini API key in Hub & Dev.\n\nOr run free offline Real-ESRGAN AI + Luma HD right now.',
              style: TextStyle(color: Color(0xFFCBD5E1), fontSize: 13, height: 1.45),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, 'offline'),
                child: const Text('Use Real-ESRGAN Offline', style: TextStyle(color: Color(0xFF34D399))),
              ),
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFFA78BFA),
                  foregroundColor: const Color(0xFF05050B),
                ),
                onPressed: () => Navigator.pop(ctx, 'hub'),
                child: const Text('Open Hub & Dev', style: TextStyle(fontWeight: FontWeight.w800)),
              ),
            ],
          ),
        );
        if (choice == 'hub') {
          setState(() => _tabIndex = 2);
        } else if (choice == 'offline') {
          await _startExportJob(
            m,
            _settings.copyWith(enhancerEngine: _modelStatus.ready ? 'ai' : 'fast_gpu'),
            paramsOverride: activeParams,
          );
        }
        return;
      }

      setState(() {
        _exporting = true;
        _exportProgress = 0.08;
        _exportStatus = 'Generating crisp HD photo with Gemini AI...';
      });
      try {
        final gen = await GeminiImageService.generateEnhancedImage(
          source: m,
          apiKey: _settings.geminiApiKey,
          userPrompt: prompt,
        );
        if (!mounted) return;
        setState(() {
          _exportProgress = 0.42;
          _exportStatus = 'Upscaling Gemini output to ${activeParams.resolution.label}...';
        });
        await _startExportJob(
          gen,
          _settings.copyWith(enhancerEngine: _modelStatus.ready ? 'ai' : 'fast_gpu'),
          paramsOverride: activeParams,
        );
      } catch (e) {
        if (!mounted) return;
        setState(() {
          _exporting = false;
          _exportProgress = 0.0;
          _exportStatus = '';
        });
        _toast(e.toString().replaceFirst('Exception: ', ''));
      }
      return;
    }

    // Never silently fall back to GPU when the user selected Real-ESRGAN AI.
    if (!m.isVideo && _settings.enhancerEngine == 'ai' && !_modelStatus.ready) {
      final choice = await showDialog<String>(
        context: context,
        builder: (ctx) => AlertDialog(
          backgroundColor: const Color(0xFF10131F),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
          title: const Text(
            'Real-ESRGAN AI Model Needed',
            style: TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w800),
          ),
          content: const Text(
            'Download the one-time ~4.7 MB Real-ESRGAN 4× ONNX model (saved permanently in app storage) for neural detail restoration with zero color shift.\n\nOr run Fast 2-Pass GPU super-resolution right now without downloading.',
            style: TextStyle(color: Color(0xFFCBD5E1), fontSize: 13, height: 1.45),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, 'gpu'),
              child: const Text('Use Fast 2-Pass GPU', style: TextStyle(color: Color(0xFF94A3B8))),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFF34D399),
                foregroundColor: const Color(0xFF05050B),
              ),
              onPressed: () => Navigator.pop(ctx, 'download'),
              child: const Text('Download AI Model', style: TextStyle(fontWeight: FontWeight.w800)),
            ),
          ],
        ),
      );
      if (choice == 'download') {
        await _downloadAiModel();
        return;
      }
      if (choice == 'gpu') {
        await _startExportJob(
          m,
          _settings.copyWith(enhancerEngine: 'fast_gpu'),
          paramsOverride: activeParams,
        );
      }
      return;
    }

    await _startExportJob(m, _settings, paramsOverride: activeParams);
  }

  Future<void> _startExportJob(
    MediaAsset m,
    AppSettings effectiveSettings, {
    EditParams? paramsOverride,
  }) async {
    final p = paramsOverride ?? _params;
    setState(() {
      _exporting = true;
      _exportProgress = 0.04;
      _exportStatus = m.isVideo
          ? 'Starting 2-Pass GPU ${p.resolution.label} video pipeline...'
          : 'Generating ${p.resolution.label} HD image...';
    });

    try {
      await NativeBridge.startEnhancementJob(
        kind: m.isVideo ? 'video' : 'photo',
        paths: [m.path],
        params: p,
        settings: effectiveSettings,
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _exporting = false;
        _exportStatus = '';
      });
      _toast('Could not start background job: $e');
    }
  }

  Future<void> _checkForUpdate({required bool manual}) async {
    if (_checkingUpdate) return;
    _lastUpdateCheck = DateTime.now();
    if (mounted) setState(() => _checkingUpdate = true);
    final info = await NativeBridge.checkForUpdate();
    if (!mounted) return;
    setState(() => _checkingUpdate = false);

    if (info.hasUpdate) {
      if (!_updateSheetOpen) _showOpaqueUpdateSheet(info);
    } else if (manual) {
      _toast(info.error ?? 'You are already on the latest version (v${info.currentVersion}).');
    }
  }

  void _showOpaqueUpdateSheet(UpdateInfo info) {
    _updateSheetOpen = true;
    _updateDlProgress = 0.0;
    _updateDlBytes = 0;
    _updateTotalBytes = 0;
    _updateError = null;
    _updateDownloading = false;
    _updateReadyToInstall = false;

    String fmtMb(int bytes) => (bytes / (1024 * 1024)).toStringAsFixed(1);

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      isDismissible: true,
      backgroundColor: const Color(0xFF10131F),
      barrierColor: Colors.black.withValues(alpha: 0.72),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          _updateSheetSetState = setSheetState;
          Future<void> startDownload() async {
            setSheetState(() {
              _updateDownloading = true;
              _updateError = null;
              _updateDlProgress = 0.0;
              _updateDlBytes = 0;
              _updateTotalBytes = 0;
            });
            try {
              final res = await NativeBridge.downloadUpdateApk(
                apkUrl: info.apkUrl,
                downloadUrl: info.downloadUrl,
              );
              if (res['ok'] == true) {
                setSheetState(() {
                  _updateDownloading = false;
                  _updateReadyToInstall = true;
                });
                final inst = await NativeBridge.launchDownloadedUpdate();
                if (inst['needsPermission'] == true) {
                  setSheetState(() {
                    _updateError =
                        'Allow "Install unknown apps" for Ai Enhancer, then tap Install Update again.';
                  });
                }
              }
            } catch (e) {
              setSheetState(() {
                _updateDownloading = false;
                _updateReadyToInstall = false;
                _updateError = e.toString().replaceAll(RegExp(r'^PlatformException\([^,]+,\s*|\s*,[^)]*\)$'), '');
              });
            }
          }

          Future<void> installNow() async {
            try {
              final inst = await NativeBridge.launchDownloadedUpdate();
              if (inst['needsPermission'] == true) {
                setSheetState(() {
                  _updateError =
                      'Allow "Install unknown apps" for Ai Enhancer, then tap Install Update again.';
                });
              }
            } catch (e) {
              setSheetState(() {
                _updateError = e.toString().replaceAll(RegExp(r'^PlatformException\([^,]+,\s*|\s*,[^)]*\)$'), '');
              });
            }
          }

          // 100% solid opaque Material 3 update sheet
          return Container(
            color: const Color(0xFF10131F),
            padding: const EdgeInsets.fromLTRB(22, 14, 22, 28),
            child: SafeArea(
              top: false,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Center(
                    child: Container(
                      width: 40,
                      height: 4,
                      decoration: BoxDecoration(
                        color: const Color(0xFF334155),
                        borderRadius: BorderRadius.circular(99),
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      Container(
                        width: 46,
                        height: 46,
                        decoration: BoxDecoration(
                          color: const Color(0xFF1E293B),
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: const Icon(Icons.system_update_rounded, color: Color(0xFF38BDF8), size: 26),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Update Available • v${info.latestVersion}',
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 17,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            Text(
                              'Installed: v${info.currentVersion} (${info.currentVersionCode}) → New build ${info.latestVersionCode}',
                              style: const TextStyle(color: Color(0xFF94A3B8), fontSize: 12),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: const Color(0xFF171C2C),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: const Color(0xFF28324A)),
                    ),
                    child: Text(
                      info.releaseNotes.isNotEmpty
                          ? info.releaseNotes
                          : 'Bug fixes, speed improvements, and enhanced upscaling.',
                      style: const TextStyle(color: Color(0xFFE2E8F0), fontSize: 12.6, height: 1.45),
                    ),
                  ),
                  if (_updateDownloading) ...[
                    const SizedBox(height: 16),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(99),
                      child: LinearProgressIndicator(
                        value: _updateTotalBytes > 0 ? _updateDlProgress.clamp(0.02, 1.0) : null,
                        minHeight: 8,
                        backgroundColor: const Color(0xFF242B3D),
                        valueColor: const AlwaysStoppedAnimation(Color(0xFF38BDF8)),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      _updateTotalBytes > 0
                          ? 'Downloading update: ${fmtMb(_updateDlBytes)} MB / ${fmtMb(_updateTotalBytes)} MB'
                          : 'Downloading update: ${fmtMb(_updateDlBytes)} MB...',
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: Color(0xFF94A3B8), fontSize: 12, fontWeight: FontWeight.w600),
                    ),
                  ],
                  if (_updateError != null) ...[
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: const Color(0xFF2C1720),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: const Color(0xFFFB7185)),
                      ),
                      child: Text(
                        _updateError!,
                        style: const TextStyle(color: Color(0xFFFECDD3), fontSize: 12.2, height: 1.35),
                      ),
                    ),
                  ],
                  const SizedBox(height: 18),
                  FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xFF38BDF8),
                      foregroundColor: const Color(0xFF05050B),
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                    ),
                    onPressed: _updateDownloading
                        ? null
                        : (_updateReadyToInstall ? installNow : startDownload),
                    icon: Icon(_updateReadyToInstall ? Icons.install_mobile_rounded : Icons.download_rounded),
                    label: Text(
                      _updateDownloading
                          ? 'Downloading...'
                          : (_updateReadyToInstall ? 'Install Update' : 'Download & Install'),
                      style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14),
                    ),
                  ),
                  const SizedBox(height: 8),
                  TextButton(
                    onPressed: () => Navigator.pop(ctx),
                    child: const Text('Later', style: TextStyle(color: Color(0xFF94A3B8), fontWeight: FontWeight.w600)),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    ).whenComplete(() {
      _updateSheetOpen = false;
      _updateSheetSetState = null;
    });
  }

  Future<void> _bridgeExternalAi(String url, String prompt, String name) async {
    final fullPrompt =
        'Act as an 8K/16K Photo & Video Editor assistant for Ai Enhancer. Return ONLY JSON {"reply":"...","edits":{exposure,brightness,contrast,saturation,vibrance,warmth,tint,highlights,shadows,sharpness,clarity,denoise,vignette,fade,sepia,grain,grayscale,aspectRatio,resolution,speed,mute}} for this edit request: $prompt';
    await NativeBridge.copyAndOpenUrl(url: url, copyText: fullPrompt);
    _toast('Copied edit prompt — paste it into $name, then paste the JSON reply back here.');
  }

  @override
  Widget build(BuildContext context) {
    final screens = [
      EnhanceScreen(
        media: _media,
        params: _params,
        settings: _settings,
        modelStatus: _modelStatus,
        downloadingModel: _downloadingModel,
        modelProgress: _modelProgress,
        modelStatusText: _modelStatusText,
        exporting: _exporting,
        exportProgress: _exportProgress,
        exportStatus: _exportStatus,
        lastExport: _lastExport,
        onParamsChanged: (p) => _setParams(p),
        onModeChanged: (m) => _updateSettings(_settings.copyWith(aiMode: m)),
        onEngineChanged: (e) => _updateSettings(_settings.copyWith(enhancerEngine: e)),
        onDownloadModel: _downloadAiModel,
        onCancelModelDownload: () => NativeBridge.cancelAiModelDownload(),
        onPickPhoto: () => _pickMedia('image', switchTab: 0),
        onPickVideo: () => _pickMedia('video', switchTab: 0),
        onPickBatchPhotos: _pickBatchAndEnhance,
        onTryDemo: _tryDemoPhoto,
        onGenerate: (prompt) => _exportCurrent(prompt: prompt, fromGenerator: true),
        onCancelExport: () => NativeBridge.cancelEnhancementJob(),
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
          _toast('Applied edit snapshot.');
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
        modelStatus: _modelStatus,
        checkingUpdate: _checkingUpdate,
        onCheckForUpdate: () => _checkForUpdate(manual: true),
        onDeleteModel: _deleteAiModel,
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
