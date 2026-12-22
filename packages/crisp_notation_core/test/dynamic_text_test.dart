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
  group('MuseScore', () {
    /// One measure of four quarters with [dynamic] before the second chord.
    String mscx(String dynamic) => '''<?xml version="1.0" encoding="UTF-8"?>
<museScore version="4.20">
  <Score>
    <Division>480</Division>
    <Staff id="1">
      <Measure>
        <voice>
          <TimeSig><sigN>4</sigN><sigD>4</sigD></TimeSig>
          <Chord><durationType>quarter</durationType><Note><pitch>72</pitch><tpc>14</tpc></Note></Chord>
          $dynamic
          <Chord><durationType>quarter</durationType><Note><pitch>74</pitch><tpc>16</tpc></Note></Chord>
          <Chord><durationType>quarter</durationType><Note><pitch>76</pitch><tpc>18</tpc></Note></Chord>
          <Chord><durationType>quarter</durationType><Note><pitch>77</pitch><tpc>13</tpc></Note></Chord>
        </voice>
      </Measure>
    </Staff>
  </Score>
</museScore>
''';

    test('writes other-dynamics with the words and reads them back', () {
      const mark = DynamicMarking('e1', DynamicLevel.f, text: 'poco f');
      final out = scoreToMscx(withDynamics([mark]));
      expect(
          out,
          contains('<Dynamic><subtype>other-dynamics</subtype>'
              '<text>poco <sym>dynamicForte</sym></text></Dynamic>'));
      final back = scoreFromMscx(out).dynamics.single;
      expect(back.level, DynamicLevel.f);
      expect(back.text, 'poco f');
    });

    test('sets letters as symbols and escapes the words', () {
      for (final mark in const [
        DynamicMarking('e2', DynamicLevel.p, text: 'sfzp'),
        DynamicMarking('e0', DynamicLevel.p, text: 'sub. p'),
        DynamicMarking('e3', DynamicLevel.f, text: 'f <espr.>'),
      ]) {
        final back = scoreFromMscx(scoreToMscx(withDynamics([mark])));
        expect(back.dynamics.single.text, mark.text);
        expect(back.dynamics.single.level, mark.level);
      }
    });

    test('reads MuseScore 4 formatted text', () {
      final score = scoreFromMscx(mscx('<Dynamic><subtype>other-dynamics'
          '</subtype><text><i>più </i><sym>dynamicFF</sym></text></Dynamic>'));
      final mark = score.dynamics.single;
      expect(mark.level, DynamicLevel.ff);
      expect(mark.text, 'più ff');
    });

    test('keeps words added to a known subtype', () {
      final score = scoreFromMscx(mscx('<Dynamic><subtype>p</subtype>'
          '<text><i>sub.</i> <sym>dynamicPiano</sym></text></Dynamic>'));
      expect(score.dynamics.single.level, DynamicLevel.p);
      expect(score.dynamics.single.text, 'sub. p');
    });

    test('a known subtype spelled in symbols stays a plain level', () {
      final score = scoreFromMscx(mscx('<Dynamic><subtype>mf</subtype>'
          '<text><sym>dynamicMezzo</sym><sym>dynamicForte</sym></text>'
          '</Dynamic>'));
      expect(score.dynamics.single.level, DynamicLevel.mf);
      expect(score.dynamics.single.text, isNull);
    });

    test('words naming no level are not a dynamic', () {
      final score = scoreFromMscx(mscx('<Dynamic><subtype>other-dynamics'
          '</subtype><text>cresc.</text></Dynamic>'));
      expect(score.dynamics, isEmpty);
    });

    test('a bare level is written as before', () {
      final out = scoreToMscx(
          withDynamics([const DynamicMarking('e0', DynamicLevel.mp)]));
      expect(out, contains('<Dynamic><subtype>mp</subtype></Dynamic>'));
      expect(scoreFromMscx(out).dynamics.single.text, isNull);
    });
  });

  group('LilyPond', () {
    /// The index of [mark]'s note in the first bar, so marks compare across
    /// the ids each reader gives.
    int at(Score score, DynamicMarking mark) =>
        score.measures.first.elements.indexWhere((e) => e.id == mark.elementId);

    test('writes the words as a make-dynamic-script markup', () {
      const mark = DynamicMarking('e1', DynamicLevel.f, text: 'poco f');
      final ly = scoreToLilyPond(withDynamics([mark]));
      expect(
          ly,
          contains('-#(make-dynamic-script (markup '
              '#:normal-text #:italic "poco" #:dynamic "f"))'));
      final score = withDynamics([mark]);
      final back = scoreFromLilyPond(ly);
      final read = back.dynamics.single;
      expect(read.level, DynamicLevel.f);
      expect(read.text, 'poco f');
      expect(at(back, read), at(score, mark));
    });

    test('letters alone are one dynamic string, above with ^', () {
      const mark =
          DynamicMarking('e2', DynamicLevel.p, above: true, text: 'sfzp');
      final ly = scoreToLilyPond(withDynamics([mark]));
      expect(ly, contains('^#(make-dynamic-script "sfzp")'));
      final read = scoreFromLilyPond(ly).dynamics.single;
      expect(read.level, DynamicLevel.p);
      expect(read.text, 'sfzp');
      expect(read.above, isTrue);
    });

    test('a worded dynamic needs no preamble definition', () {
      final ly = scoreToLilyPond(withDynamics(
          [const DynamicMarking('e0', DynamicLevel.fz, text: 'più fz')]));
      expect(ly, isNot(contains('fz = #(make-dynamic-script')));
      expect(scoreFromLilyPond(ly).dynamics.single.text, 'più fz');
    });

    test('reads a dynamic script bound to a variable', () {
      final score = scoreFromLilyPond(r'''
pocoF = #(make-dynamic-script (markup #:normal-text #:italic "poco" #:dynamic "f"))
subP = #(make-dynamic-script #{ \markup { \italic "sub." \dynamic p } #})
\score { \new Staff { c'4 d'4\pocoF e'4\subP f'4 } }
''');
      expect(score.dynamics.map((d) => (d.level, d.text)), [
        (DynamicLevel.f, 'poco f'),
        (DynamicLevel.p, 'sub. p'),
      ]);
      final ids = score.measures.first.elements.map((e) => e.id).toList();
      expect(score.dynamics.map((d) => ids.indexOf(d.elementId)), [1, 2]);
    });

    test('a script naming a plain level is a plain dynamic', () {
      final score = scoreFromLilyPond(
          r'''\score { \new Staff { c'4-#(make-dynamic-script "mf") } }''');
      expect(score.dynamics.single.level, DynamicLevel.mf);
      expect(score.dynamics.single.text, isNull);
    });

    test('a script naming no level is not a dynamic', () {
      final score = scoreFromLilyPond(
          r'''\score { \new Staff { c'4-#(make-dynamic-script "dolce") } }''');
      expect(score.dynamics, isEmpty);
    });
  });
}
