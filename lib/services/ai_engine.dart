import 'dart:async';
import 'dart:convert';
import 'dart:io';
import '../models/edit_models.dart';
import 'native_bridge.dart';

class AiEditResponse {
  final String reply;
  final Map<String, dynamic> editPatch;
  final bool resetFirst;
  final String providerUsed;
  final List<String> changedLabels;
  final String? errorNote;

  const AiEditResponse({
    required this.reply,
    required this.editPatch,
    this.resetFirst = false,
    required this.providerUsed,
    required this.changedLabels,
    this.errorNote,
  });
}

class ConnectedEditingApp {
  final String id;
  final String name;
  final String category; // AI, Photo, Video, Upscale, Web
  final String tagline;
  final String priceBadge;
  final String? packageName;
  final String webUrl;

  const ConnectedEditingApp({
    required this.id,
    required this.name,
    required this.category,
    required this.tagline,
    required this.priceBadge,
    this.packageName,
    required this.webUrl,
  });
}

/// All free AI assistants & editing apps connected inside Ai Enhancer's Ecosystem Hub.
const List<ConnectedEditingApp> kConnectedApps = [
  ConnectedEditingApp(
    id: 'gemini_web',
    name: 'Google Gemini',
    category: 'AI',
    tagline: 'Free AI vision & creative editing recipes',
    priceBadge: 'FREE',
    packageName: 'com.google.android.apps.bard',
    webUrl: 'https://gemini.google.com/',
  ),
  ConnectedEditingApp(
    id: 'chatgpt_web',
    name: 'ChatGPT',
    category: 'AI',
    tagline: 'Prompt polish, color-grade JSON & ideas',
    priceBadge: 'FREE TIER',
    packageName: 'com.openai.chatgpt',
    webUrl: 'https://chatgpt.com/',
  ),
  ConnectedEditingApp(
    id: 'snapseed',
    name: 'Snapseed',
    category: 'Photo',
    tagline: 'Pro selective healing, HDR & curves',
    priceBadge: '100% FREE',
    packageName: 'com.niksoftware.snapseed',
    webUrl: 'https://play.google.com/store/apps/details?id=com.niksoftware.snapseed',
  ),
  ConnectedEditingApp(
    id: 'photopea',
    name: 'Photopea Studio',
    category: 'Web',
    tagline: 'Free Photoshop-grade layers, PSD & masks',
    priceBadge: 'FREE WEB',
    webUrl: 'https://www.photopea.com/',
  ),
  ConnectedEditingApp(
    id: 'capcut',
    name: 'CapCut',
    category: 'Video',
    tagline: 'Reels templates, auto-captions & smooth FX',
    priceBadge: 'FREE',
    packageName: 'com.lemon.lvoverseas',
    webUrl: 'https://www.capcut.com/',
  ),
  ConnectedEditingApp(
    id: 'vn',
    name: 'VN Video Editor',
    category: 'Video',
    tagline: 'No-watermark 4K multi-track timeline',
    priceBadge: 'FREE',
    packageName: 'com.frontrow.vlog',
    webUrl: 'https://play.google.com/store/apps/details?id=com.frontrow.vlog',
  ),
  ConnectedEditingApp(
    id: 'lightroom',
    name: 'Lightroom Mobile',
    category: 'Photo',
    tagline: 'RAW color grading, HSL & tone presets',
    priceBadge: 'FREE TIER',
    packageName: 'com.adobe.lrmobile',
    webUrl: 'https://play.google.com/store/apps/details?id=com.adobe.lrmobile',
  ),
  ConnectedEditingApp(
    id: 'inshot',
    name: 'InShot',
    category: 'Video',
    tagline: 'Fast video trim, music, filters & export',
    priceBadge: 'FREE',
    packageName: 'com.camerasideas.instashot',
    webUrl: 'https://play.google.com/store/apps/details?id=com.camerasideas.instashot',
  ),
  ConnectedEditingApp(
    id: 'upscale_media',
    name: 'Upscale.media',
    category: 'Upscale',
    tagline: 'Free cloud AI 4× photo upscaler',
    priceBadge: 'FREE',
    webUrl: 'https://www.upscale.media/',
  ),
  ConnectedEditingApp(
    id: 'removebg',
    name: 'Remove.bg',
    category: 'Photo',
    tagline: 'One-tap AI background remover',
    priceBadge: 'FREE',
    webUrl: 'https://www.remove.bg/',
  ),
  ConnectedEditingApp(
    id: 'adobe_express',
    name: 'Adobe Express',
    category: 'Web',
    tagline: 'Free templates, AI quick actions & resize',
    priceBadge: 'FREE',
    webUrl: 'https://new.express.adobe.com/',
  ),
  ConnectedEditingApp(
    id: 'huggingface',
    name: 'Hugging Face Spaces',
    category: 'AI',
    tagline: 'Open-source Real-ESRGAN & GFPGAN demos',
    priceBadge: 'FREE OSS',
    webUrl: 'https://huggingface.co/spaces?search=upscale+realesrgan',
  ),
  ConnectedEditingApp(
    id: 'alight',
    name: 'Alight Motion',
    category: 'Video',
    tagline: 'Keyframe motion graphics & velocity edits',
    priceBadge: 'FREE',
    packageName: 'com.alightcreative.motion',
    webUrl: 'https://play.google.com/store/apps/details?id=com.alightcreative.motion',
  ),
  ConnectedEditingApp(
    id: 'picsart',
    name: 'PicsArt',
    category: 'Photo',
    tagline: 'Collage, stickers & AI creative effects',
    priceBadge: 'FREE TIER',
    packageName: 'com.picsart.studio',
    webUrl: 'https://play.google.com/store/apps/details?id=com.picsart.studio',
  ),
];

