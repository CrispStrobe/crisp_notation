// LilyPond figured bass in `\figuremode` spelling: an accidental after its
// number (`6+`, `7-`, `6!`), alone as `_+`/`_-`/`_!`, and a slashed figure
// `6\\`. The writer copied the model's `#`/`b`/`n` into the block — not
// figure-mode syntax, and `#` starts Scheme — and the reader's lexer took
// `-`, `_` and `\` for articulations, directions and commands (`7->` even
// closed the stack as an accent).

import 'package:crisp_notation_core/crisp_notation_core.dart';
import 'package:test/test.dart';

Score _withFigures(List<List<String>> figures) {
  final base = Score.simple(
      timeSignature: TimeSignature.fourFour,
      notes: 'c3:q d3 e3 f3 | g3:q a3 b3 c4');
  final ids = [
    for (final m in base.measures)
      for (final e in m.elements) e.id!
  ];
  return base.copyWith(figuredBass: [
    for (var i = 0; i < figures.length; i++) FiguredBass(ids[i], figures[i]),
  ]);
}

void main() {
  const figures = [
    ['#'], ['b'], ['n'], ['6', '#'], ['#6'], ['b7'], [r'6\'], ['n6', '4'], //
  ];

  test('the writer spells figures for figure mode', () {
    final ly = scoreToLilyPond(_withFigures(figures));
    expect(
        ly, contains(r'<_+>4 <_->4 <_!>4 <6 _+>4 <6+>4 <7->4 <6\\>4 <6! 4>4'));
  });

  test('figures round-trip through LilyPond', () {
    final back = scoreFromLilyPond(scoreToLilyPond(_withFigures(figures)));
    expect(back.figuredBass.map((f) => f.figures), figures);
  });

  test('a hand-written figure track reads in the model spelling', () {
    final score = scoreFromLilyPond(r'''
<<
  \new Staff { \clef bass c4 d e f }
  \new FiguredBass \figuremode { <6+ 4>4 <7->4 <_!>4 <5>4 }
>>''');
    expect(score.figuredBass.map((f) => f.figures), [
      ['#6', '4'],
      ['b7'],
      ['n'],
      ['5'],
    ]);
  });

  test('notes outside figure mode keep their forced accidentals', () {
    final score = scoreFromLilyPond(r"{ \time 4/4 <c'! e'>4 f'!4 g'2 }");
    final notes =
        score.measures.single.elements.whereType<NoteElement>().toList();
    expect(notes.first.pitches, hasLength(2));
    expect(notes.first.showAccidental, isTrue);
  });
}
