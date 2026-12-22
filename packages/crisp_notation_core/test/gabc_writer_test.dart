import 'package:crisp_notation_core/crisp_notation_core.dart';
import 'package:test/test.dart';

/// GABC export (`scoreToGabc`), checked by reading it back with
/// `scoreFromGabc`.
const _kyrie = 'name:Kyrie;\n%%\n'
    '(c4) KY(f)ri(gh)e(g.) (:) e(h)lé(ji)i(h)son.(g.) (::)';

void main() {
  test('a read chant writes back to the same score', () {
    final score = scoreFromGabc(_kyrie);
    final gabc = scoreToGabc(score, name: 'Kyrie');
    expect(gabc, startsWith('name:Kyrie;\n%%\n(c4)'));
    expect(gabc.trimRight(), endsWith('(::)'));
    expect(scoreFromGabc(gabc), score);
  });

  test('syllables hyphenate within a word and break between words', () {
    final score =
        scoreFromGabc('%%\n(c4) Al(f)le(g)lu(h)ia.(g) Dó(h)mi(g)ne(f)');
    final back = scoreFromGabc(scoreToGabc(score));
    expect([
      for (final l in back.lyrics) (l.text, l.hyphenToNext)
    ], [
      for (final l in score.lyrics) (l.text, l.hyphenToNext),
    ]);
    expect(back.lyrics.map((l) => l.hyphenToNext),
        [true, true, true, false, true, true, false]);
  });

  test('a melisma stays in its syllable', () {
    final gabc = scoreToGabc(scoreFromGabc('%%\n(c4) A(fgh)men.(g)'));
    expect(gabc, contains('A(fgh)'));
  });

  test('accidentals are stated once per bar', () {
    final score = scoreFromGabc('%%\n(c4) t(bxb)(b) (:) u(b)');
    final gabc = scoreToGabc(score);
    expect(gabc, contains('t(bxbb)'));
    final back = scoreFromGabc(gabc);
    final alters = [
      for (final m in back.measures)
        for (final e in m.elements.whereType<NoteElement>())
          e.pitches.first.alter,
    ];
    expect(alters, [-1, -1, 0]);
  });

  test('a flat clef signature comes back as written flats', () {
    final score = scoreFromGabc('%%\n(cb3) t(e)(f)');
    expect(scoreFromGabc(scoreToGabc(score)), score);
  });

  test('the clef is one that holds the melody', () {
    // Too high for c4 (C6 is past its `m`): c2 holds G5–C6 as j–m.
    final score = Score.simple(notes: 'g5:e a5 b5 c6');
    final gabc = scoreToGabc(score);
    expect(gabc, contains('(c2)(jklm)'));
    final back = scoreFromGabc(gabc);
    expect([
      for (final e in back.measures.first.elements.cast<NoteElement>())
        e.pitches.first,
    ], [
      for (final e in score.measures.first.elements.cast<NoteElement>())
        e.pitches.first,
    ]);
  });

  test('rests are left out and quarter notes carry a mora', () {
    final score = Score.simple(notes: 'c4:q r:e d4:e');
    expect(scoreToGabc(score), contains('(c4)(c.d)'));
  });

  test('a bar spanning more than thirteen letters cannot be written', () {
    expect(() => scoreToGabc(Score.simple(notes: 'c3:e c6:e')),
        throwsFormatException);
  });
}
