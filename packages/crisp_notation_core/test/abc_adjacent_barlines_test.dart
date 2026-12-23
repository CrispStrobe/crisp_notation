import 'package:crisp_notation_core/crisp_notation_core.dart';
import 'package:test/test.dart';

/// Two bar lines with nothing between them — a line ending `|` and the next
/// starting `:|2`, or `|]` then `[|` — close one bar, not an empty one beside
/// it; and a repeat start shares the bar line before it, so a written tune
/// reads back with the bar lines it was written with. (Found sweeping 10,000
/// third-party ABC tunes: an empty bar shifted the endings after it, and
/// `||` + `|:` written as `|||:` lost the double bar on every other pass.)
void main() {
  Score read(String body) => scoreFromAbc('X:1\nM:4/4\nL:1/4\nK:C\n$body\n');
  List<String> played(Score s) => [
        for (final n in playbackTimeline(s))
          if (!n.isRest) '${n.start}',
      ];
  // The bars in the order they play.
  List<int> bars(Score s) => [
        for (final n in playbackTimeline(s)) n.measureIndex,
      ].fold(<int>[],
          (out, i) => out.isNotEmpty && out.last == i ? out : (out..add(i)));

  test('a `:|2` opening a line closes the bar the line before ended', () {
    final s = read('|:CDEF|[1GABc|\nGABc|\n:|2cBAG|]');
    expect(s.measures, hasLength(4));
    expect(s.measures[2].endRepeat, isTrue);
    expect(s.measures[2].volta, 1);
    expect(s.measures[3].volta, 2);
    expect(bars(s), [0, 1, 2, 0, 3]);
  });

  test('`| ||` is a double bar, not an empty bar', () {
    final s = read('CDEF| ||GABc|]');
    expect(s.measures, hasLength(2));
    expect(s.measures.first.barline, BarlineStyle.doubleBar);
  });

  test('`|]` then `[|` keeps the final bar and gives the text to the next', () {
    final s = read('CDEF|]\n"^B"[|GABc|]');
    expect(s.measures, hasLength(2));
    expect(s.measures.first.barline, BarlineStyle.finalBar);
    final first = s.measures.last.elements.first as NoteElement;
    expect(s.annotations.single.elementId, first.id);
  });

  for (final (name, body) in [
    ('double bar', 'CDEF||:GABc:|cBAG|]'),
    ('plain bar', 'CDEF|:GABc:|cBAG|]'),
    ('end and start', '|:CDEF:|:GABc:|cBAG|]'),
  ]) {
    test('a repeat start after a $name writes back the same', () {
      final once = scoreToAbc(read(body));
      final back = scoreFromAbc(once);
      expect(scoreToAbc(back), once);
      expect(back.measures.first.barline, read(body).measures.first.barline);
      expect(played(back), played(read(body)));
    });
  }
}