class AiEngine {
  static String _systemPrompt(AiMode mode, bool isVideo, EditParams current) => '''
You are Ai Enhancer (${mode.label} mode — ${mode.tagline}), a personal photo and video editing AI developed by Deep.
STRICT RULE: You ONLY help with photo & video editing, color grading, upscaling (up to 8K & 16K), restoration, cropping, video trim/speed/audio, and camera looks. If the user asks something completely unrelated to photo/video editing, politely steer them back to editing.
Respond in the same language style as the user (English, Bengali, or Banglish). Keep replies concise, friendly, and practical.
Always return a STRICT JSON object with NO markdown fences and NO extra text outside JSON:
{
  "reply": "Short friendly explanation of what you applied or suggest",
  "resetFirst": false,
  "edits": {
    // Only include changed numeric/boolean/string keys from this exact schema:
    // exposure (-100..100), brightness (-100..100), contrast (-100..100),
    // saturation (-100..100), vibrance (-100..100), warmth (-100..100), tint (-100..100),
    // highlights (-100..100), shadows (-100..100), sharpness (0..100), clarity (-50..100),
    // denoise (0..100), vignette (0..100), fade (0..100), sepia (0..100), hueShift (-180..180),
    // grain (0..100), grayscale (bool), aspectRatio ("original"|"1:1"|"4:5"|"9:16"|"16:9"|"21:9"),
    // rotation (0|90|180|270), flipH (bool), flipV (bool), watermarkText (string),
    // resolution ("original"|"2k"|"4k"|"8k"|"16k"), speed (0.25..3.0), mute (bool)
  }
}
Media type: ${isVideo ? "VIDEO" : "PHOTO"}.
Current edits: ${jsonEncode(current.toMap(aiMode: mode))}
''';

