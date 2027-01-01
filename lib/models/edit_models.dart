import 'dart:math' as math;
import 'package:material_ui/material_ui.dart';

enum AiMode {
  neon,
  argon,
  helium;

  String get label => switch (this) {
        AiMode.neon => 'Neon',
        AiMode.argon => 'Argon',
        AiMode.helium => 'Helium',
      };

  String get tagline => switch (this) {
        AiMode.neon => 'Fast AI',
        AiMode.argon => 'Balanced Pro',
        AiMode.helium => 'Ultra 8K/16K',
      };

  String get description => switch (this) {
        AiMode.neon =>
          'Instant edits, Reels/Shorts pop & ultra-low latency bilinear export.',
        AiMode.argon =>
          'Smart HDR tone curve, Catmull-Rom clarity & balanced color science.',
        AiMode.helium =>
          'Dual-pass bilateral denoise, micro-contrast & 16K streaming master.',
      };

  String get geminiModel => switch (this) {
        AiMode.neon => 'gemini-2.5-flash',
        AiMode.argon => 'gemini-2.5-flash',
        AiMode.helium => 'gemini-2.5-pro',
      };

  String get openaiModel => switch (this) {
        AiMode.neon => 'gpt-4o-mini',
        AiMode.argon => 'gpt-4o-mini',
        AiMode.helium => 'gpt-4o',
      };

  String get openRouterModel => switch (this) {
        AiMode.neon => 'google/gemma-3-27b-it:free',
        AiMode.argon => 'meta-llama/llama-3.2-11b-vision-instruct:free',
        AiMode.helium => 'deepseek/deepseek-chat-v3-0324:free',
      };

  String get groqModel => switch (this) {
        AiMode.neon => 'llama-3.1-8b-instant',
        AiMode.argon => 'llama-3.3-70b-versatile',
        AiMode.helium => 'llama-3.3-70b-versatile',
      };

  List<Color> get glowColors => switch (this) {
        AiMode.neon => const [Color(0xFF00F5D4), Color(0xFF38BDF8)],
        AiMode.argon => const [Color(0xFF3B82F6), Color(0xFF818CF8), Color(0xFF2DD4BF)],
        AiMode.helium => const [
            Color(0xFFFB7185),
            Color(0xFFFBBF24),
            Color(0xFF34D399),
            Color(0xFF38BDF8),
            Color(0xFFA78BFA),
          ],
      };

  Color get primaryAccent => glowColors.first;

  String get kernelName => switch (this) {
        AiMode.neon => 'Fast Bilinear + 1x Unsharp',
        AiMode.argon => 'Catmull-Rom 4×4 + Clarity + Denoise',
        AiMode.helium => 'Catmull-Rom 4×4 + 2x Bilateral + Micro-Sharp',
      };

  static AiMode fromName(String? raw) => switch (raw?.toLowerCase()) {
        'neon' => AiMode.neon,
        'helium' => AiMode.helium,
        _ => AiMode.argon,
      };
}

enum AiProvider {
  auto,
  local,
  gemini,
  chatgpt,
  openrouter,
  groq,
  community;

  String get label => switch (this) {
        AiProvider.auto => 'Auto (Free First)',
        AiProvider.local => 'Local AI (Offline Free)',
        AiProvider.gemini => 'Gemini Free API',
        AiProvider.chatgpt => 'ChatGPT API',
        AiProvider.openrouter => 'OpenRouter Free',
        AiProvider.groq => 'Groq Fast Free',
        AiProvider.community => 'Cloud Free (No Key)',
      };

  String get shortLabel => switch (this) {
        AiProvider.auto => 'Auto Free',
        AiProvider.local => 'Local AI',
        AiProvider.gemini => 'Gemini',
        AiProvider.chatgpt => 'ChatGPT',
        AiProvider.openrouter => 'OpenRouter',
        AiProvider.groq => 'Groq',
        AiProvider.community => 'Free Cloud',
      };

  String get badge => switch (this) {
        AiProvider.auto => 'SMART FREE',
        AiProvider.local => 'OFFLINE FREE',
        AiProvider.gemini => 'FREE TIER',
        AiProvider.chatgpt => 'API KEY',
        AiProvider.openrouter => 'FREE MODELS',
        AiProvider.groq => 'FREE FAST',
        AiProvider.community => 'NO KEY',
      };

