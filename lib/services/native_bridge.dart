import 'package:flutter/services.dart';
import '../models/edit_models.dart';

class ProgressEvent {
  final double progress;
  final String message;
  const ProgressEvent(this.progress, this.message);
}

class NativeBridge {
  static const MethodChannel _ch = MethodChannel('com.ai.enhancer/native');
  static const EventChannel _prog = EventChannel('com.ai.enhancer/progress');

  static Stream<ProgressEvent> get progressStream => _prog.receiveBroadcastStream().map((event) {
        if (event is Map) {
          final p = (event['progress'] as num?)?.toDouble() ?? 0.0;
          final msg = event['message'] as String? ?? '';
          return ProgressEvent(p.clamp(0.0, 1.0), msg);
        }
        return const ProgressEvent(0.0, '');
      });

  static Future<MediaAsset?> pickMedia({String type = 'any'}) async {
    final res = await _ch.invokeMethod<dynamic>('pickMedia', {'type': type});
    if (res is Map) {
      return MediaAsset.fromMap(res);
    }
    return null;
  }

  static Future<MediaAsset?> consumeSharedMedia() async {
    try {
      final res = await _ch.invokeMethod<dynamic>('consumeSharedMedia');
      if (res is Map) {
        return MediaAsset.fromMap(res);
      }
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
    if (res is Map) {
      return MediaAsset.fromMap(res, isDemo: true);
    }
    throw Exception('Failed to load demo photo');
  }

  static Future<ExportResult> exportPhoto({
    required String path,
    required EditParams params,
    required AiMode aiMode,
  }) async {
    final res = await _ch.invokeMethod<dynamic>('enhanceAndExportPhoto', {
      'path': path,
      'params': params.toMap(aiMode: aiMode),
    });
    if (res is Map) {
      return ExportResult(
        savedUri: res['savedUri'] as String? ?? '',
        fileName: res['fileName'] as String? ?? 'AiEnhancer.jpg',
        width: (res['width'] as num?)?.toInt() ?? 0,
        height: (res['height'] as num?)?.toInt() ?? 0,
        fileSizeBytes: (res['fileSizeBytes'] as num?)?.toInt() ?? 0,
        elapsedMs: (res['elapsedMs'] as num?)?.toInt() ?? 0,
        mode: res['mode'] as String? ?? aiMode.name,
        presetOrNote: res['qualityPreset'] as String? ?? params.resolution.label,
        isVideo: false,
      );
    }
    throw Exception('Photo export returned empty result');
  }

  static Future<ExportResult> exportVideo({
    required String path,
    required EditParams params,
    required AiMode aiMode,
  }) async {
    final res = await _ch.invokeMethod<dynamic>('editAndExportVideo', {
      'path': path,
      'params': params.toMap(aiMode: aiMode),
    });
    if (res is Map) {
      return ExportResult(
        savedUri: res['savedUri'] as String? ?? '',
        fileName: res['fileName'] as String? ?? 'AiEnhancer.mp4',
        width: (res['width'] as num?)?.toInt() ?? 0,
        height: (res['height'] as num?)?.toInt() ?? 0,
        fileSizeBytes: (res['fileSizeBytes'] as num?)?.toInt() ?? 0,
        elapsedMs: (res['elapsedMs'] as num?)?.toInt() ?? 0,
        mode: res['mode'] as String? ?? aiMode.name,
        presetOrNote: res['note'] as String? ?? '',
        isVideo: true,
      );
    }
    throw Exception('Video export returned empty result');
  }

  static Future<String?> getVisionThumbnailBase64(String path, bool isVideo) async {
    try {
      return await _ch.invokeMethod<String>('getVisionThumbnailBase64', {
        'path': path,
        'isVideo': isVideo,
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
      final res = await _ch.invokeMethod<bool>('openAppOrStore', {
        'packageName': packageName,
        'fallbackUrl': fallbackUrl,
      });
      return res ?? false;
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
      if (res is Map) {
        return AppSettings.fromPrefs(res);
      }
    } catch (_) {}
    return const AppSettings();
  }

  static Future<Map<String, dynamic>> getDeviceDiagnostics() async {
    try {
      final res = await _ch.invokeMethod<dynamic>('getDeviceDiagnostics');
      if (res is Map) {
        return res.map((k, v) => MapEntry(k.toString(), v));
      }
    } catch (_) {}
    return {
      'device': 'Android Device',
      'android': 'Unknown',
      'abi': 'arm64-v8a',
      'maxVideoEncoder': '3840×2160',
      'photo16kPipeline': 'Streaming 16-row YCbCr JPEG',
      'developer': 'Deep',
    };
  }
}