  static Future<AiEditResponse> processPrompt({
    required String prompt,
    required AppSettings settings,
    required EditParams currentParams,
    required MediaAsset? media,
  }) async {
    final trimmed = prompt.trim();
    if (trimmed.isEmpty) {
      return AiEditResponse(
        reply: 'Tell me what photo or video edit you want! Example: "8K cinematic warm glow" or "slow mo 0.5x + moody look".',
        editPatch: const {},
        providerUsed: 'Local AI',
        changedLabels: const [],
      );
    }

    // Allow users to paste raw JSON recipes directly from ChatGPT / Gemini Free web!
    final pasted = _tryExtractJsonObject(trimmed);
    if (pasted != null && (pasted.containsKey('edits') || pasted.containsKey('contrast') || pasted.containsKey('sharpness'))) {
      final edits = (pasted['edits'] is Map<String, dynamic>)
          ? (pasted['edits'] as Map<String, dynamic>)
          : pasted;
      return _buildResponseFromPatch(
        reply: pasted['reply'] as String? ?? 'Applied your pasted AI edit recipe cleanly!',
        patch: edits,
        resetFirst: pasted['resetFirst'] == true,
        providerUsed: 'Recipe JSON',
      );
    }

    final isVideo = media?.isVideo ?? false;
    String? visionB64;
    final willTryCloud = settings.aiProvider != AiProvider.local;
    if (willTryCloud && media != null) {
      visionB64 = await NativeBridge.getVisionThumbnailBase64(media.path, media.isVideo);
    }

    // Build provider chain based on user preference (always free-first & resilient!)
    final chain = switch (settings.aiProvider) {
      AiProvider.local => <AiProvider>[AiProvider.local],
      AiProvider.gemini => <AiProvider>[AiProvider.gemini, AiProvider.local],
      AiProvider.chatgpt => <AiProvider>[AiProvider.chatgpt, AiProvider.local],
      AiProvider.openrouter => <AiProvider>[AiProvider.openrouter, AiProvider.local],
      AiProvider.groq => <AiProvider>[AiProvider.groq, AiProvider.local],
      AiProvider.community => <AiProvider>[AiProvider.community, AiProvider.local],
      AiProvider.auto => <AiProvider>[
          if (settings.geminiApiKey.trim().isNotEmpty) AiProvider.gemini,
          if (settings.openRouterApiKey.trim().isNotEmpty) AiProvider.openrouter,
          if (settings.groqApiKey.trim().isNotEmpty) AiProvider.groq,
          if (settings.openAiApiKey.trim().isNotEmpty) AiProvider.chatgpt,
          AiProvider.local,
        ],
    };

    String? lastError;
    for (final provider in chain) {
      try {
        switch (provider) {
          case AiProvider.gemini:
            if (settings.geminiApiKey.trim().isEmpty) {
              lastError = 'Add your free Gemini key in Settings (aistudio.google.com).';
              continue;
            }
            return await _callGemini(
              prompt: trimmed,
              apiKey: settings.geminiApiKey.trim(),
              mode: settings.aiMode,
              isVideo: isVideo,
              current: currentParams,
              imageB64: visionB64,
            );
          case AiProvider.chatgpt:
            if (settings.openAiApiKey.trim().isEmpty) {
              lastError = 'Add your OpenAI API key in Settings (or tap Ask ChatGPT Free).';
              continue;
            }
            return await _callOpenAiCompatible(
              url: 'https://api.openai.com/v1/chat/completions',
              apiKey: settings.openAiApiKey.trim(),
              model: settings.aiMode.openaiModel,
              fallbackModel: 'gpt-4o-mini',
              providerName: 'ChatGPT (${settings.aiMode.label})',
              prompt: trimmed,
              mode: settings.aiMode,
              isVideo: isVideo,
              current: currentParams,
              imageB64: visionB64,
            );
          case AiProvider.openrouter:
            if (settings.openRouterApiKey.trim().isEmpty) {
              lastError = 'Add your free OpenRouter key in Settings.';
              continue;
            }
            return await _callOpenAiCompatible(
              url: 'https://openrouter.ai/api/v1/chat/completions',
              apiKey: settings.openRouterApiKey.trim(),
              model: settings.aiMode.openRouterModel,
              fallbackModel: 'google/gemma-3-27b-it:free',
              providerName: 'OpenRouter Free',
              prompt: trimmed,
              mode: settings.aiMode,
              isVideo: isVideo,
              current: currentParams,
              imageB64: visionB64,
              extraHeaders: const {
                'HTTP-Referer': 'https://github.com/Deep373-hay/Ai-Enhancer',
                'X-Title': 'Ai Enhancer',
              },
            );
          case AiProvider.groq:
            if (settings.groqApiKey.trim().isEmpty) {
              lastError = 'Add your free Groq key in Settings.';
              continue;
            }
            return await _callOpenAiCompatible(
              url: 'https://api.groq.com/openai/v1/chat/completions',
              apiKey: settings.groqApiKey.trim(),
              model: settings.aiMode.groqModel,
              fallbackModel: 'llama-3.1-8b-instant',
              providerName: 'Groq Free Fast',
              prompt: trimmed,
              mode: settings.aiMode,
              isVideo: isVideo,
              current: currentParams,
              imageB64: null,
            );
          case AiProvider.community:
            return await _callCommunityPollinations(
              prompt: trimmed,
              mode: settings.aiMode,
              isVideo: isVideo,
              current: currentParams,
            );
          case AiProvider.local:
          case AiProvider.auto:
            final local = _runLocalEditingAi(trimmed, settings.aiMode, isVideo, currentParams);
            return AiEditResponse(
              reply: lastError != null ? '${local.reply}\n\n(Used Local Free AI — $lastError)' : local.reply,
              editPatch: local.editPatch,
              resetFirst: local.resetFirst,
              providerUsed: 'Local Free • ${settings.aiMode.label}',
              changedLabels: local.changedLabels,
              errorNote: lastError,
            );
        }
      } catch (e) {
        lastError = e.toString().replaceFirst('Exception: ', '');
      }
    }

    final fallback = _runLocalEditingAi(trimmed, settings.aiMode, isVideo, currentParams);
    return AiEditResponse(
      reply: fallback.reply,
      editPatch: fallback.editPatch,
      resetFirst: fallback.resetFirst,
      providerUsed: 'Local Free • ${settings.aiMode.label}',
      changedLabels: fallback.changedLabels,
      errorNote: lastError,
    );
  }