  static AiProvider fromName(String? raw) => switch (raw?.toLowerCase()) {
        'local' => AiProvider.local,
        'gemini' => AiProvider.gemini,
        'chatgpt' => AiProvider.chatgpt,
        'openrouter' => AiProvider.openrouter,
        'groq' => AiProvider.groq,
        'community' => AiProvider.community,
        _ => AiProvider.auto,
      };
}

enum ResolutionPreset {
  original,
  x2,
  x4,
  r2k,
  r4k,
  r8k,
  r16k;

  String get key => switch (this) {
        ResolutionPreset.original => 'original',
        ResolutionPreset.x2 => '2x',
        ResolutionPreset.x4 => '4x',
        ResolutionPreset.r2k => '2k',
        ResolutionPreset.r4k => '4k',
        ResolutionPreset.r8k => '8k',
        ResolutionPreset.r16k => '16k',
      };

  String get label => switch (this) {
        ResolutionPreset.original => 'Orig',
        ResolutionPreset.x2 => '2×',
        ResolutionPreset.x4 => '4×',
        ResolutionPreset.r2k => '2K',
        ResolutionPreset.r4k => '4K',
        ResolutionPreset.r8k => '8K',
        ResolutionPreset.r16k => '16K',
      };

  String get dimsHint => switch (this) {
        ResolutionPreset.original => 'Native',
        ResolutionPreset.x2 => '2× Res',
        ResolutionPreset.x4 => '4× Res',
        ResolutionPreset.r2k => '2560px',
        ResolutionPreset.r4k => '3840px',
        ResolutionPreset.r8k => '7680px',
        ResolutionPreset.r16k => '15360px',
      };

  int? get longEdge => switch (this) {
        ResolutionPreset.original => null,
        ResolutionPreset.x2 => null,
        ResolutionPreset.x4 => null,
        ResolutionPreset.r2k => 2560,
        ResolutionPreset.r4k => 3840,
        ResolutionPreset.r8k => 7680,
        ResolutionPreset.r16k => 15360,
      };

  int? get scaleFactor => switch (this) {
        ResolutionPreset.x2 => 2,
        ResolutionPreset.x4 => 4,
        _ => null,
      };

  static ResolutionPreset fromKey(String? k) => switch (k?.toLowerCase()) {
        '2x' => ResolutionPreset.x2,
        '4x' => ResolutionPreset.x4,
        '2k' => ResolutionPreset.r2k,
        '4k' => ResolutionPreset.r4k,
        '8k' => ResolutionPreset.r8k,
        '16k' => ResolutionPreset.r16k,
        _ => ResolutionPreset.original,
      };
}

class MediaAsset {
  final String path;
  final String name;
  final String mimeType;
  final bool isVideo;
  final int width;
  final int height;
  final int durationMs;
  final int fileSize;
  final bool isDemo;

  const MediaAsset({
    required this.path,
    required this.name,
    required this.mimeType,
    required this.isVideo,
    required this.width,
    required this.height,
    this.durationMs = 0,
    this.fileSize = 0,
    this.isDemo = false,
  });

  factory MediaAsset.fromMap(Map<dynamic, dynamic> map, {bool isDemo = false}) {
    return MediaAsset(
      path: map['path'] as String? ?? '',
      name: map['name'] as String? ?? 'media',
      mimeType: map['mimeType'] as String? ?? 'image/jpeg',
      isVideo: map['isVideo'] as bool? ?? false,
      width: (map['width'] as num?)?.toInt() ?? 0,
      height: (map['height'] as num?)?.toInt() ?? 0,
      durationMs: (map['durationMs'] as num?)?.toInt() ?? 0,
      fileSize: (map['fileSize'] as num?)?.toInt() ?? 0,
      isDemo: isDemo,
    );
  }

  String get resolutionTag => width > 0 && height > 0 ? '$width×$height' : (isVideo ? 'Video' : 'Photo');

  String get sizeLabel {
    if (fileSize <= 0) return '';
    if (fileSize >= 1024 * 1024) {
      return '${(fileSize / (1024 * 1024)).toStringAsFixed(1)} MB';
    }
    return '${(fileSize / 1024).round()} KB';
  }
}

