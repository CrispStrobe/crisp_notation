// MEI accidentals as `<accid>` children: the sign a pitch is drawn with
// (`glyph.auth="smufl"` + `glyph.name`, Pitch.accidentalGlyph), and the
// plain `<accid accid="s"/>` form many files use instead of attributes.

import 'package:crisp_notation_core/crisp_notation_core.dart';
import 'package:test/test.dart';

String _mei(String layer) => '''<?xml version="1.0" encoding="UTF-8"?>
<mei xmlns="http://www.music-encoding.org/ns/mei" meiversion="5.0">
<music><body><mdiv><score>
<scoreDef meter.count="2" meter.unit="4"><staffGrp>
<staffDef n="1" lines="5" clef.shape="G" clef.line="2"/></staffGrp></scoreDef>
<section><measure n="1"><staff n="1"><layer n="1">
$layer
</layer></staff></measure></section>
</score></mdiv></body></music></mei>''';

List<Pitch> _pitches(Score s) => [
      for (final e in s.measures.single.elements.whereType<NoteElement>())
        ...e.pitches,
    ];

void main() {
  test('reads accidentals and signs from <accid> children', () {
    final p = _pitches(scoreFromMei(_mei('''
<note pname="f" oct="5" dur="4"><accid accid="s"/></note>
<note pname="b" oct="4" dur="4"><accid accid="f" glyph.auth="smufl" glyph.name="accSagittalFlat"/></note>''')));
    expect(p[0], Pitch(Step.f, alter: 1, octave: 5));
    expect(
        p[1],
        Pitch(Step.b,
            alter: -1, octave: 4, accidentalGlyph: 'accSagittalFlat'));
  });

  test('a sign of its own round-trips on notes and chords', () {
    final base = Score.simple(
        timeSignature: TimeSignature.fourFour, notes: 'c5:q d5 e5 f5');
    const sharp = Pitch(Step.c,
        alter: 1,
        octave: 5,
        accidentalGlyph: 'accidentalSharpRaisedOneArrowUp');
    const quarter = Pitch(Step.d,
        octave: 5,
        microtone: MicrotonalAccidental.halfSharp,
        accidentalGlyph: 'accSagittal11MediumDiesisUp');
    const chordTop =
        Pitch(Step.a, octave: 5, accidentalGlyph: 'accSagittal5CommaUp');
    final els = base.measures.single.elements;
    final score = base.copyWith(measures: [
      base.measures.single.copyWith(elements: [
        NoteElement(pitches: const [sharp], duration: els[0].duration, id: 'a'),
        NoteElement(
            pitches: const [quarter], duration: els[1].duration, id: 'b'),
        NoteElement(
            pitches: const [Pitch(Step.e, octave: 5), chordTop],
            duration: els[2].duration,
            id: 'c'),
        els[3],
      ]),
    ], lyrics: const [
      Lyric('a', 'la')
    ]);
    final mei = scoreToMei(score);
    expect(mei, contains('glyph.name="accidentalSharpRaisedOneArrowUp"'));
    final back = scoreFromMei(mei);
    expect(_pitches(back), _pitches(score));
    expect(back.lyrics.single.text, 'la');
  });
}
