// MuseScore microtones: a quarter tone's Stein `<Accidental>` glyph, a sign
// of its own, and `<tuning>` in cents. All three were dropped.

import 'package:crisp_notation_core/crisp_notation_core.dart';
import 'package:test/test.dart';

Score _with(List<Pitch> pitches) {
  final base = Score.simple(
      timeSignature: TimeSignature.fourFour, notes: 'c5:q d5 e5 f5');
  final notes = base.measures.single.elements.cast<NoteElement>();
  return base.copyWith(measures: [
    Measure([
      for (var i = 0; i < 4; i++)
        NoteElement(pitches: [
          i < pitches.length ? pitches[i] : notes[i].pitches.single
        ], duration: notes[i].duration, id: notes[i].id),
    ]),
  ]);
}

List<Pitch> _pitches(Score s) => [
      for (final e in s.measures.single.elements.cast<NoteElement>())
        e.pitches.single,
    ];

void main() {
  test('quarter tones, cents and own signs round-trip', () {
    final score = _with(const [
      Pitch(Step.c, octave: 5, microtone: MicrotonalAccidental.halfSharp),
      Pitch(Step.d,
          octave: 5, microtone: MicrotonalAccidental.sesquiFlat, cents: 12),
      Pitch(Step.e, octave: 5, alter: -1, cents: -14),
      Pitch(Step.f,
          octave: 5, cents: -22, accidentalGlyph: 'accSagittal5CommaDown'),
    ]);
    final mscx = scoreToMscx(score);
    expect(
        mscx, contains('<subtype>accidentalQuarterToneSharpStein</subtype>'));
    expect(mscx, contains('<tuning>-138</tuning>'));
    expect(_pitches(scoreFromMscx(mscx)), _pitches(score));
  });

  test('a tempered score writes no tuning or accidental', () {
    final mscx = scoreToMscx(_with(const []));
    expect(mscx, isNot(contains('<tuning>')));
    expect(mscx, isNot(contains('<Accidental>')));
  });

  test('a plain written sharp stays a plain sharp', () {
    final mscx = scoreToMscx(_with(const [])).replaceFirst(
        '<tpc>',
        '<Accidental><subtype>accidentalNatural'
            '</subtype></Accidental><tpc>');
    expect(_pitches(scoreFromMscx(mscx)).first, const Pitch(Step.c, octave: 5));
  });
}