class EditParams {
  final double exposure; // -100..100
  final double brightness; // -100..100
  final double contrast; // -100..100
  final double saturation; // -100..100
  final double vibrance; // -100..100
  final double warmth; // -100..100
  final double tint; // -100..100
  final double highlights; // -100..100
  final double shadows; // -100..100
  final double sharpness; // 0..100 (GPU fallback only when colorLock is on)
  final double clarity; // -50..100
  final double denoise; // 0..100
  final double vignette; // 0..100
  final double fade; // 0..100
  final double sepia; // 0..100
  final double hueShift; // -180..180
  final double grain; // 0..100
  final bool grayscale;
  final bool colorLock; // True = ZERO color/brightness/contrast/saturation modification!
  final String aspectRatio; // original, 1:1, 4:5, 9:16, 16:9, 21:9
  final int rotation; // 0, 90, 180, 270
  final bool flipH;
  final bool flipV;
  final String watermarkText;
  final ResolutionPreset resolution;
  final double speed; // 0.25..3.0
  final bool mute;
  final int trimStartMs;
  final int trimEndMs;

  const EditParams({
    this.exposure = 0,
    this.brightness = 0,
    this.contrast = 0,
    this.saturation = 0,
    this.vibrance = 0,
    this.warmth = 0,
    this.tint = 0,
    this.highlights = 0,
    this.shadows = 0,
    this.sharpness = 0,
    this.clarity = 0,
    this.denoise = 0,
    this.vignette = 0,
    this.fade = 0,
    this.sepia = 0,
    this.hueShift = 0,
    this.grain = 0,
    this.grayscale = false,
    this.colorLock = false,
    this.aspectRatio = 'original',
    this.rotation = 0,
    this.flipH = false,
    this.flipV = false,
    this.watermarkText = '',
    this.resolution = ResolutionPreset.x4,
    this.speed = 1.0,
    this.mute = false,
    this.trimStartMs = 0,
    this.trimEndMs = 0,
  });

  static const EditParams neutral = EditParams(resolution: ResolutionPreset.original, colorLock: true);

  /// Pure super-resolution preset: ZERO color, brightness, contrast, or saturation shift.
  static EditParams autoEnhance(AiMode mode, {ResolutionPreset? resolution}) {
    final target = resolution ??
        switch (mode) {
          AiMode.neon => ResolutionPreset.x2,
          AiMode.argon => ResolutionPreset.x4,
          AiMode.helium => ResolutionPreset.x4,
        };
    return switch (mode) {
      AiMode.neon => EditParams(sharpness: 36, denoise: 18, colorLock: true, resolution: target),
      AiMode.argon => EditParams(sharpness: 48, denoise: 28, colorLock: true, resolution: target),
      AiMode.helium => EditParams(sharpness: 60, denoise: 36, colorLock: true, resolution: target),
    };
  }

  EditParams copyWith({
    double? exposure,
    double? brightness,
    double? contrast,
    double? saturation,
    double? vibrance,
    double? warmth,
    double? tint,
    double? highlights,
    double? shadows,
    double? sharpness,
    double? clarity,
    double? denoise,
    double? vignette,
    double? fade,
    double? sepia,
    double? hueShift,
    double? grain,
    bool? grayscale,
    bool? colorLock,
    String? aspectRatio,
    int? rotation,
    bool? flipH,
    bool? flipV,
    String? watermarkText,
    ResolutionPreset? resolution,
    double? speed,
    bool? mute,
    int? trimStartMs,
    int? trimEndMs,
  }) {
    return EditParams(
      exposure: (exposure ?? this.exposure).clamp(-100, 100),
      brightness: (brightness ?? this.brightness).clamp(-100, 100),
      contrast: (contrast ?? this.contrast).clamp(-100, 100),
      saturation: (saturation ?? this.saturation).clamp(-100, 100),
      vibrance: (vibrance ?? this.vibrance).clamp(-100, 100),
      warmth: (warmth ?? this.warmth).clamp(-100, 100),
      tint: (tint ?? this.tint).clamp(-100, 100),
      highlights: (highlights ?? this.highlights).clamp(-100, 100),
      shadows: (shadows ?? this.shadows).clamp(-100, 100),
      sharpness: (sharpness ?? this.sharpness).clamp(0, 100),
      clarity: (clarity ?? this.clarity).clamp(-50, 100),
      denoise: (denoise ?? this.denoise).clamp(0, 100),
      vignette: (vignette ?? this.vignette).clamp(0, 100),
      fade: (fade ?? this.fade).clamp(0, 100),
      sepia: (sepia ?? this.sepia).clamp(0, 100),
      hueShift: (hueShift ?? this.hueShift).clamp(-180, 180),
      grain: (grain ?? this.grain).clamp(0, 100),
      grayscale: grayscale ?? this.grayscale,
      colorLock: colorLock ?? this.colorLock,
      aspectRatio: aspectRatio ?? this.aspectRatio,
      rotation: ((rotation ?? this.rotation) % 360 + 360) % 360,
      flipH: flipH ?? this.flipH,
      flipV: flipV ?? this.flipV,
      watermarkText: watermarkText ?? this.watermarkText,
      resolution: resolution ?? this.resolution,
      speed: (speed ?? this.speed).clamp(0.25, 3.0),
      mute: mute ?? this.mute,
      trimStartMs: math.max(0, trimStartMs ?? this.trimStartMs),
      trimEndMs: math.max(0, trimEndMs ?? this.trimEndMs),
    );
  }

