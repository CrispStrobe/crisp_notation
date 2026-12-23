// A top-level \markup between two pieces of a LilyPond file — a movement's
// heading — reads as a text frame above the later piece's first bar.

import 'package:crisp_notation_core/crisp_notation_core.dart';
import 'package:test/test.dart';

void main() {
  const ly = r'''
\header { title = "Suite" }
\score { { c'1 d'1 e'1 } }
\markup { \bold "II." Andante }
\score { { f'1 g'1 } }
\markup { \italic { III. Presto } }
\score { { a'1 } }
''';

  test('markups between pieces stand above the next piece', () {
    final doc = multiPartFromLilyPond(ly);
    expect(doc.parts.first.measures, hasLength(6));
    expect(doc.textFrames, {
      3: const TextFrame('II. Andante', anchor: TitleAnchor.middle),
      5: const TextFrame('III. Presto', anchor: TitleAnchor.middle),
    });
  });

  test('a markup before the first piece is not a frame', () {
    expect(multiPartFromLilyPond(r'''\markup { Preface }
\score { { c'1 } }''').textFrames, isEmpty);
  });

  test('one piece read alone has none', () {
    expect(multiPartFromLilyPond(ly, piece: 1).textFrames, isEmpty);
  });
}
