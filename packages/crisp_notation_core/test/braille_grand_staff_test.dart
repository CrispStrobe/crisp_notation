// Braille keyboard music: a grand staff's two hands as section-by-section
// parallels, the right hand (⠨⠜) over the left (⠸⠜), a few bars at a time.
// Before, a braced piano part came out as two unrelated parts in turn.

import 'package:crisp_notation_core/crisp_notation_core.dart';
import 'package:test/test.dart';

void main() {
  final rh = Score.simple(
      timeSignature: TimeSignature.threeFour,
      notes: 'e5:q d5 c5 | d5:h. | e5:q f5 g5 | c5:h. | g5:q a5 b5 | c6:h.');
  final lh = Score.simple(
          timeSignature: TimeSignature.threeFour,
          notes: 'c3:h. | g2:h. | c3:h. | e3:h. | g3:h. | c3:h.')
      .copyWith(clef: Clef.bass);

  test('parallels of four bars, each line restating its octave', () {
    expect(
        grandStaffToBraille(rh, lh),
        '⠼⠉⠲\n'
        '\n'
        '⠼⠁ ⠨⠜⠨⠫⠱⠹ ⠕⠄ ⠫⠻⠳ ⠝⠄\n'
        '⠸⠜⠸⠝⠄ ⠘⠗⠄ ⠸⠝⠄ ⠏⠄\n'
        '\n'
        '⠼⠑ ⠨⠜⠨⠳⠪⠺ ⠝⠄\n'
        '⠸⠜⠸⠗⠄ ⠝⠄');
  });

  test('bar over bar: each left-hand bar under its right-hand bar', () {
    final up = Score.simple(
        timeSignature: TimeSignature.threeFour,
        notes: 'e5:q d5 c5 | d5:h. | e5:e f5 g5 a5 b5 c6 | c5:h.');
    final down = Score.simple(
            timeSignature: TimeSignature.threeFour,
            notes: 'c3:h. | g2:q b2 d3 | c3:h. | e3:h.')
        .copyWith(clef: Clef.bass);
    final [_, _, right, left] =
        grandStaffToBraille(up, down, barOverBar: true).split('\n');
    expect(right, '⠼⠁ ⠨⠜⠨⠫⠱⠹ ⠕⠄   ⠋⠛⠓⠊⠚⠙ ⠨⠝⠄');
    expect(left, '   ⠸⠜⠸⠝⠄  ⠘⠳⠺⠱ ⠝⠄     ⠏⠄');
    // Every bar starts in the same column on both lines (the right hand's
    // line opens with the bar number).
    List<int> starts(String line) => [
          for (final m in RegExp(r'(?<=^| )[^ ]').allMatches(line)) m.start,
        ];
    expect(starts(left), starts(right).skip(1));
  });

  test('a parallel opening on a key change writes it there', () {
    final up = rh.copyWith(measures: [
      for (final (i, m) in rh.measures.indexed)
        i == 4 ? m.copyWith(keyChange: const KeySignature(1)) : m,
    ]);
    final lines = grandStaffToBraille(up, lh, barsPerParallel: 4).split('\n');
    // One sharp (⠩) opens the second parallel's right hand.
    expect(lines[5], startsWith('⠼⠑ ⠨⠜⠩'));
  });

  test('a braced pair in a document is one keyboard section', () {
    final doc = MultiPartScore([
      Score.simple(notes: 'g4:w')
          .copyWith(metadata: const ScoreMetadata(instrument: 'Voice')),
      rh.copyWith(metadata: const ScoreMetadata(instrument: 'Piano')),
      lh,
    ], brackets: const [
      StaffBracket(1, 2, kind: StaffBracketKind.brace)
    ]);
    final text = multiPartToBraille(doc);
    expect(text, startsWith('Voice\n'));
    expect(text, contains('\n\nPiano\n⠼⠉⠲\n\n⠼⠁ ⠨⠜'));
    expect(text, isNot(contains('Part 3')));
  });

  test('the staves must share their bars', () {
    expect(() => grandStaffToBraille(rh, Score.simple(notes: 'c3:w')),
        throwsArgumentError);
  });

  group('brailleLines', () {
    test('breaks between bars and indents run-over lines', () {
      expect(
          brailleLines('⠁⠁⠁ ⠃⠃⠃ ⠉⠉⠉ ⠙⠙⠙', width: 8), '⠁⠁⠁ ⠃⠃⠃\n  ⠉⠉⠉\n  ⠙⠙⠙');
    });

    test('divides a bar longer than a line with the music hyphen', () {
      expect(brailleLines('⠁⠃⠉⠙⠑⠋⠛⠓⠊⠚', width: 6, runoverIndent: 0),
          '⠁⠃⠉⠙⠑⠐\n⠋⠛⠓⠊⠚');
    });

    test('keeps existing line breaks and blank lines', () {
      final text = grandStaffToBraille(rh, lh);
      expect(brailleLines(text), text);
      for (final line in brailleLines(text, width: 12).split('\n')) {
        expect(line.length, lessThanOrEqualTo(12));
      }
    });
  });

  group('braillePages', () {
    final music = List.filled(30, '⠁⠃⠉ ⠙⠑⠋').join('\n');

    test('numbers each page at the right of its top line', () {
      final pages = braillePages(music, linesPerPage: 10).split('\n\f');
      expect(pages, hasLength(4)); // 9 music lines a page, 30 lines
      for (final (i, page) in pages.indexed) {
        final lines = page.split('\n');
        expect(lines.first, endsWith(i == 0 ? '⠼⠁' : '⠼${'⠁⠃⠉⠙'[i]}'));
        expect(lines.first.length, 40);
        expect(lines.length, i < 3 ? 10 : 4);
      }
    });

    test('centres the running head on every page', () {
      final top = braillePages(music, linesPerPage: 10, runningHead: 'abc')
          .split('\n')
          .first;
      expect(top.trim(), startsWith('⠁⠃⠉'));
      final left = top.indexOf('⠁');
      expect(left, inInclusiveRange(17, 19));
    });

    test('a page needs a line for its music', () {
      expect(() => braillePages(music, linesPerPage: 1), throwsArgumentError);
    });
  });
}