  EditParams mergeJson(Map<String, dynamic> patch, {bool resetFirst = false}) {
    final base = resetFirst ? EditParams.neutral.copyWith(resolution: resolution) : this;
    double? d(String k) {
      final v = patch[k];
      return v is num ? v.toDouble() : null;
    }

    int? i(String k) {
      final v = patch[k];
      return v is num ? v.toInt() : null;
    }

    bool? b(String k) {
      final v = patch[k];
      return v is bool ? v : null;
    }

    String? s(String k) {
      final v = patch[k];
      return v is String ? v : null;
    }

    final changesAnyColor = const [
      'exposure',
      'brightness',
      'contrast',
      'saturation',
      'vibrance',
      'warmth',
      'tint',
      'highlights',
      'shadows',
      'clarity',
      'vignette',
      'fade',
      'sepia',
      'hueShift',
      'grain',
      'grayscale',
    ].any(patch.containsKey);

    return base.copyWith(
      exposure: d('exposure'),
      brightness: d('brightness'),
      contrast: d('contrast'),
      saturation: d('saturation'),
      vibrance: d('vibrance'),
      warmth: d('warmth'),
      tint: d('tint'),
      highlights: d('highlights'),
      shadows: d('shadows'),
      sharpness: d('sharpness'),
      clarity: d('clarity'),
      denoise: d('denoise'),
      vignette: d('vignette'),
      fade: d('fade'),
      sepia: d('sepia'),
      hueShift: d('hueShift'),
      grain: d('grain'),
      grayscale: b('grayscale'),
      colorLock: b('colorLock') ?? (changesAnyColor ? false : base.colorLock),
      aspectRatio: s('aspectRatio'),
      rotation: i('rotation'),
      flipH: b('flipH'),
      flipV: b('flipV'),
      watermarkText: s('watermarkText'),
      resolution: s('resolution') != null ? ResolutionPreset.fromKey(s('resolution')) : null,
      speed: d('speed'),
      mute: b('mute'),
      trimStartMs: i('trimStartMs'),
      trimEndMs: i('trimEndMs'),
    );
  }

  Map<String, dynamic> toMap({AiMode? aiMode}) => {
        if (aiMode != null) 'aiMode': aiMode.name,
        'exposure': exposure,
        'brightness': brightness,
        'contrast': contrast,
        'saturation': saturation,
        'vibrance': vibrance,
        'warmth': warmth,
        'tint': tint,
        'highlights': highlights,
        'shadows': shadows,
        'sharpness': sharpness,
        'clarity': clarity,
        'denoise': denoise,
        'vignette': vignette,
        'fade': fade,
        'sepia': sepia,
        'hueShift': hueShift,
        'grain': grain,
        'grayscale': grayscale,
        'colorLock': colorLock,
        'aspectRatio': aspectRatio,
        'rotation': rotation,
        'flipH': flipH,
        'flipV': flipV,
        'watermarkText': watermarkText,
        'resolution': resolution.key,
        'speed': speed,
        'mute': mute,
        'trimStartMs': trimStartMs,
        'trimEndMs': trimEndMs,
      };

