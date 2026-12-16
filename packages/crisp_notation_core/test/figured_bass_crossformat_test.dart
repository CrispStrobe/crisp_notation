import 'dart:convert';
import 'dart:io';

import 'package:crisp_notation_core/crisp_notation_core.dart';
import 'package:test/test.dart';

/// Figured bass — thoroughbass, the continuo notation of the Baroque — reached
/// only MusicXML. The corpus has real continuo, so this is repertoire the app
/// actually holds.
///
/// ABC is absent: it has no figured-bass notation.
void main() {
  Score scored(List<FiguredBass> fb) => Score(
        clef: Clef.bass,
        timeSignature: const TimeSignature(4, 4),
        measures: [
          Measure(<MusicElement>[
            for (var i = 0; i < 4; i++)
              NoteElement(
                id: 'e$i',
                pitches: const [Pitch(Step.c, octave: 3)],
                duration: const NoteDuration(DurationBase.quarter),
              ),
          ])
        ],
        figuredBass: fb,
      );

  final hops = <String, Score Function(Score)>{
    'musicxml': (x) => scoreFromMusicXml(scoreToMusicXml(x)),
    'mei': (x) => scoreFromMei(scoreToMei(x)),
    'kern': (x) => scoreFromKern(scoreToKern(x)),
    'lilypond': (x) => scoreFromLilyPond(scoreToLilyPond(x)),
    'musescore': (x) => scoreFromMscx(scoreToMscx(x)),
  };

  for (final e in hops.entries) {
    test('${e.key} carries a single figure', () {
      final back = e.value(scored(const [
        FiguredBass('e0', ['6'])
      ]));
      expect(back.figuredBass, hasLength(1), reason: e.key);
      expect(back.figuredBass.single.figures, ['6'], reason: e.key);
    });

    test('${e.key} carries a STACK of figures in order', () {
      // `6 4` is one stack on one bass note, top to bottom — not two marks.
      final back = e.value(scored(const [
        FiguredBass('e0', ['6', '4'])
      ]));
      expect(back.figuredBass.single.figures, ['6', '4'], reason: e.key);
    });

    test('${e.key} keeps two stacks on the right notes', () {
      final back = e.value(scored(const [
        FiguredBass('e0', ['6']),
        FiguredBass('e2', ['6', '4']),
      ]));
      expect(
          back.figuredBass.map((f) => f.figures),
          [
            ['6'],
            ['6', '4'],
          ],
          reason: e.key);
      final ids = back.measures.single.elements
          .whereType<NoteElement>()
          .map((n) => n.id)
          .toList();
      expect(back.figuredBass.first.noteId, ids[0], reason: e.key);
      expect(back.figuredBass.last.noteId, ids[2], reason: e.key);
    });

    test('${e.key} invents none', () {
      expect(e.value(scored(const [])).figuredBass, isEmpty, reason: e.key);
    });
  }

  test('figured bass preserves numbered and held extenders in MEI and MusicXML',
      () {
    const mei = '''
<mei xmlns="http://www.music-encoding.org/ns/mei" meiversion="5.0">
  <music><body><mdiv><score>
    <scoreDef meter.count="4" meter.unit="4">
      <staffGrp><staffDef n="1" lines="5" clef.shape="F" clef.line="4"/></staffGrp>
    </scoreDef>
    <section><measure n="1">
      <staff n="1"><layer n="1">
        <note pname="c" oct="3" dur="4"/><note pname="d" oct="3" dur="4"/>
        <note pname="e" oct="3" dur="4"/><note pname="f" oct="3" dur="4"/>
      </layer></staff>
      <harm tstamp="1"><fb><f extender="true">6</f><f>4</f></fb></harm>
      <harm tstamp="2"><fb><f extender="1"/><f>3</f></fb></harm>
      <harm tstamp="4"><fb><f extender="false">5</f></fb></harm>
    </measure></section>
  </score></mdiv></body></music>
</mei>''';
    void check(Score score) {
      final notes = score.measures.single.elements;
      expect(score.figuredBass, [
        FiguredBass(notes[0].id!, ['6_', '4']),
        FiguredBass(notes[1].id!, ['_', '3']),
        FiguredBass(notes[3].id!, ['5']),
      ]);
    }

    final score = scoreFromMei(mei);
    check(score);
    final exported = scoreToMei(score);
    expect(exported, contains('<f extender="true">6</f><f>4</f>'));
    expect(exported, contains('<f extender="true"/><f>3</f>'));
    check(scoreFromMei(exported));
    final multipart = multiPartToMei(MultiPartScore([
      Score.simple(timeSignature: TimeSignature.fourFour, notes: 'c5:w'),
      score,
    ]));
    final [upper, lower] = multiPartScoreFromMei(multipart).parts;
    expect(upper.figuredBass, isEmpty);
    check(lower);
    final musicXml = scoreToMusicXml(score);
    expect(musicXml, contains('<figure-number>6</figure-number><extend/>'));
    check(scoreFromMusicXml(musicXml));

    final metadataJson =
        File('../crisp_notation/assets/smufl/bravura_metadata.json')
            .readAsStringSync();
    final metadata = SmuflMetadata.fromJson(
        jsonDecode(metadataJson) as Map<String, Object?>);
    final settings = LayoutSettings(metadata: metadata);
    final primitives = const LayoutEngine().layout(score, settings).primitives;
    final first = score.figuredBass.first.noteId;
    final digit = primitives.whereType<GlyphPrimitive>().singleWhere(
        (glyph) => glyph.elementId == first && glyph.smuflName == 'figbass6');
    final line = primitives.whereType<LinePrimitive>().singleWhere((line) =>
        line.elementId == first && line.from.y > 5 && line.from.y == line.to.y);
    expect(line.from.x, greaterThan(digit.position.x));
    expect(line.to.x, greaterThan(line.from.x));
  });

  test('MEI preserves raised figures written with a slash or rendition', () {
    const source = '''
<mei xmlns="http://www.music-encoding.org/ns/mei" meiversion="5.0">
  <music><body><mdiv><score>
    <scoreDef meter.count="4" meter.unit="4">
      <staffGrp><staffDef n="1" lines="5" clef.shape="F" clef.line="4"/></staffGrp>
    </scoreDef>
    <section><measure n="1">
      <staff n="1"><layer n="1">
        <note pname="c" oct="3" dur="4"/><note pname="d" oct="3" dur="4"/>
        <note pname="e" oct="3" dur="4"/><note pname="f" oct="3" dur="4"/>
      </layer></staff>
      <harm tstamp="1"><fb>
        <f extender="true"><rend rend="bslash"><rend>6</rend></rend></f>
        <f><rend rend="fslash">5</rend></f>
        <f><rend rend="fslash">4/</rend></f>
      </fb></harm>
      <harm tstamp="2"><fb>
        <f>7/</f><f>6/4</f><f>/</f>
        <f><rend>6</rend>♭</f><f>♭<rend>7</rend></f><f><rend>5</rend>/</f>
      </fb></harm>
    </measure></section>
  </score></mdiv></body></music>
</mei>''';
    final score = scoreFromMei(source);
    expect(score.figuredBass.first.figures, [r'6\_', r'5\', r'4\']);
    expect(
        score.figuredBass.last.figures, [r'7\', '6/4', '/', '6♭', '♭7', r'5\']);

    final mei = scoreToMei(score);
    expect(mei, contains(r'<f extender="true">6\</f><f>5\</f><f>4\</f>'));
    final back = scoreFromMei(mei);
    expect(back.figuredBass, score.figuredBass);

    final musicXml = scoreToMusicXml(score);
    expect(musicXml, contains('<suffix>slash</suffix><extend/>'));
    final converted = scoreFromMusicXml(musicXml);
    expect(
        converted.figuredBass.first.figures, score.figuredBass.first.figures);

    final metadataJson =
        File('../crisp_notation/assets/smufl/bravura_metadata.json')
            .readAsStringSync();
    final metadata = SmuflMetadata.fromJson(
        jsonDecode(metadataJson) as Map<String, Object?>);
    final settings = LayoutSettings(metadata: metadata);
    final layout = const LayoutEngine().layout(converted, settings);
    final first = converted.figuredBass.first.noteId;
    final glyphs = layout.primitives
        .whereType<GlyphPrimitive>()
        .where((glyph) => glyph.elementId == first)
        .map((glyph) => glyph.smuflName);
    expect(glyphs,
        containsAll(['figbass6Raised', 'figbass5Raised2', 'figbass4Raised']));
  });

  test('a chord symbol and a figure are told apart in MEI', () {
    // ⚠️ MEI spells BOTH with `<harm>` — a chord label is text inside it, a
    // figure an `<fb>` element. Same element, two concepts.
    final s = Score(
      clef: Clef.bass,
      measures: [
        Measure(<MusicElement>[
          NoteElement(
            pitches: const [Pitch(Step.c, octave: 3)],
            duration: const NoteDuration(DurationBase.quarter),
            id: 'a',
          ),
          NoteElement(
            pitches: const [Pitch(Step.d, octave: 3)],
            duration: const NoteDuration(DurationBase.quarter),
            id: 'b',
          ),
        ])
      ],
      figuredBass: const [
        FiguredBass('a', ['6'])
      ],
      chordSymbols: [
        ChordSymbol('b', const Pitch(Step.g, octave: 3),
            ChordSymbolKind.dominantSeventh),
      ],
    );
    final back = scoreFromMei(scoreToMei(s));
    expect(back.figuredBass.single.figures, ['6']);
    expect(back.chordSymbols.map(chordName), ['G7']);
  });
}
