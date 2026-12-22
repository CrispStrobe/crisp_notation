// MEI quarter tones: `@accid.ges` nu/nd/su/fd (a natural, sharp or flat
// raised or lowered by a quarter tone) and the Stein-Zimmermann `@accid`
// signs 1qs/1qf/3qs/3qf. They read as plain naturals before.

import 'package:crisp_notation_core/crisp_notation_core.dart';
import 'package:test/test.dart';

const _micro = [
  MicrotonalAccidental.halfSharp,
  MicrotonalAccidental.halfFlat,
  MicrotonalAccidental.sesquiSharp,
  MicrotonalAccidental.sesquiFlat,
];

Score _score() {
  final base = Score.simple(
      timeSignature: TimeSignature.fourFour, notes: 'c5:q e5 g5 b5');
  final notes = base.measures.single.elements.cast<NoteElement>();
  return base.copyWith(measures: [
    Measure([
      for (var i = 0; i < 4; i++)
        NoteElement(pitches: [
          Pitch(notes[i].pitches.single.step, octave: 5, microtone: _micro[i]),
        ], duration: notes[i].duration, id: notes[i].id),
    ]),
  ]);
}

void main() {
  test('the writer states a quarter tone gesturally and as a sign', () {
    final mei = scoreToMei(_score());
    expect(mei, contains('accid.ges="nu" accid="1qs"'));
    expect(mei, contains('accid.ges="nd" accid="1qf"'));
    expect(mei, contains('accid.ges="su" accid="3qs"'));
    expect(mei, contains('accid.ges="fd" accid="3qf"'));
  });

  test('a quarter tone round-trips through MEI', () {
    final score = _score();
    expect(scoreFromMei(scoreToMei(score)).measures.single.elements,
        score.measures.single.elements);
  });

  test('every MEI quarter-tone value is read', () {
    for (final (code, microtone) in [
      ('sd', MicrotonalAccidental.halfSharp),
      ('fu', MicrotonalAccidental.halfFlat),
      ('1qs', MicrotonalAccidental.halfSharp),
      ('3qf', MicrotonalAccidental.sesquiFlat),
    ]) {
      final mei = scoreToMei(_score())
          .replaceFirst('accid.ges="nu" accid="1qs"', 'accid="$code"');
      final first =
          scoreFromMei(mei).measures.single.elements.first as NoteElement;
      expect(first.pitches.single.microtone, microtone, reason: code);
    }
  });
}