  /// Computes a smooth real-time 4x5 RGBA ColorFilter matrix matching the native export pipeline.
  List<double> toColorMatrix() {
    final expMul = math.pow(2.0, (exposure / 100.0) * 1.4).toDouble();
    final brightOff = (brightness / 100.0) * 90.0;
    final hiShOff = ((shadows - highlights) / 100.0) * 14.0;
    final conMul = (1.0 + (contrast / 100.0) * 0.9).clamp(0.2, 2.2);
    final conOff = 127.5 * (1.0 - conMul);
    final sat = grayscale ? 0.0 : (1.0 + (saturation + vibrance * 0.45) / 100.0).clamp(0.0, 2.6);

    final warmR = (warmth / 100.0) * 38.0 + (tint / 100.0) * 10.0;
    final warmG = -(tint / 100.0) * 22.0;
    final warmB = -(warmth / 100.0) * 38.0 + (tint / 100.0) * 10.0;

    final fadeLift = (fade / 100.0) * 0.18;
    final fadeMul = 1.0 - fadeLift;
    final fadeOff = fadeLift * 255.0;

    // Base saturation matrix
    final invSat = 1.0 - sat;
    final lr = 0.299 * invSat;
    final lg = 0.587 * invSat;
    final lb = 0.114 * invSat;

    var m00 = (lr + sat) * conMul * expMul;
    var m01 = lg * conMul * expMul;
    var m02 = lb * conMul * expMul;
    var m10 = lr * conMul * expMul;
    var m11 = (lg + sat) * conMul * expMul;
    var m12 = lb * conMul * expMul;
    var m20 = lr * conMul * expMul;
    var m21 = lg * conMul * expMul;
    var m22 = (lb + sat) * conMul * expMul;

    // Sepia blend
    final sep = (sepia / 100.0).clamp(0.0, 1.0);
    if (sep > 0.01) {
      final inv = 1.0 - sep;
      m00 = m00 * inv + 0.393 * sep;
      m01 = m01 * inv + 0.769 * sep;
      m02 = m02 * inv + 0.189 * sep;
      m10 = m10 * inv + 0.349 * sep;
      m11 = m11 * inv + 0.686 * sep;
      m12 = m12 * inv + 0.168 * sep;
      m20 = m20 * inv + 0.272 * sep;
      m21 = m21 * inv + 0.534 * sep;
      m22 = m22 * inv + 0.131 * sep;
    }

    // Apply fade lift
    m00 *= fadeMul; m01 *= fadeMul; m02 *= fadeMul;
    m10 *= fadeMul; m11 *= fadeMul; m12 *= fadeMul;
    m20 *= fadeMul; m21 *= fadeMul; m22 *= fadeMul;

    final oR = (conOff + brightOff + hiShOff + warmR) * fadeMul + fadeOff;
    final oG = (conOff + brightOff + hiShOff + warmG) * fadeMul + fadeOff;
    final oB = (conOff + brightOff + hiShOff + warmB) * fadeMul + fadeOff;

    return <double>[
      m00, m01, m02, 0, oR,
      m10, m11, m12, 0, oG,
      m20, m21, m22, 0, oB,
      0, 0, 0, 1, 0,
    ];
  }

  List<String> describeActiveChips() {
    final chips = <String>[];
    String fmt(double v) => v >= 0 ? '+${v.round()}' : '${v.round()}';
    if (resolution != ResolutionPreset.original) chips.add('${resolution.label} Export');
    if (exposure.abs() >= 1) chips.add('Exp ${fmt(exposure)}');
    if (brightness.abs() >= 1) chips.add('Light ${fmt(brightness)}');
    if (contrast.abs() >= 1) chips.add('Contrast ${fmt(contrast)}');
    if (saturation.abs() >= 1) chips.add('Sat ${fmt(saturation)}');
    if (vibrance.abs() >= 1) chips.add('Vibrance ${fmt(vibrance)}');
    if (warmth.abs() >= 1) chips.add('Warmth ${fmt(warmth)}');
    if (sharpness >= 1) chips.add('Sharp ${sharpness.round()}');
    if (clarity.abs() >= 1) chips.add('Clarity ${fmt(clarity)}');
    if (denoise >= 1) chips.add('Denoise ${denoise.round()}');
    if (vignette >= 1) chips.add('Vignette ${vignette.round()}');
    if (fade >= 1) chips.add('Fade ${fade.round()}');
    if (sepia >= 1) chips.add('Sepia ${sepia.round()}');
    if (grain >= 1) chips.add('Grain ${grain.round()}');
    if (grayscale) chips.add('B&W');
    if (aspectRatio != 'original') chips.add('Crop $aspectRatio');
    if (rotation != 0) chips.add('Rot $rotation°');
    if (flipH) chips.add('Mirror');
    if (watermarkText.isNotEmpty) chips.add('Text "$watermarkText"');
    if ((speed - 1.0).abs() > 0.02) chips.add('${speed.toStringAsFixed(2)}×');
    if (mute) chips.add('Muted');
    return chips;
  }

