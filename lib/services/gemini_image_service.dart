import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/services.dart';
import '../models/edit_models.dart';
import 'native_bridge.dart';

/// Calls Gemini's native image editing/generation models (`gemini-3.1-flash-lite-image`,
/// fallback `gemini-2.5-flash-image`) to regenerate a crisp, high-definition version
/// of the uploaded photo while preserving subject identity and natural colors.
class GeminiImageService {
  static const List<String> _models = [
    'gemini-3.1-flash-lite-image',
    'gemini-2.5-flash-image',
  ];

  static Future<MediaAsset> generateEnhancedImage({
    required MediaAsset source,
    required String apiKey,
    required String userPrompt,
  }) async {
    final trimmedKey = apiKey.trim();
    if (trimmedKey.isEmpty) {
      throw Exception('Add your Gemini API key in Hub & Dev to use Gemini AI Gen.');
    }

    final imgB64 = await NativeBridge.getVisionThumbnailBase64(
      source.path,
      false,
      maxSide: 1280,
      quality: 88,
    );
    if (imgB64 == null || imgB64.isEmpty) {
      throw Exception('Could not prepare photo for Gemini image generation.');
    }

    final effectivePrompt = userPrompt.trim().isNotEmpty
        ? '${userPrompt.trim()}. Strictly keep the same person, face, pose, clothing, background, and natural original colors with crisp photorealistic HD clarity and zero blur.'
        : 'Restore and regenerate this exact photo in ultra-sharp photorealistic HD quality. Remove blur, camera haze, and JPEG noise. Strictly keep the exact same person, face, pose, clothing, background, framing, and natural original colors.';

    Object? lastErr;
    for (final model in _models) {
      final client = HttpClient()..connectionTimeout = const Duration(seconds: 25);
      try {
        final uri = Uri.parse(
          'https://generativelanguage.googleapis.com/v1beta/models/$model:generateContent?key=$trimmedKey',
        );
        final body = {
          'contents': [
            {
              'role': 'user',
              'parts': [
                {'text': effectivePrompt},
                {
                  'inline_data': {
                    'mime_type': 'image/jpeg',
                    'data': imgB64,
                  }
                },
              ]
            }
          ],
          'generationConfig': {
            'responseModalities': ['TEXT', 'IMAGE'],
          },
        };
        final req = await client.postUrl(uri).timeout(const Duration(seconds: 25));
        req.headers.set('Content-Type', 'application/json');
        req.add(utf8.encode(jsonEncode(body)));
        final resp = await req.close().timeout(const Duration(seconds: 55));
        final text = await resp.transform(utf8.decoder).join().timeout(const Duration(seconds: 55));
        if (resp.statusCode < 200 || resp.statusCode >= 300) {
          throw Exception('Gemini HTTP ${resp.statusCode}: ${text.length > 140 ? text.substring(0, 140) : text}');
        }

        final decoded = jsonDecode(text) as Map<String, dynamic>;
        final candidates = decoded['candidates'] as List<dynamic>?;
        final parts = candidates?.firstOrNull?['content']?['parts'] as List<dynamic>?;
        if (parts != null) {
          for (final p in parts) {
            if (p is! Map) continue;
            final inline = (p['inlineData'] ?? p['inline_data']) as Map?;
            final dataB64 = inline?['data'] as String?;
            if (dataB64 != null && dataB64.isNotEmpty) {
              final mime = (inline?['mimeType'] ?? inline?['mime_type'] ?? 'image/png').toString();
              final ext = mime.contains('jpeg') || mime.contains('jpg') ? 'jpg' : 'png';
              final bytes = base64Decode(dataB64);
              final saved = await NativeBridge.saveBytesToCache(
                Uint8List.fromList(bytes),
                'gemini_gen_${DateTime.now().millisecondsSinceEpoch}.$ext',
              );
              if (saved != null) return saved;
            }
          }
        }
        throw Exception('Gemini returned text without an image.');
      } catch (e) {
        lastErr = e;
      } finally {
        client.close(force: true);
      }
    }
    throw Exception('Gemini Image Gen failed: $lastErr');
  }
}
