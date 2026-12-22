// Braille full-measure in-accord: a bar's second (third, fourth) voice
// follows the first after the in-accord sign ⠣⠜. Only voice 1 was written,
// so a two-voice bar lost its lower part.

import 'package:crisp_notation_core/crisp_notation_core.dart';
import 'package:test/test.dart';

String bars(String notes) => scoreToBraille(
    Score.simple(timeSignature: TimeSignature.fourFour, notes: notes));

void main() {
  test('a second voice follows the first after the in-accord sign', () {
    // ⠨⠏⠏ two half-note E5s; ⠣⠜; ⠨⠽ a whole C5 with its own octave mark.
    expect(bars('e5:h e5:h ; c5:w'), '⠼⠙⠲ ⠨⠏⠏⠣⠜⠨⠽');
  });

  test('the next bar restates its octave after in-accord parts', () {
    expect(bars('e5:h e5:h ; c5:w | f5:w'), endsWith('⠣⠜⠨⠽ ⠨⠿'));
  });

  test('accidentals hold only within their part', () {
    // F♯ in voice 1 does not carry to voice 2's F, which is natural in C
    // and needs no sign; voice 2's own sharp is written.
    final cells = bars('f#5:h f#5:h ; f5:h f#5:h');
    final parts = cells.split('⠣⠜');
    expect(parts, hasLength(2));
    expect('⠩'.allMatches(parts[0]), hasLength(1)); // sharp once in voice 1
    expect('⠩'.allMatches(parts[1]), hasLength(1)); // and once in voice 2
    expect(parts[1], isNot(startsWith('⠡'))); // no natural on its first F
  });

  test('three voices take two in-accord signs', () {
    expect('⠣⠜'.allMatches(bars('e5:w ; c5:w ; g4:w')), hasLength(2));
  });

  test('a single-voice score is unchanged', () {
    expect(bars('c5:q d5 e5 f5'), isNot(contains('⠣⠜')));
  });

  test('chords and rests in a second voice', () {
    final cells = bars('e5:w ; r:h c4+e4:h');
    final lower = cells.split('⠣⠜')[1];
    expect(lower, startsWith('⠥')); // a half rest
    expect(lower, contains('⠐')); // the chord's first note has an octave mark
    expect(lower, endsWith('⠬')); // and a third interval
  });
}