  double? get aspectNumeric => switch (aspectRatio) {
        '1:1' => 1.0,
        '4:5' => 4.0 / 5.0,
        '9:16' => 9.0 / 16.0,
        '16:9' => 16.0 / 9.0,
        '21:9' => 21.0 / 9.0,
        _ => null,
      };
}

class ChatMessage {
  final String id;
  final bool isUser;
  final String text;
  final String? providerBadge;
  final AiMode aiMode;
  final List<String> appliedChips;
  final EditParams? snapshotParams;
  final String? rawPromptForBridge;
  final DateTime time;

  const ChatMessage({
    required this.id,
    required this.isUser,
    required this.text,
    this.providerBadge,
    required this.aiMode,
    this.appliedChips = const [],
    this.snapshotParams,
    this.rawPromptForBridge,
    required this.time,
  });
}

class AppSettings {
  final AiMode aiMode;
  final AiProvider aiProvider;
  final String geminiApiKey;
  final String openAiApiKey;
  final String openRouterApiKey;
  final String groqApiKey;
  final double glassBlur;
  final double glowSpeed;
  final bool showFps;
  final bool devExpanded;
  final String enhancerEngine; // 'ai' or 'fast_gpu'
  final int aiTileSize; // 128, 160, or 192

  const AppSettings({
    this.aiMode = AiMode.argon,
    this.aiProvider = AiProvider.auto,
    this.geminiApiKey = '',
    this.openAiApiKey = '',
    this.openRouterApiKey = '',
    this.groqApiKey = '',
    this.glassBlur = 18.0,
    this.glowSpeed = 1.0,
    this.showFps = false,
    this.devExpanded = true,
    this.enhancerEngine = 'ai',
    this.aiTileSize = 160,
  });

  AppSettings copyWith({
    AiMode? aiMode,
    AiProvider? aiProvider,
    String? geminiApiKey,
    String? openAiApiKey,
    String? openRouterApiKey,
    String? groqApiKey,
    double? glassBlur,
    double? glowSpeed,
    bool? showFps,
    bool? devExpanded,
    String? enhancerEngine,
    int? aiTileSize,
  }) {
    return AppSettings(
      aiMode: aiMode ?? this.aiMode,
      aiProvider: aiProvider ?? this.aiProvider,
      geminiApiKey: geminiApiKey ?? this.geminiApiKey,
      openAiApiKey: openAiApiKey ?? this.openAiApiKey,
      openRouterApiKey: openRouterApiKey ?? this.openRouterApiKey,
      groqApiKey: groqApiKey ?? this.groqApiKey,
      glassBlur: (glassBlur ?? this.glassBlur).clamp(4.0, 32.0),
      glowSpeed: (glowSpeed ?? this.glowSpeed).clamp(0.0, 2.5),
      showFps: showFps ?? this.showFps,
      devExpanded: devExpanded ?? this.devExpanded,
      enhancerEngine: enhancerEngine ?? this.enhancerEngine,
      aiTileSize: (aiTileSize ?? this.aiTileSize).clamp(128, 192),
    );
  }

  Map<String, dynamic> toPrefs() => {
        'aiMode': aiMode.name,
        'aiProvider': aiProvider.name,
        'geminiApiKey': geminiApiKey,
        'openAiApiKey': openAiApiKey,
        'openRouterApiKey': openRouterApiKey,
        'groqApiKey': groqApiKey,
        'glassBlur': glassBlur,
        'glowSpeed': glowSpeed,
        'showFps': showFps,
        'devExpanded': devExpanded,
        'enhancerEngine': enhancerEngine,
        'aiTileSize': aiTileSize,
      };

