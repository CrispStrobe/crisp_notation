// Mid-bar clefs in Humdrum: a `*clef` between data records changes the clef
// at the time it is reached. A spine with a `**dynam` beside it dropped
// them on writing, and one after triplets (`12`) was read and written
// timed by the written values — both found sweeping 7,255 NIFC kern files.

import 'package:crisp_notation_core/crisp_notation_core.dart';
import 'package:test/test.dart';

void main() {
  test('a mid-bar clef survives beside a dynamics spine', () {
    final s = scoreFromKern('''**kern\t**dynam
*clefF4\t*
*M4/4\t*
2r\t.
4r\t.
*clefC4\t*
4G\tp
=\t=
*-\t*-''');
    expect(s.measures.first.inlineClefs,
        [InlineClefChange(Fraction(3, 4), Clef.tenor)]);
    final back = scoreFromKern(scoreToKern(s));
    expect(back.measures.first.inlineClefs, s.measures.first.inlineClefs);
    expect(back.dynamics, hasLength(1));
  });

  test('a mid-bar clef after triplets is timed as they sound', () {
    const text = '''**kern
*clefG2
*M2/4
12c
12d
12e
*clefF4
4G
=
*-''';
    final s = scoreFromKern(text);
    expect(s.measures.first.inlineClefs,
        [InlineClefChange(Fraction(1, 4), Clef.bass)]);
    final once = scoreToKern(s);
    expect(scoreFromKern(once).measures.first.inlineClefs,
        s.measures.first.inlineClefs);
    expect(scoreToKern(scoreFromKern(once)), once);
  });
}
