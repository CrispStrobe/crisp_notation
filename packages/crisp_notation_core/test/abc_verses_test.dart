// ABC lyric verses: `w:` lines straight after one another under the same
// music are successive verses (as abcjs and abcm2ps read them). Every `w:`
// line was flowed into verse 1, and the writer wrote verse 1 only.

import 'package:crisp_notation_core/crisp_notation_core.dart';
import 'package:test/test.dart';

void main() {
  test('consecutive w: lines are verses', () {
    final s = scoreFromAbc('X:1\nM:4/4\nL:1/4\nK:C\nCDEF|\n'
        'w:one two three four\nw:five six se-ven\n');
    expect([
      for (final l in s.lyrics) (l.verse, l.text)
    ], [
      (1, 'one'), (1, 'two'), (1, 'three'), (1, 'four'), //
      (2, 'five'), (2, 'six'), (2, 'se'), (2, 'ven'),
    ]);
  });

  test('w: lines under successive music lines continue one verse', () {
    final s = scoreFromAbc('X:1\nM:4/4\nL:1/4\nK:C\nCDEF|\nw:a b c d\n'
        'GABc|\nw:e f g h\n');
    expect(s.lyrics.map((l) => l.verse).toSet(), {1});
    expect(s.lyrics, hasLength(8));
  });

  test('verses round-trip through the writer', () {
    final base = Score.simple(
        timeSignature: TimeSignature.fourFour, notes: 'c5:q d5 e5 f5');
    final ids = [for (final e in base.measures.single.elements) e.id!];
    final score = base.copyWith(lyrics: [
      Lyric(ids[0], 'Ky', hyphenToNext: true),
      Lyric(ids[1], 'ri'),
      Lyric(ids[0], 'Glo', verse: 2, hyphenToNext: true),
      Lyric(ids[2], 'ri', verse: 2),
      Lyric(ids[3], 'a', verse: 3),
    ]);
    final abc = scoreToAbc(score);
    expect(RegExp(r'^w:', multiLine: true).allMatches(abc), hasLength(3));
    expect(scoreFromAbc(abc).lyrics, score.lyrics);
  });
}
