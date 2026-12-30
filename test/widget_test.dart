import 'package:ai_enhancer/main.dart';
import 'package:ai_enhancer/models/edit_models.dart';
import 'package:ai_enhancer/services/ai_engine.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('AI Modes map properly for Neon, Argon, and Helium', () {
    expect(AiMode.neon.label, 'Neon');
    expect(AiMode.argon.label, 'Argon');
    expect(AiMode.helium.label, 'Helium');
    expect(AiMode.helium.geminiModel, 'gemini-2.5-pro');
    expect(AiMode.helium.openaiModel, 'gpt-4o');
    expect(AiMode.neon.openaiModel, 'gpt-4o-mini');
  });

  test('Local Free AI parses English, Banglish, Bengali & video edits', () async {
    const settings = AppSettings(aiMode: AiMode.helium, aiProvider: AiProvider.local);

    final r1 = await AiEngine.processPrompt(
      prompt: '16k cinematic sunset warm glow dao watermark Deep',
      settings: settings,
      currentParams: EditParams.neutral,
      media: null,
    );
    expect(r1.editPatch['resolution'], '16k');
    expect(r1.editPatch['warmth'], isNotNull);
    expect(r1.editPatch['watermarkText'], 'Deep');

    final r2 = await AiEngine.processPrompt(
      prompt: 'slow mo 0.5x mute audio crop 9:16 reel',
      settings: settings,
      currentParams: EditParams.neutral,
      media: const MediaAsset(
        path: '/tmp/v.mp4',
        name: 'v.mp4',
        mimeType: 'video/mp4',
        isVideo: true,
        width: 1920,
        height: 1080,
      ),
    );
    expect(r2.editPatch['speed'], 0.5);
    expect(r2.editPatch['mute'], true);
    expect(r2.editPatch['aspectRatio'], '9:16');

    final r3 = await AiEngine.processPrompt(
      prompt: '{"reply":"Custom look","edits":{"contrast":33,"grayscale":true}}',
      settings: settings,
      currentParams: EditParams.neutral,
      media: null,
    );
    expect(r3.editPatch['contrast'], 33);
    expect(r3.editPatch['grayscale'], true);
  });

  test('Color matrix has 20 valid finite entries', () {
    final p = EditParams.autoEnhance(AiMode.argon, resolution: ResolutionPreset.r8k);
    final m = p.toColorMatrix();
    expect(m.length, 20);
    for (final v in m) {
      expect(v.isFinite, true);
    }
  });

  testWidgets('AiEnhancerApp builds and shows Enhance, AI Studio & Hub & Dev', (tester) async {
    await tester.pumpWidget(const AiEnhancerApp());
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('Ai Enhancer'), findsOneWidget);
    expect(find.text('Enhance'), findsOneWidget);
    expect(find.text('AI Studio'), findsOneWidget);
    expect(find.text('Hub & Dev'), findsOneWidget);
  });
}