  static Future<AiEditResponse> _callGemini({
    required String prompt,
    required String apiKey,
    required AiMode mode,
    required bool isVideo,
    required EditParams current,
    String? imageB64,
  }) async {
    final models = [mode.geminiModel, if (mode.geminiModel != 'gemini-2.5-flash') 'gemini-2.5-flash'];
    Object? lastErr;
    for (final model in models) {
      try {
        final uri = Uri.parse(
          'https://generativelanguage.googleapis.com/v1beta/models/$model:generateContent?key=$apiKey',
        );
        final parts = <Map<String, dynamic>>[
          {'text': prompt},
          if (imageB64 != null)
            {
              'inline_data': {'mime_type': 'image/jpeg', 'data': imageB64}
            },
        ];
        final body = {
          'system_instruction': {
            'parts': [
              {'text': _systemPrompt(mode, isVideo, current)}
            ]
          },
          'contents': [
            {'role': 'user', 'parts': parts}
          ],
          'generationConfig': {
            'temperature': mode == AiMode.neon ? 0.25 : 0.4,
            'responseMimeType': 'application/json',
          }
        };
        final raw = await _postJson(uri, body, const {});
        final data = jsonDecode(raw) as Map<String, dynamic>;
        final candidates = data['candidates'] as List<dynamic>?;
        final text = candidates?.firstOrNull?['content']?['parts']?.firstOrNull?['text'] as String?;
        if (text == null || text.isEmpty) throw Exception('Empty Gemini response');
        return _parseCloudJson(text, 'Gemini ${mode.label}');
      } catch (e) {
        lastErr = e;
      }
    }
    throw Exception('Gemini error: $lastErr');
  }

  static Future<AiEditResponse> _callOpenAiCompatible({
    required String url,
    required String apiKey,
    required String model,
    required String fallbackModel,
    required String providerName,
    required String prompt,
    required AiMode mode,
    required bool isVideo,
    required EditParams current,
    String? imageB64,
    Map<String, String> extraHeaders = const {},
  }) async {
    final models = [model, if (fallbackModel != model) fallbackModel];
    Object? lastErr;
    for (final m in models) {
      try {
        final uri = Uri.parse(url);
        final userContent = imageB64 != null
            ? [
                {'type': 'text', 'text': prompt},
                {
                  'type': 'image_url',
                  'image_url': {'url': 'data:image/jpeg;base64,$imageB64'}
                }
              ]
            : prompt;

        final body = {
          'model': m,
          'temperature': mode == AiMode.neon ? 0.2 : 0.4,
          'messages': [
            {'role': 'system', 'content': _systemPrompt(mode, isVideo, current)},
            {'role': 'user', 'content': userContent},
          ],
        };
        final headers = {
          'Authorization': 'Bearer $apiKey',
          ...extraHeaders,
        };
        final raw = await _postJson(uri, body, headers);
        final data = jsonDecode(raw) as Map<String, dynamic>;
        final text = data['choices']?.firstOrNull?['message']?['content'] as String?;
        if (text == null || text.isEmpty) throw Exception('Empty AI reply');
        return _parseCloudJson(text, providerName);
      } catch (e) {
        lastErr = e;
      }
    }
    throw Exception('$providerName error: $lastErr');
  }

