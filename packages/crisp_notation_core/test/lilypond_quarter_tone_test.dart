// LilyPond quarter tones: `cih`/`ceh` (Dutch and German), `cisih`/`ceseh`,
// and English `cqs`/`cqf`/`ctqs`/`ctqf`. The names were not notes at all, so
// they were dropped, and the writer spelled a quarter tone as a natural.

import 'package:crisp_notation_core/crisp_notation_core.dart';
import 'package:test/test.dart';

List<Pitch> pitchesOf(Score s) => [
      for (final m in s.measures)
        for (final e in m.elements.whereType<NoteElement>()) ...e.pitches,
    ];

void main() {
  test('Dutch quarter-tone names read as microtonal accidentals', () {
    final score = scoreFromLilyPond(r"{ \time 4/4 cih'4 deh' fisih' beseh' }");
    expect(pitchesOf(score), const [
      Pitch(Step.c, microtone: MicrotonalAccidental.halfSharp),
      Pitch(Step.d, microtone: MicrotonalAccidental.halfFlat),
      Pitch(Step.f, microtone: MicrotonalAccidental.sesquiSharp),
      Pitch(Step.b, microtone: MicrotonalAccidental.sesquiFlat),
    ]);
  });

  test('English quarter-tone names read the same', () {
    final score = scoreFromLilyPond(
        r'''\language "english" { \time 4/4 cqs'4 dqf' ftqs' btqf' }''');
    expect(pitchesOf(score).map((p) => p.microtone), [
      MicrotonalAccidental.halfSharp,
      MicrotonalAccidental.halfFlat,
      MicrotonalAccidental.sesquiSharp,
      MicrotonalAccidental.sesquiFlat,
    ]);
  });

  test('the writer spells quarter tones and they read back', () {
    final base = Score.simple(
        timeSignature: TimeSignature.fourFour, notes: 'c5:q e5 g5 b5');
    final micro = [
      MicrotonalAccidental.halfSharp,
      MicrotonalAccidental.halfFlat,
      MicrotonalAccidental.sesquiSharp,
      MicrotonalAccidental.sesquiFlat,
    ];
    final notes = base.measures.single.elements.cast<NoteElement>();
    final score = base.copyWith(measures: [
      Measure([
        for (var i = 0; i < 4; i++)
          NoteElement(pitches: [
            Pitch(notes[i].pitches.single.step, octave: 5, microtone: micro[i]),
          ], duration: notes[i].duration, id: notes[i].id),
      ]),
    ]);
    final ly = scoreToLilyPond(score);
    expect(ly, contains("cih''"));
    expect(ly, contains("eeh''"));
    expect(ly, contains("gisih''"));
    expect(ly, contains("beseh''"));
    expect(pitchesOf(scoreFromLilyPond(ly)), pitchesOf(score));
  });

  test('ordinary names are unchanged', () {
    final score = scoreFromLilyPond(r"{ \time 4/4 cis'4 des' e' bes' }");
    expect(pitchesOf(score).map((p) => (p.alter, p.microtone)),
        [(1, null), (-1, null), (0, null), (-1, null)]);
  });
}