  factory AppSettings.fromPrefs(Map<dynamic, dynamic> map) {
    return AppSettings(
      aiMode: AiMode.fromName(map['aiMode'] as String?),
      aiProvider: AiProvider.fromName(map['aiProvider'] as String?),
      geminiApiKey: map['geminiApiKey'] as String? ?? '',
      openAiApiKey: map['openAiApiKey'] as String? ?? '',
      openRouterApiKey: map['openRouterApiKey'] as String? ?? '',
      groqApiKey: map['groqApiKey'] as String? ?? '',
      glassBlur: (map['glassBlur'] as num?)?.toDouble() ?? 18.0,
      glowSpeed: (map['glowSpeed'] as num?)?.toDouble() ?? 1.0,
      showFps: map['showFps'] as bool? ?? false,
      devExpanded: map['devExpanded'] as bool? ?? true,
      enhancerEngine: map['enhancerEngine'] as String? ?? 'ai',
      aiTileSize: ((map['aiTileSize'] as num?)?.toInt() ?? 160).clamp(128, 192),
    );
  }
}

class AiModelStatus {
  final bool ready;
  final String path;
  final int sizeBytes;
  final String modelName;

  const AiModelStatus({
    this.ready = false,
    this.path = '',
    this.sizeBytes = 0,
    this.modelName = 'realesr-general-x4v3.onnx',
  });

  factory AiModelStatus.fromMap(Map<dynamic, dynamic> map) => AiModelStatus(
        ready: map['ready'] as bool? ?? false,
        path: map['path'] as String? ?? '',
        sizeBytes: (map['sizeBytes'] as num?)?.toInt() ?? 0,
        modelName: map['modelName'] as String? ?? 'realesr-general-x4v3.onnx',
      );

  String get sizeLabel =>
      sizeBytes > 0 ? '${(sizeBytes / (1024 * 1024)).toStringAsFixed(2)} MB' : '4.65 MB';
}

class UpdateInfo {
  final bool hasUpdate;
  final String currentVersion;
  final int currentVersionCode;
  final String latestVersion;
  final int latestVersionCode;
  final String releaseNotes;
  final String apkUrl;
  final String downloadUrl;
  final String? error;

  const UpdateInfo({
    this.hasUpdate = false,
    this.currentVersion = '1.3.0',
    this.currentVersionCode = 5,
    this.latestVersion = '1.3.0',
    this.latestVersionCode = 5,
    this.releaseNotes = '',
    this.apkUrl = '',
    this.downloadUrl = '',
    this.error,
  });

  factory UpdateInfo.fromMap(Map<dynamic, dynamic> map) => UpdateInfo(
        hasUpdate: map['hasUpdate'] as bool? ?? false,
        currentVersion: map['currentVersion'] as String? ?? '1.3.0',
        currentVersionCode: (map['currentVersionCode'] as num?)?.toInt() ?? 5,
        latestVersion: map['latestVersion'] as String? ?? '1.3.0',
        latestVersionCode: (map['latestVersionCode'] as num?)?.toInt() ?? 5,
        releaseNotes: map['releaseNotes'] as String? ?? '',
        apkUrl: map['apkUrl'] as String? ?? '',
        downloadUrl: map['downloadUrl'] as String? ?? '',
        error: map['error'] as String?,
      );
}

class ExportResult {
  final String savedUri;
  final String fileName;
  final int width;
  final int height;
  final int inputWidth;
  final int inputHeight;
  final int fileSizeBytes;
  final int elapsedMs;
  final String mode;
  final String presetOrNote;
  final String engineUsed;
  final String previewPath;
  final bool isVideo;

  const ExportResult({
    required this.savedUri,
    required this.fileName,
    required this.width,
    required this.height,
    this.inputWidth = 0,
    this.inputHeight = 0,
    required this.fileSizeBytes,
    required this.elapsedMs,
    required this.mode,
    required this.presetOrNote,
    this.engineUsed = '',
    this.previewPath = '',
    required this.isVideo,
  });

  String get sizeLabel => '${(fileSizeBytes / (1024 * 1024)).toStringAsFixed(2)} MB';
}