  static Future<AiEditResponse> _callCommunityPollinations({
    required String prompt,
    required AiMode mode,
    required bool isVideo,
    required EditParams current,
  }) async {
    final uri = Uri.parse('https://text.pollinations.ai/openai');
    final body = {
      'model': 'openai',
      'messages': [
        {'role': 'system', 'content': _systemPrompt(mode, isVideo, current)},
        {'role': 'user', 'content': prompt},
      ],
    };
    final raw = await _postJson(uri, body, const {}, timeoutSec: 12);
    final data = jsonDecode(raw) as Map<String, dynamic>;
    final text = data['choices']?.firstOrNull?['message']?['content'] as String?;
    if (text == null || text.isEmpty) throw Exception('Free cloud returned empty');
    return _parseCloudJson(text, 'Free Cloud AI');
  }

  static Future<String> _postJson(
    Uri uri,
    Map<String, dynamic> body,
    Map<String, String> headers, {
    int timeoutSec = 22,
  }) async {
    final client = HttpClient()..connectionTimeout = Duration(seconds: timeoutSec);
    try {
      final req = await client.postUrl(uri).timeout(Duration(seconds: timeoutSec));
      req.headers.set('Content-Type', 'application/json');
      headers.forEach((k, v) => req.headers.set(k, v));
      req.add(utf8.encode(jsonEncode(body)));
      final resp = await req.close().timeout(Duration(seconds: timeoutSec));
      final text = await resp.transform(utf8.decoder).join().timeout(Duration(seconds: timeoutSec));
      if (resp.statusCode < 200 || resp.statusCode >= 300) {
        throw Exception('HTTP ${resp.statusCode}: ${text.length > 140 ? text.substring(0, 140) : text}');
      }
      return text;
    } finally {
      client.close(force: true);
    }
  }

  static AiEditResponse _parseCloudJson(String text, String providerUsed) {
    final obj = _tryExtractJsonObject(text);
    if (obj == null) {
      return AiEditResponse(
        reply: text.trim(),
        editPatch: const {},
        providerUsed: providerUsed,
        changedLabels: const [],
      );
    }
    final edits = obj['edits'] is Map ? Map<String, dynamic>.from(obj['edits'] as Map) : <String, dynamic>{};
    return _buildResponseFromPatch(
      reply: obj['reply'] as String? ?? 'Edits applied!',
      patch: edits,
      resetFirst: obj['resetFirst'] == true,
      providerUsed: providerUsed,
    );
  }

  static Map<String, dynamic>? _tryExtractJsonObject(String raw) {
    var clean = raw.trim();
    clean = clean.replaceAll(RegExp(r'^```(?:json)?\s*', multiLine: true), '');
    clean = clean.replaceAll(RegExp(r'\s*```$', multiLine: true), '');
    final start = clean.indexOf('{');
    final end = clean.lastIndexOf('}');
    if (start < 0 || end <= start) return null;
    try {
      final decoded = jsonDecode(clean.substring(start, end + 1));
      if (decoded is Map) return Map<String, dynamic>.from(decoded);
    } catch (_) {}
    return null;
  }

  static AiEditResponse _buildResponseFromPatch({
    required String reply,
    required Map<String, dynamic> patch,
    required bool resetFirst,
    required String providerUsed,
  }) {
    final labels = <String>[];
    for (final entry in patch.entries) {
      final k = entry.key;
      final v = entry.value;
      if (v is num) {
        final s = v >= 0 ? '+${v.round()}' : '${v.round()}';
        labels.add(k == 'speed' ? '${v.toStringAsFixed(2)}× Speed' : '$k $s');
      } else if (v is bool) {
        if (k == 'grayscale') labels.add(v ? 'B&W On' : 'Color');
        if (k == 'mute') labels.add(v ? 'Muted' : 'Audio On');
        if (k == 'flipH') labels.add(v ? 'Mirrored' : 'Normal');
      } else if (v is String && v.isNotEmpty) {
        labels.add(k == 'resolution' ? '${v.toUpperCase()} Ready' : '$k: $v');
      }
    }
    return AiEditResponse(
      reply: reply,
      editPatch: patch,
      resetFirst: resetFirst,
      providerUsed: providerUsed,
      changedLabels: labels.take(8).toList(),
    );
  }

