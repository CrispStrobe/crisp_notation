// MuseScore vertical frames (`<VBox>`) between bars — a movement's title,
// a note to the performer — read as MultiPartScore.textFrames and are
// written back before their bar. The frame before the first bar is the
// title block, which the metadata carries.

import 'package:crisp_notation_core/crisp_notation_core.dart';
import 'package:test/test.dart';

void main() {
  final music = Score.simple(
      timeSignature: TimeSignature.fourFour,
      notes: List.filled(6, 'c5:q d5 e5 f5').join(' | '));
  const frame = TextFrame('II. Andante\nsempre legato',
      size: 1.5, anchor: TitleAnchor.middle);
  final doc = MultiPartScore([music], textFrames: const {3: frame});

  test('a frame is written as a VBox before its bar', () {
    final mscx = multiPartToMscx(doc);
    expect(RegExp('<VBox>').allMatches(mscx), hasLength(1));
    final before = mscx.substring(0, mscx.indexOf('<VBox>'));
    expect(RegExp(r'<Measure\b').allMatches(before), hasLength(3));
    expect(mscx, contains('<text>II. Andante</text>'));
  });

  test('and read back above the same bar', () {
    final back = multiPartScoreFromMscx(multiPartToMscx(doc));
    expect(back.parts.single.measures, hasLength(6));
    expect(back.textFrames, {3: frame});
  });

  test('a file without frames has none', () {
    expect(
        multiPartScoreFromMscx(multiPartToMscx(MultiPartScore([music])))
            .textFrames,
        isEmpty);
  });
}
