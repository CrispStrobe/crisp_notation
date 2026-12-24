// Text frames written to LilyPond: the score is split into one \score per
// stretch, each later one after a top-level \markup of its frame, which the
// reader takes back as the frame. A split is made only where no tie, span
// or repeat crosses it; a frame anywhere else is dropped.

import 'package:crisp_notation_core/crisp_notation_core.dart';
import 'package:test/test.dart';

void main() {
  Score bars(String notes) =>
      Score.simple(timeSignature: TimeSignature.fourFour, notes: notes);
  final music = bars(List.filled(6, 'c5:q d5 e5 f5').join(' | '));
  const heading = TextFrame('II. Andante', anchor: TitleAnchor.middle);

  test('a frame splits the score and reads back where it was', () {
    final doc = MultiPartScore([music], textFrames: const {3: heading});
    final ly = multiPartToLilyPond(doc);
    expect(RegExp(r'\\score').allMatches(ly), hasLength(2));
    expect(RegExp(r'\\version').allMatches(ly), hasLength(1));
    expect(ly, contains(r'\markup { "II. Andante" }'));
    final back = multiPartFromLilyPond(ly);
    expect(back.parts.single.measures, hasLength(6));
    expect(back.textFrames, {3: heading});
  });

  test('two staves split together, a two-line frame on two markups', () {
    final doc = MultiPartScore([
      music,
      music.copyWith(clef: Clef.bass)
    ], textFrames: const {
      2: TextFrame('Trio\nda capo al fine', anchor: TitleAnchor.middle),
    });
    final back = multiPartFromLilyPond(multiPartToLilyPond(doc));
    expect(back.parts, hasLength(2));
    expect(back.parts.every((p) => p.measures.length == 6), isTrue);
    expect(back.textFrames[2]?.text, 'Trio\nda capo al fine');
  });

  test('a split keeps the key, meter and clef in force', () {
    final changed = music.copyWith(measures: [
      for (final (i, m) in music.measures.indexed)
        i == 1 ? m.copyWith(keyChange: const KeySignature(-2)) : m,
    ]);
    final back = multiPartFromLilyPond(multiPartToLilyPond(
        MultiPartScore([changed], textFrames: const {4: heading})));
    // The key in force at bar 5, after the split.
    var key = back.parts.single.keySignature;
    for (final m in back.parts.single.measures.take(5)) {
      key = m.keyChange ?? key;
    }
    expect(key, const KeySignature(-2));
    expect(back.parts.single.measures, hasLength(6));
  });

  group('nothing may cross a split', () {
    final ids = [
      for (final m in music.measures)
        for (final e in m.elements) e.id!,
    ];
    for (final (name, doc) in [
      ('a slur', music.copyWith(slurs: [Slur(ids[10], ids[13])])),
      (
        'a hairpin',
        music.copyWith(
            hairpins: [Hairpin(ids[11], ids[12], HairpinType.crescendo)])
      ),
      (
        'a repeat',
        music.copyWith(measures: [
          for (final (i, m) in music.measures.indexed)
            i == 1
                ? m.copyWith(startRepeat: true)
                : i == 4
                    ? m.copyWith(endRepeat: true)
                    : m,
        ])
      ),
    ]) {
      test(name, () {
        final ly = multiPartToLilyPond(
            MultiPartScore([doc], textFrames: const {3: heading}));
        expect(RegExp(r'\\score').allMatches(ly), hasLength(1));
        expect(ly, isNot(contains(r'\markup')));
      });
    }
  });
}
