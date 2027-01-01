import 'package:flutter/services.dart';
import '../models/edit_models.dart';

class BridgeEvent {
  final String event; // progress, done, error, cancelled, model_progress, update_progress
  final Map<dynamic, dynamic> data;
  const BridgeEvent(this.event, this.data);

  double get progress => ((data['progress'] as num?)?.toDouble() ?? 0.0).clamp(0.0, 1.0);
  String get message => data['message'] as String? ?? '';
  int get downloadedBytes => (data['downloadedBytes'] as num?)?.toInt() ?? 0;
  int get totalBytes => (data['totalBytes'] as num?)?.toInt() ?? 0;
}

class NativeBridge {
  static const MethodChannel _ch = MethodChannel('com.ai.enhancer/native');
  static const EventChannel _prog = EventChannel('com.ai.enhancer/progress');

  static Stream<BridgeEvent> get eventStream => _prog.receiveBroadcastStream().map((raw) {
        if (raw is Map) {
          final ev = raw['event'] as String? ?? 'progress';
          return BridgeEvent(ev, raw);
        }
        return const BridgeEvent('progress', {});
      });

  static Future<MediaAsset?> pickMedia({String type = 'any'}) async {
    final res = await _ch.invokeMethod<dynamic>('pickMedia', {'type': type});
    if (res is Map) return MediaAsset.fromMap(res);
    return null;
  }

  static Future<List<MediaAsset>> pickBatchPhotos() async {
    final res = await _ch.invokeMethod<List<dynamic>>('pickBatchPhotos');
    if (res == null) return const [];
    return res.whereType<Map>().map((m) => MediaAsset.fromMap(m)).toList();
  }

  static Future<MediaAsset?> consumeSharedMedia() async {
    try {
      final res = await _ch.invokeMethod<dynamic>('consumeSharedMedia');
      if (res is Map) return MediaAsset.fromMap(res);
    } catch (_) {}
    return null;
  }

  static Future<MediaAsset> loadDemoPhoto() async {
    final data = await rootBundle.load('assets/sample_studio.jpg');
    final bytes = data.buffer.asUint8List();
    final res = await _ch.invokeMethod<dynamic>('saveBytesToCache', {
      'bytes': bytes,
      'name': 'ai_enhancer_kolkata_demo.jpg',
    });
    if (res is Map) return MediaAsset.fromMap(res, isDemo: true);
    throw Exception('Failed to load demo photo');
  }

  // ForegroundService background job execution (single photo, batch, video)
  static Future<void> startEnhancementJob({
    required String kind, // 'photo', 'batch', 'video'
    required List<String> paths,
    required EditParams params,
    required AppSettings settings,
  }) async {
    final map = params.toMap(aiMode: settings.aiMode)
      ..['enhancerEngine'] = settings.enhancerEngine
      ..['aiTileSize'] = settings.aiTileSize;
    await _ch.invokeMethod('startEnhancementJob', {
      'kind': kind,
      'paths': paths,
      'params': map,
    });
  }

  static Future<void> cancelEnhancementJob() async {
    try {
      await _ch.invokeMethod('cancelEnhancementJob');
    } catch (_) {}
  }

  // Real-ESRGAN ONNX model management (permanent filesDir/models/)
  static Future<AiModelStatus> getAiModelStatus() async {
    try {
      final res = await _ch.invokeMethod<dynamic>('getAiModelStatus');
      if (res is Map) return AiModelStatus.fromMap(res);
    } catch (_) {}
    return const AiModelStatus();
  }

  static Future<AiModelStatus> downloadAiModel() async {
    final res = await _ch.invokeMethod<dynamic>('downloadAiModel');
    if (res is Map) return AiModelStatus.fromMap(res);
    throw Exception('Model download returned empty result');
  }

  static Future<void> cancelAiModelDownload() async {
    try {
      await _ch.invokeMethod('cancelAiModelDownload');
    } catch (_) {}
  }

  static Future<bool> deleteAiModel() async {
    try {
      return await _ch.invokeMethod<bool>('deleteAiModel') ?? false;
    } catch (_) {
      return false;
    }
  }

