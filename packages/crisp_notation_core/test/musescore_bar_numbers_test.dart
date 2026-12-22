// MuseScore bar numbers: `<noOffset>` shifts a bar's number and the count
// after it, `<irregular>` leaves a bar out of the count. Both were ignored,
// so a score restarting at a movement or skipping a bar renumbered 1..n.

import 'package:crisp_notation_core/crisp_notation_core.dart';
import 'package:test/test.dart';

Score bars(int count) => Score.simple(
      timeSignature: TimeSignature.fourFour,
      notes: List.filled(count, 'c5:w').join(' | '),
    );

List<int?> numbers(Score score) =>
    [for (var i = 0; i < score.measures.length; i++) score.barNumberAt(i)];

void main() {
  test('a plain score reads back with no overrides', () {
    final back = scoreFromMscx(scoreToMscx(bars(4)));
    expect(back.measures.map((m) => m.number), everyElement(isNull));
    expect(numbers(back), [1, 2, 3, 4]);
  });

  test('a restart at 1 round-trips as <noOffset>', () {
    final base = bars(4);
    final score = base.copyWith(measures: [
      ...base.measures.take(2),
      base.measures[2].copyWith(number: 1),
      base.measures[3],
    ]);
    final mscx = scoreToMscx(score);
    expect(mscx, contains('<noOffset>-2</noOffset>'));
    final back = scoreFromMscx(mscx);
    expect(numbers(back), [1, 2, 1, 2]);
    expect(back.measures.map((m) => m.number), [null, null, 1, null]);
  });

  test('a jump forward round-trips', () {
    final base = bars(3);
    final score = base.copyWith(measures: [
      base.measures[0].copyWith(number: 10),
      ...base.measures.skip(1)
    ]);
    expect(numbers(scoreFromMscx(scoreToMscx(score))), [10, 11, 12]);
  });

  test('an irregular bar is left out of the count', () {
    // Mark the middle bar irregular, as MuseScore writes it.
    final parts = scoreToMscx(bars(3)).split('<Measure>');
    expect(parts.length, greaterThanOrEqualTo(4));
    final marked = [
      parts[0],
      parts[1],
      '\n        <irregular>1</irregular>${parts[2]}',
      ...parts.skip(3),
    ].join('<Measure>');
    final back = scoreFromMscx(marked);
    expect(back.measures[1].pickup, isTrue);
    expect(numbers(back), [1, null, 2]);
  });

  test('a pickup is written irregular and stays unnumbered', () {
    final score = Score.simple(
        timeSignature: TimeSignature.fourFour, notes: 'g4:q | c5:w | d5:w');
    final mscx = scoreToMscx(score);
    expect(mscx, contains('<irregular>1</irregular>'));
    expect(numbers(scoreFromMscx(mscx)), [null, 1, 2]);
  });
}
