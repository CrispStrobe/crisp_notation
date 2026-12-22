// ABC 2.1 §4.14's default shorthands `O` (coda) and `S` (segno), a written
// `!roll!`, and a mid-tune `U:` that holds for every voice.

import 'package:crisp_notation_core/crisp_notation_core.dart';
import 'package:test/test.dart';

Score tune(String body, {String header = ''}) =>
    scoreFromAbc('X:1\nM:4/4\nL:1/4\n${header}K:C\n$body\n');

void main() {
  test('S marks a segno and O a coda', () {
    final score = tune('SCDEF|GABc|OcBAG|]');
    expect(score.measures.map((m) => m.navigation),
        [NavigationMark.segno, null, NavigationMark.coda]);
  });

  test('U: can still redefine S and O', () {
    final score = tune('SCDEF|OGABc|]', header: 'U:S=!trill!\nU:O=!nil!\n');
    expect(score.measures.map((m) => m.navigation), [null, null]);
    final first = score.measures.first.elements.first as NoteElement;
    expect(first.ornament, Ornament.trill);
  });

  test('!roll! reads as ~ does', () {
    final written = tune('!roll!C D E F|]').measures.first.elements.first;
    final short = tune('~C D E F|]').measures.first.elements.first;
    expect((written as NoteElement).ornament, Ornament.turn);
    expect(written.ornament, (short as NoteElement).ornament);
  });

  test('a mid-tune U: holds for every voice from there on', () {
    final system = staffSystemFromAbc('X:1\nM:4/4\nL:1/4\nK:C\n'
        'V:1\nCDEF|\nV:2\nC,D,E,F,|\n'
        'U:W=!trill!\n'
        'V:1\nWCDEF|]\nV:2\nWC,D,E,F,|]\n');
    for (final staff in system.staves) {
      final opening = staff.measures.first.elements.first as NoteElement;
      final later = staff.measures[1].elements.first as NoteElement;
      expect(opening.ornament, isNull);
      expect(later.ornament, Ornament.trill);
    }
  });

  test('a voice that starts after the U: takes it too', () {
    final system = staffSystemFromAbc('X:1\nM:4/4\nL:1/4\nK:C\n'
        'V:1\nCDEF|\nU:W=!trill!\nV:2\nWC,D,E,F,|]\n');
    final late = system.staves[1].measures.first.elements.first as NoteElement;
    expect(late.ornament, Ornament.trill);
  });

  test('[| is a thick-thin bar line', () {
    final score = tune('CDEF[|GABc|]');
    expect(score.measures.first.barline, BarlineStyle.reverseFinal);
    expect(scoreToAbc(score), contains('[|'));
    expect(scoreFromAbc(scoreToAbc(score)).measures.first.barline,
        BarlineStyle.reverseFinal);
  });
}
