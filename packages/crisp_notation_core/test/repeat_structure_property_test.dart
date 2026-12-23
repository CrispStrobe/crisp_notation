// Repeat structure survives every codec: random bars with a repeated section
// (sometimes with first/second endings, the second sometimes opening a repeat
// of its own, sometimes played three times) and a closing D.C. must PLAY the same after a round trip — the same number of
// notes at the same onsets.
//
// A count above two needs a format that can say it: MusicXML (`times`),
// MuseScore (`<endRepeat>`), LilyPond (`\repeat volta N`), Humdrum (the
// section listed N times in `*>[…]`), ABC (`|::` … `::|`, a colon per pass)
// and MEI (the section listed N times in `<expansion plist>`, written only
// when there are no endings).

import 'dart:math';

import 'package:crisp_notation_core/crisp_notation_core.dart';
import 'package:test/test.dart';

Score _generate(Random r, {required bool counted, bool endings = true}) {
  final bars = 4 + r.nextInt(6);
  final base = Score.simple(
    timeSignature: TimeSignature.fourFour,
    notes:
        [for (var i = 0; i < bars; i++) 'c${4 + r.nextInt(2)}:w'].join(' | '),
  );
  final ms = [...base.measures];
  final start = r.nextInt(bars - 2);
  final end = start + 1 + r.nextInt(min(3, bars - start - 1));
  final times = counted && r.nextInt(3) == 0 ? 3 : null;
  ms[start] = ms[start].copyWith(startRepeat: true);
  if (r.nextBool() && end + 1 < bars && (endings || times == null)) {
    ms[end] = ms[end].copyWith(volta: 1, endRepeat: true, repeatTimes: times);
    ms[end + 1] = ms[end + 1].copyWith(volta: 2);
    // Sometimes the second ending opens a repeat of its own.
    if (r.nextInt(3) == 0 && end + 2 < bars) {
      final close = end + 1 + r.nextInt(min(2, bars - end - 2));
      ms[end + 1] = ms[end + 1].copyWith(startRepeat: true);
      ms[close] = ms[close].copyWith(endRepeat: true);
    }
  } else {
    ms[end] = ms[end].copyWith(endRepeat: true, repeatTimes: times);
  }
  final last = bars - 1;
  if (r.nextInt(3) == 0 && ms[last].volta == null && !ms[last].endRepeat) {
    ms[last] = ms[last].copyWith(navigation: NavigationMark.daCapo);
  }
  return base.copyWith(measures: ms);
}

List<String> _played(Score s) => [
      for (final n in playbackTimeline(s))
        if (!n.isRest) '${n.start}',
    ];

void main() {
  final codecs =
      <String, (String Function(Score), Score Function(String), bool)>{
    'MusicXML': (scoreToMusicXml, (x) => scoreFromMusicXml(x), true),
    'MuseScore': (scoreToMscx, (x) => scoreFromMscx(x), true),
    'LilyPond': (scoreToLilyPond, (x) => scoreFromLilyPond(x), true),
    'MEI': (scoreToMei, (x) => scoreFromMei(x), false),
    'kern': (scoreToKern, (x) => scoreFromKern(x), true),
    'ABC': (scoreToAbc, (x) => scoreFromAbc(x), true),
  };
  for (final MapEntry(key: name, value: (write, read, endings))
      in codecs.entries) {
    test('$name plays repeats, endings and D.C. as written', () {
      for (var seed = 0; seed < 200; seed++) {
        final score = _generate(Random(seed), counted: true, endings: endings);
        expect(_played(read(write(score))), _played(score),
            reason: 'seed $seed');
      }
    });
  }
}
