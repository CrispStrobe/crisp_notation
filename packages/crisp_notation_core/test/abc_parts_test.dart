// ABC parts: a header `P:AABB` sets the play order of the sections the body's
// `P:A` / `P:B` lines open (ABC 2.1 §3.1.11). The labels were read as text
// only, so a tune played its parts once each, in written order.

import 'package:crisp_notation_core/crisp_notation_core.dart';
import 'package:test/test.dart';

const _tune = '''X:1
T:Parts
P:AABA
M:4/4
L:1/4
K:C
P:A
CDEF|GABc|
P:B
cBAG|FEDC|]
''';

void main() {
  test('the header order and body labels are read', () {
    final score = scoreFromAbc(_tune);
    expect(score.sectionOrder, ['A', 'A', 'B', 'A']);
    expect([for (final m in score.measures) m.sectionLabel],
        ['A', null, 'B', null]);
  });

  test('playback follows the part order', () {
    final score = scoreFromAbc(_tune);
    final bars = {
      for (final note in playbackTimeline(score)) note.measureIndex,
    };
    expect(bars, hasLength(4));
    final order = [
      for (final note in playbackTimeline(score))
        if (note.measureIndex == 0 || note.measureIndex == 2) note.measureIndex,
    ];
    // A A B A: A's first bar three times, B's once, in that order.
    expect(_runs(order), [0, 2, 0]);
    expect(order.where((m) => m == 0).length, 3 * 4);
    expect(order.where((m) => m == 2).length, 4);
  });

  test('without labels in the body the order is ignored', () {
    final score = scoreFromAbc(
        _tune.replaceAll(RegExp(r'^P:[AB]\n', multiLine: true), ''));
    expect(score.sectionOrder, ['A', 'A', 'B', 'A']);
    expect(playbackTimeline(score).length, 16);
  });

  test('groups and counts expand', () {
    Score withOrder(String order) =>
        scoreFromAbc(_tune.replaceFirst('P:AABA', 'P:$order'));
    expect(withOrder('(AB)2A').sectionOrder, ['A', 'B', 'A', 'B', 'A']);
    expect(withOrder('A3.B').sectionOrder, ['A', 'A', 'A', 'B']);
    expect(withOrder('A (B A)2').sectionOrder, ['A', 'B', 'A', 'B', 'A']);
  });

  test('each part unfolds its own repeats', () {
    final score = scoreFromAbc('''X:1
P:BA
M:4/4
L:1/4
K:C
P:A
|:CDEF:|
P:B
cBAG|]
''');
    final bars = [for (final n in playbackTimeline(score)) n.measureIndex];
    expect(_runs(bars), [1, 0]);
    expect(bars.where((m) => m == 0).length, 8);
  });

  test('the order and labels round-trip through the writer', () {
    final score = scoreFromAbc(_tune);
    final abc = scoreToAbc(score);
    expect(abc, contains('P:AABA'));
    final back = scoreFromAbc(abc);
    expect(back.sectionOrder, score.sectionOrder);
    expect([for (final m in back.measures) m.sectionLabel],
        [for (final m in score.measures) m.sectionLabel]);
    expect(playbackTimeline(back).length, playbackTimeline(score).length);
  });
}

/// [values] with consecutive repeats collapsed.
List<int> _runs(List<int> values) => [
      for (var i = 0; i < values.length; i++)
        if (i == 0 || values[i] != values[i - 1]) values[i],
    ];