  /// Powerful 100% free & offline editing AI understanding English, Bengali & Banglish.
  static AiEditResponse _runLocalEditingAi(
    String raw,
    AiMode mode,
    bool isVideo,
    EditParams cur,
  ) {
    final q = raw.toLowerCase();
    final patch = <String, dynamic>{};
    final notes = <String>[];
    bool resetFirst = false;

    final boost = switch (mode) {
      AiMode.neon => 0.88,
      AiMode.argon => 1.0,
      AiMode.helium => 1.18,
    };

    bool has(List<String> words) => words.any(q.contains);

    // Non-editing friendly guardrail
    if (has(['who is prime minister', 'math homework', 'write essay', 'python code', 'recipe for', 'weather today', 'joke bolo']) &&
        !has(['photo', 'video', 'edit', '8k', '16k', 'filter', 'color', 'bright', 'dark', 'crop'])) {
      return AiEditResponse(
        reply:
            'I am Ai Enhancer — built exclusively for Photo & Video Editing (up to 8K & 16K). Select a photo or video and describe the look you want (for example: "8K cinematic sunset", "HDR pop", "B&W moody", or "slow mo 0.5x").',
        editPatch: const {},
        providerUsed: 'Local Free • ${mode.label}',
        changedLabels: const [],
      );
    }

    if (has(['reset', 'clear edit', 'original', 'normal koro', 'undo all', 'রিসেট', 'আগের মতো'])) {
      return _buildResponseFromPatch(
        reply: 'All edits have been reset to the original look. Ready for your next 8K/16K edit.',
        patch: const {'resolution': 'original'},
        resetFirst: true,
        providerUsed: 'Local Free • ${mode.label}',
      );
    }

    // Resolution presets — pure super-resolution with ZERO color change!
    if (has(['16k', '16 k', 'ultra master', 'max quality'])) {
      patch['resolution'] = '16k';
      patch['colorLock'] = true;
      patch['sharpness'] = (56 * boost).round().clamp(0, 100);
      patch['denoise'] = (28 * boost).round().clamp(0, 100);
      notes.add('16K pure resolution upscale armed (original colors locked)');
    } else if (has(['8k', '8 k'])) {
      patch['resolution'] = '8k';
      patch['colorLock'] = true;
      patch['sharpness'] = (48 * boost).round().clamp(0, 100);
      patch['denoise'] = (24 * boost).round().clamp(0, 100);
      notes.add('8K pure resolution upscale armed (original colors locked)');
    } else if (has(['4x', '4 x', 'super hd', 'enhance', 'quality bar', 'upscale', 'hd koro', 'কোয়ালিটি'])) {
      patch['resolution'] = '4x';
      patch['colorLock'] = true;
      patch['sharpness'] = (48 * boost).round().clamp(0, 100);
      patch['denoise'] = (28 * boost).round().clamp(0, 100);
      notes.add('Real-ESRGAN 4× pure upscale armed (original colors locked)');
    } else if (has(['2x', '2 x'])) {
      patch['resolution'] = '2x';
      patch['colorLock'] = true;
      patch['sharpness'] = (36 * boost).round().clamp(0, 100);
      patch['denoise'] = (18 * boost).round().clamp(0, 100);
      notes.add('Real-ESRGAN 2× pure upscale armed (original colors locked)');
    } else if (has(['4k', '4 k'])) {
      patch['resolution'] = '4k';
      patch['colorLock'] = true;
      notes.add('4K crisp resolution selected (original colors locked)');
    } else if (has(['2k', '2 k'])) {
      patch['resolution'] = '2k';
      patch['colorLock'] = true;
      notes.add('2K fast resolution selected (original colors locked)');
    }

    // Creative Looks / Presets
    if (has(['cinematic', 'movie', 'film', 'hollywood', 'সিনেমাটিক'])) {
      resetFirst = false;
      patch.addAll({
        'contrast': (26 * boost).round(),
        'saturation': -8,
        'vibrance': 18,
        'warmth': 16,
        'tint': -8,
        'highlights': -18,
        'shadows': -10,
        'vignette': 28,
        'fade': 10,
        'clarity': (28 * boost).round(),
        'grain': 12,
      });
      notes.add('Teal-amber cinematic film grade applied');
    }
    if (has(['golden hour', 'sunset', 'warm glow', 'gold', 'সোনালি'])) {
      patch.addAll({
        'warmth': 46,
        'exposure': 10,
        'brightness': 6,
        'vibrance': 28,
        'highlights': -12,
        'shadows': 16,
        'contrast': 14,
        'vignette': 16,
      });
      notes.add('Golden hour warm glow crafted');
    }
    if (has(['cyberpunk', 'neon', 'futuristic', 'sci-fi', 'rainbow', 'নিয়ন'])) {
      patch.addAll({
        'contrast': 30,
        'saturation': 34,
        'vibrance': 38,
        'warmth': -26,
        'tint': 36,
        'clarity': 36,
        'sharpness': 48,
        'vignette': 24,
        'hueShift': 10,
      });
      notes.add('Cyberpunk neon magenta-cyan grade applied');
    }
    if (has(['black and white', 'b&w', 'bw', 'monochrome', 'sada kalo', 'সাদা কালো', 'noir'])) {
      patch.addAll({
        'grayscale': true,
        'contrast': 34,
        'clarity': 34,
        'vignette': 30,
        'grain': 18,
        'highlights': -10,
        'shadows': -8,
      });
      notes.add('High-contrast monochrome noir look');
    }
    if (has(['color', 'rongin', 'colour', 'রঙিন']) && has(['restore', 'fire', 'back', 'add'])) {
      patch['grayscale'] = false;
      patch['vibrance'] = 24;
      notes.add('Color restored');
    }
    if (has(['hdr', 'pop', 'vibrant', 'punch', 'crisp', 'vivid', 'রং বাড়া'])) {
      patch.addAll({
        'contrast': 22,
        'clarity': 44,
        'vibrance': 34,
        'saturation': 18,
        'highlights': -24,
        'shadows': 28,
        'sharpness': 50,
      });
      notes.add('HDR dynamic pop & micro-contrast boosted');
    }
    if (has(['vintage', 'retro', '90s', 'analog', 'kodak', 'ভিন্টেজ'])) {
      patch.addAll({
        'sepia': 28,
        'fade': 32,
        'warmth': 24,
        'contrast': -6,
        'grain': 34,
        'vignette': 26,
      });
      notes.add('Vintage analog film fade & grain');
    }
    if (has(['moody', 'dark', 'dramatic', 'deep', 'aesthetic', 'ডার্ক'])) {
      patch.addAll({
        'exposure': -16,
        'contrast': 28,
        'saturation': -16,
        'highlights': -20,
        'shadows': -18,
        'vignette': 38,
        'clarity': 24,
      });
      notes.add('Moody dramatic dark tone');
    }
    if (has(['portrait', 'skin', 'face', 'beauty', 'selfie', 'glow', 'ফেস', 'পোর্ট্রেট'])) {
      patch.addAll({
        'denoise': 44,
        'brightness': 10,
        'shadows': 20,
        'warmth': 12,
        'vibrance': 18,
        'sharpness': 28,
        'clarity': 8,
        'vignette': 14,
      });
      notes.add('Soft portrait skin smoothing & glow');
    }

    // Fine-grained direct commands (English / Banglish / Bengali)
    if (has(['bright', 'alo', 'light', 'উজ্জ্বল', 'আলো'])) {
      final down = has(['less', 'reduce', 'kom', 'কমা', 'low']);
      patch['brightness'] = (cur.brightness + (down ? -18 : 20)).clamp(-100, 100);
      patch['exposure'] = (cur.exposure + (down ? -12 : 12)).clamp(-100, 100);
      notes.add(down ? 'Reduced brightness' : 'Boosted brightness');
    }
    if (has(['contrast', 'কন্ট্রাস্ট'])) {
      final down = has(['less', 'kom', 'soft', 'low', 'কমা']);
      patch['contrast'] = (cur.contrast + (down ? -18 : 22)).clamp(-100, 100);
    }
    if (has(['sharp', 'clear', 'detail', 'ফোকাস', 'শার্প', 'স্পষ্ট'])) {
      patch['sharpness'] = (cur.sharpness + 30 * boost).clamp(0, 100);
      patch['clarity'] = (cur.clarity + 20 * boost).clamp(-50, 100);
      notes.add('Boosted edge sharpness & micro-detail');
    }
    if (has(['denoise', 'noise', 'clean', 'smooth', 'নয়েজ'])) {
      patch['denoise'] = (cur.denoise + 36).clamp(0, 100);
      notes.add('Noise reduction increased');
    }
    if (has(['warm', 'yellow', 'গরম', 'উষ্ণ'])) {
      patch['warmth'] = (cur.warmth + 24).clamp(-100, 100);
    }
    if (has(['cool', 'cold', 'blue', 'ice', 'ঠান্ডা', 'নীল'])) {
      patch['warmth'] = (cur.warmth - 28).clamp(-100, 100);
    }
    if (has(['vignette', 'corner shadow', 'border dark'])) {
      patch['vignette'] = (cur.vignette + 32).clamp(0, 100);
    }
    if (has(['fade', 'matte', 'pastel'])) {
      patch['fade'] = (cur.fade + 28).clamp(0, 100);
    }
    if (has(['grain', 'film grain'])) {
      patch['grain'] = (cur.grain + 26).clamp(0, 100);
    }
    if (has(['sepia', 'brown'])) {
      patch['sepia'] = 58;
    }

    // Geometry
    if (has(['9:16', 'reel', 'shorts', 'tiktok', 'story', 'vertical', 'রিল'])) {
      patch['aspectRatio'] = '9:16';
      notes.add('Cropped to 9:16 Reels/Shorts');
    } else if (has(['16:9', 'youtube', 'landscape', 'wide', 'ইউটিউব'])) {
      patch['aspectRatio'] = '16:9';
      notes.add('Cropped to 16:9 YouTube widescreen');
    } else if (has(['1:1', 'square', 'insta dp', 'profile'])) {
      patch['aspectRatio'] = '1:1';
      notes.add('Cropped to 1:1 square');
    } else if (has(['4:5', 'instagram', 'insta post', 'feed'])) {
      patch['aspectRatio'] = '4:5';
      notes.add('Cropped to 4:5 Instagram portrait');
    } else if (has(['21:9', 'anamorphic', 'ultrawide'])) {
      patch['aspectRatio'] = '21:9';
      notes.add('Cropped to 21:9 cinema frame');
    }
    if (has(['rotate', 'ghura', 'ঘোরা'])) {
      patch['rotation'] = (cur.rotation + 90) % 360;
      notes.add('Rotated 90° clockwise');
    }
    if (has(['flip', 'mirror', 'ulta'])) {
      patch['flipH'] = !cur.flipH;
      notes.add('Toggled horizontal mirror');
    }

    // Watermark detection: "watermark Deep" / "text Kolkata"
    final wmMatch = RegExp(r'(?:watermark|text|write|likho|নাম)\s+["\x27]?([^"\x27,]{1,28})["\x27]?', caseSensitive: false).firstMatch(raw);
    if (wmMatch != null) {
      final t = wmMatch.group(1)?.trim() ?? '';
      if (t.isNotEmpty) {
        patch['watermarkText'] = t;
        notes.add('Added watermark "$t"');
      }
    }

    // Video commands
    if (has(['slow mo', 'slowmo', 'slow-mo', 'slow', 'স্লো'])) {
      final numM = RegExp(r'(0\.\d+)\s*x?').firstMatch(q);
      patch['speed'] = numM != null ? double.parse(numM.group(1)!).clamp(0.25, 0.9) : 0.5;
      notes.add('Video speed set to ${patch['speed']}× slow-mo');
    } else if (has(['fast', 'timelapse', 'speed up', '2x', '1.5x', '3x', 'ফাস্ট'])) {
      final numM = RegExp(r'([1-3](?:\.\d+)?)\s*x').firstMatch(q);
      patch['speed'] = numM != null ? double.parse(numM.group(1)!).clamp(1.1, 3.0) : 2.0;
      notes.add('Video speed set to ${patch['speed']}×');
    } else if (has(['normal speed', '1x'])) {
      patch['speed'] = 1.0;
    }
    if (has(['mute', 'no audio', 'silent', 'sound off', 'মিউট', 'সাউন্ড বন্ধ'])) {
      patch['mute'] = true;
      notes.add('Audio muted for export');
    } else if (has(['unmute', 'audio on', 'sound on'])) {
      patch['mute'] = false;
      notes.add('Audio enabled');
    }

    // Fallback smart auto-enhance if user wrote a general edit request
    if (patch.isEmpty) {
      patch.addAll({
        'exposure': 6,
        'contrast': (16 * boost).round(),
        'vibrance': (20 * boost).round(),
        'clarity': (22 * boost).round(),
        'sharpness': (34 * boost).round(),
        'denoise': (18 * boost).round(),
        'resolution': isVideo ? '4k' : (mode == AiMode.helium ? '16k' : '8k'),
      });
      notes.add('Applied smart ${mode.label} AI polish');
    }

    final summary = notes.isEmpty
        ? 'Applied your ${mode.label} adjustments cleanly!'
        : '${notes.join(' · ')}. Ready to preview or export!';

    return _buildResponseFromPatch(
      reply: summary,
      patch: patch,
      resetFirst: resetFirst,
      providerUsed: 'Local Free • ${mode.label}',
    );
  }
}
