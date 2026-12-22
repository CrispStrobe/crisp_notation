import 'dart:convert';
import 'dart:io';

import 'package:crisp_notation_core/crisp_notation_core.dart';
import 'package:test/test.dart';

/// Worded dynamics — "poco f", "sub. p", "sfzp" (`DynamicMarking.text`).
/// MusicXML `<other-dynamics>` and an MEI `<dynam>` that was more than a
/// level were dropped on import, so the mark vanished.
late final LayoutSettings settings;

Score withDynamics(List<DynamicMarking> dynamics) {
  final base = Score.simple(
    timeSignature: TimeSignature.fourFour,
    notes: 'c5:q d5 e5 f5',
  );
  return base.copyWith(dynamics: dynamics);
}

ScoreLayout layoutOf(Score score) =>
    const LayoutEngine().layout(score, settings);

void main() {
  setUpAll(() {
    final source = File('../crisp_notation/assets/smufl/bravura_metadata.json')
        .readAsStringSync();
    settings = LayoutSettings(
        metadata:
            SmuflMetadata.fromJson(jsonDecode(source) as Map<String, Object?>));
  });

  group('levelIn', () {
    test('finds the level a wording names', () {
      expect(DynamicMarking.levelIn('poco f'), DynamicLevel.f);
      expect(DynamicMarking.levelIn('sub. p'), DynamicLevel.p);
      expect(DynamicMarking.levelIn('f espress.'), DynamicLevel.f);
      expect(DynamicMarking.levelIn('mf cresc.'), DynamicLevel.mf);
      expect(DynamicMarking.levelIn('più ff'), DynamicLevel.ff);
    });

    test('reads letters that spell no level by their last letter', () {
      expect(DynamicMarking.levelIn('sfzp'), DynamicLevel.p);
      expect(DynamicMarking.levelIn('sffzf'), DynamicLevel.f);
    });

    test('is null for words that are no dynamic', () {
      expect(DynamicMarking.levelIn('cresc.'), isNull);
      expect(DynamicMarking.levelIn('dolce'), isNull);
      expect(DynamicMarking.levelIn(''), isNull);
    });
  });

  group('model', () {
    test('text takes part in equality', () {
      const plain = DynamicMarking('e0', DynamicLevel.f);
      const worded = DynamicMarking('e0', DynamicLevel.f, text: 'poco f');
      expect(worded, isNot(plain));
      expect(
          worded, const DynamicMarking('e0', DynamicLevel.f, text: 'poco f'));
      expect(worded.hashCode, isNot(plain.hashCode));
    });
  });

  group('layout', () {
    test('words are italic text beside the dynamic glyph', () {
      final layout = layoutOf(withDynamics(
          [const DynamicMarking('e1', DynamicLevel.f, text: 'poco f')]));
      final words = layout.primitives
          .whereType<TextPrimitive>()
          .where((t) => t.elementId == 'e1')
          .toList();
      expect(words.map((w) => w.text), ['poco']);
      expect(words.single.italic, isTrue);
      final forte = layout.primitives
          .whereType<GlyphPrimitive>()
          .where((g) => g.elementId == 'e1' && g.smuflName == 'dynamicForte')
          .toList();
      expect(forte, hasLength(1));
      // The word comes first, on the glyph's baseline.
      expect(words.single.position.x, lessThan(forte.single.position.x));
      expect(words.single.position.y, closeTo(forte.single.position.y, 1e-9));
    });

    test('letters that spell no level are set glyph by glyph', () {
      final layout = layoutOf(withDynamics(
          [const DynamicMarking('e1', DynamicLevel.p, text: 'sfzp')]));
      final glyphs = [
        for (final g in layout.primitives.whereType<GlyphPrimitive>())
          if (g.elementId == 'e1' && g.smuflName.startsWith('dynamic')) g,
      ]..sort((a, b) => a.position.x.compareTo(b.position.x));
      expect(glyphs.map((g) => g.smuflName), [
        'dynamicSforzando',
        'dynamicForte',
        'dynamicZ',
        'dynamicPiano',
      ]);
    });

    test('a level without words draws as before', () {
      List<String> dynamicGlyphs(ScoreLayout layout) => [
            for (final g in layout.primitives.whereType<GlyphPrimitive>())
              if (g.smuflName.startsWith('dynamic'))
                '${g.smuflName}@${g.position}',
          ];
      final plain =
          layoutOf(withDynamics([const DynamicMarking('e1', DynamicLevel.mf)]));
      final spelled = layoutOf(withDynamics(
          [const DynamicMarking('e1', DynamicLevel.mf, text: 'mf')]));
      expect(dynamicGlyphs(spelled), dynamicGlyphs(plain));
    });
  });

  group('MusicXML', () {
    test('writes and reads <other-dynamics>', () {
      const mark = DynamicMarking('e1', DynamicLevel.p, text: 'sub. p');
      final xml = scoreToMusicXml(withDynamics([mark]));
      expect(xml, contains('<other-dynamics>sub. p</other-dynamics>'));
      expect(scoreFromMusicXml(xml).dynamics, [mark]);
    });

    test('keeps placement above with the words', () {
      const mark =
          DynamicMarking('e2', DynamicLevel.f, above: true, text: 'poco f');
      expect(scoreFromMusicXml(scoreToMusicXml(withDynamics([mark]))).dynamics,
          [mark]);
    });

    test('words naming no level are not a dynamic', () {
      final xml = scoreToMusicXml(withDynamics(
              [const DynamicMarking('e1', DynamicLevel.p, text: 'sub. p')]))
          .replaceFirst('sub. p', 'cresc.');
      expect(scoreFromMusicXml(xml).dynamics, isEmpty);
    });
  });

  group('MEI', () {
    test('writes the words and reads them back', () {
      const mark = DynamicMarking('e3', DynamicLevel.f, text: 'f espress.');
      final mei = scoreToMei(withDynamics([mark]));
      expect(mei, contains('>f espress.</dynam>'));
      final back = scoreFromMei(mei).dynamics.single;
      expect(back.level, DynamicLevel.f);
      expect(back.text, 'f espress.');
    });

    test('a bare level stays a plain dynamic', () {
      final mei = scoreToMei(
          withDynamics([const DynamicMarking('e0', DynamicLevel.mp)]));
      expect(scoreFromMei(mei).dynamics.single.text, isNull);
    });
  });
}