  // In-app silent auto-updater (zero Chrome, signature verified)
  static Future<UpdateInfo> checkForUpdate() async {
    try {
      final res = await _ch.invokeMethod<dynamic>('checkForUpdate');
      if (res is Map) return UpdateInfo.fromMap(res);
    } catch (e) {
      return UpdateInfo(error: e.toString());
    }
    return const UpdateInfo();
  }

  static Future<Map<String, dynamic>> downloadUpdateApk({
    required String apkUrl,
    required String downloadUrl,
  }) async {
    final res = await _ch.invokeMethod<dynamic>('downloadUpdateApk', {
      'apkUrl': apkUrl,
      'downloadUrl': downloadUrl,
    });
    if (res is Map) return res.map((k, v) => MapEntry(k.toString(), v));
    throw Exception('Update download failed.');
  }

  static Future<Map<String, dynamic>> launchDownloadedUpdate() async {
    final res = await _ch.invokeMethod<dynamic>('launchDownloadedUpdate');
    if (res is Map) return res.map((k, v) => MapEntry(k.toString(), v));
    return {'launched': false, 'needsPermission': false};
  }

  static Future<MediaAsset?> saveBytesToCache(Uint8List bytes, String name) async {
    try {
      final res = await _ch.invokeMethod<dynamic>('saveBytesToCache', {
        'bytes': bytes,
        'name': name,
      });
      if (res is Map) return MediaAsset.fromMap(res);
    } catch (_) {}
    return null;
  }

  static Future<String?> getVisionThumbnailBase64(
    String path,
    bool isVideo, {
    int maxSide = 512,
    int quality = 72,
  }) async {
    try {
      return await _ch.invokeMethod<String>('getVisionThumbnailBase64', {
        'path': path,
        'isVideo': isVideo,
        'maxSide': maxSide,
        'quality': quality,
      });
    } catch (_) {
      return null;
    }
  }

  static Future<void> shareUri({
    required String uri,
    required String mimeType,
    String? packageName,
    String? caption,
  }) async {
    await _ch.invokeMethod('shareUri', {
      'uri': uri,
      'mimeType': mimeType,
      'packageName': packageName,
      'caption': caption,
    });
  }

  static Future<void> copyAndOpenUrl({required String url, String copyText = ''}) async {
    await _ch.invokeMethod('copyAndOpenUrl', {'url': url, 'copyText': copyText});
  }

  static Future<void> copyText(String text) async {
    await _ch.invokeMethod('copyText', {'text': text});
  }

  static Future<bool> openAppOrStore({
    required String packageName,
    required String fallbackUrl,
  }) async {
    try {
      return await _ch.invokeMethod<bool>('openAppOrStore', {
            'packageName': packageName,
            'fallbackUrl': fallbackUrl,
          }) ??
          false;
    } catch (_) {
      return false;
    }
  }

  static Future<Set<String>> checkInstalledApps(List<String> packages) async {
    try {
      final res = await _ch.invokeMethod<List<dynamic>>('checkInstalledApps', {
        'packages': packages,
      });
      return res?.whereType<String>().toSet() ?? <String>{};
    } catch (_) {
      return <String>{};
    }
  }

  static Future<void> saveSettings(AppSettings settings) async {
    await _ch.invokeMethod('savePrefs', {'values': settings.toPrefs()});
  }

  static Future<AppSettings> loadSettings() async {
    try {
      final res = await _ch.invokeMethod<dynamic>('loadPrefs');
      if (res is Map) return AppSettings.fromPrefs(res);
    } catch (_) {}
    return const AppSettings();
  }

  static Future<Map<String, dynamic>> getDeviceDiagnostics() async {
    try {
      final res = await _ch.invokeMethod<dynamic>('getDeviceDiagnostics');
      if (res is Map) return res.map((k, v) => MapEntry(k.toString(), v));
    } catch (_) {}
    return {
      'device': 'Android Device',
      'android': 'Unknown',
      'abi': 'arm64-v8a',
      'maxVideoEncoder': '3840×2160',
      'photo16kPipeline': 'ONNX Real-ESRGAN 4x + 2-Pass GPU',
      'developer': 'Deep',
    };
  }
}
