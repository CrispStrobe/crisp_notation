// Endings on a D.C./D.S. return: only the last is played.
//
// Repeats are not taken again after a D.C. or D.S., but the endings still
// stand in the music. Playback used to run straight through them, so the
// return played the first ending AND the second.

import 'package:crisp_notation_core/crisp_notation_core.dart';
import 'package:test/test.dart';

List<String> orderOf(String notes, Map<int, NavigationMark> marks) {
  final base =
      Score.simple(timeSignature: TimeSignature.fourFour, notes: notes);
  final measures = [
    for (var i = 0; i < base.measures.length; i++)
      marks[i] == null
          ? base.measures[i]
          : base.measures[i].copyWith(navigation: marks[i]),
  ];
  return playbackTimeline(base.copyWith(measures: measures))
      .map((n) => n.elementId)
      .toList();
}

void main() {
  test('D.C. takes only the second ending on the return', () {
    // |: a [1. b :| [2. c | d D.C.  →  a b a c d | a c d
    expect(
        orderOf(
            '!repeat a4:w | !volta=1 b4:w !endrepeat | !volta=2 c4:w | d4:w',
            {3: NavigationMark.daCapo}),
        ['e0', 'e1', 'e0', 'e2', 'e3', 'e0', 'e2', 'e3']);
  });

  test('D.S. al Fine passes over the first ending too', () {
    // a | segno b [1. c :| [2. d Fine | e D.S. al Fine
    expect(
        orderOf(
            'a4:w | !repeat b4:w | !volta=1 c4:w !endrepeat | '
            '!volta=2 d4:w | e4:w',
            {
              1: NavigationMark.segno,
              3: NavigationMark.fine,
              4: NavigationMark.dalSegnoAlFine,
            }),
        ['e0', 'e1', 'e2', 'e1', 'e3', 'e4', 'e1', 'e3']);
  });

  test('an ending taken on several passes is passed over unless last', () {
    final base = Score.simple(
      timeSignature: TimeSignature.fourFour,
      notes: '!repeat a4:w | !volta=1 b4:w !endrepeat | !volta=3 c4:w | d4:w',
    );
    final score = base.copyWith(measures: [
      base.measures[0],
      base.measures[1].copyWith(voltaNumbers: [1, 2]),
      base.measures[2],
      base.measures[3].copyWith(navigation: NavigationMark.daCapo),
    ]);
    expect(playbackTimeline(score).map((n) => n.elementId).toList(),
        ['e0', 'e1', 'e0', 'e1', 'e0', 'e2', 'e3', 'e0', 'e2', 'e3']);
  });

  test('a section with no endings still plays straight through', () {
    expect(
        orderOf('!repeat a4:w !endrepeat | b4:w', {1: NavigationMark.daCapo}),
        ['e0', 'e0', 'e1', 'e0', 'e1']);
  });
}
