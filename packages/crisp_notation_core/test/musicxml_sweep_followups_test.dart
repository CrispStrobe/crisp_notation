// Found sweeping 1,686 corpus MusicXML files through a MusicXML round trip:
//
// - wedges (and octave shifts, glissandos, trill lines, portamentos) were
//   numbered by list position, `i % 6 + 1`, so a long hairpin and the sixth
//   one after it shared a number and the second read back over the first;
// - an elision group's hyphen was written from its first syllable while the
//   reader gives it to the last, so it was lost on a second round trip.

import 'package:crisp_notation_core/crisp_notation_core.dart';
import 'package:test/test.dart';

void main() {
  test('a long hairpin keeps its own number while others come and go', () {
    final base =
        Score.simple(notes: List.filled(10, 'c4:q d4:q e4:q f4:q').join(' | '));
    final ids = [
      for (final m in base.measures)
        for (final e in m.elements) e.id!
    ];
    final hairpins = [
      // Short ones before, during and after a long one, which is the
      // seventh in the list (and so shared the first's number).
      for (var k = 0; k < 6; k++)
        Hairpin(ids[k * 4 + 1], ids[k * 4 + 2], HairpinType.crescendo),
      Hairpin(ids[0], ids[30], HairpinType.diminuendo),
      // One starting on the note where the long one ends.
      Hairpin(ids[30], ids[33], HairpinType.crescendo),
    ];
    final score = base.copyWith(hairpins: hairpins);
    final back = scoreFromMusicXml(scoreToMusicXml(score));
    expect(back.hairpins.toSet(), hairpins.toSet());
  });

  test('an elision group keeps its hyphen over two round trips', () {
    final base = Score.simple(notes: 'c4:h d4:h');
    final [a, b] = [for (final e in base.measures.first.elements) e.id!];
    final score = base.copyWith(lyrics: [
      Lyric(a, 'lu', hyphenToNext: true, verse: 1),
      Lyric(a, 'lu', verse: 1),
      Lyric(b, 'li', verse: 1),
    ]);
    final once = scoreToMusicXml(score);
    expect(once, contains('<syllabic>begin</syllabic>'));
    expect(scoreToMusicXml(scoreFromMusicXml(once)), once);
  });
}
