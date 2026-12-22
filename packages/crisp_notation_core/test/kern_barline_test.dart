// Humdrum barline signifiers (https://www.humdrum.org/rep/barlines/): `!`
// heavy, `"` dotted, `'` partial (mid-staff), `` ` `` tick, combined `!|`
// heavy-light. kern wrote them all as plain bars.

import 'package:crisp_notation_core/crisp_notation_core.dart';
import 'package:test/test.dart';

void main() {
  test('barline styles round-trip through kern', () {
    const styles = [
      BarlineStyle.heavy,
      BarlineStyle.reverseFinal,
      BarlineStyle.dotted,
      BarlineStyle.short,
      BarlineStyle.tick,
      BarlineStyle.doubleBar,
    ];
    final base = Score.simple(
      timeSignature: TimeSignature.fourFour,
      notes: List.filled(styles.length + 1, 'c5:w').join(' | '),
    );
    final score = base.copyWith(measures: [
      for (var i = 0; i < base.measures.length; i++)
        i < styles.length
            ? base.measures[i].copyWith(barline: styles[i])
            : base.measures[i],
    ]);
    final kern = scoreToKern(score);
    for (final token in ['=!', '=!|', '="', "='", '=`']) {
      expect(kern.split('\n').map((l) => l.replaceAll(RegExp(r'\d'), '')),
          contains(token));
    }
    final back = scoreFromKern(kern);
    expect(
        [for (final m in back.measures.take(styles.length)) m.barline], styles);
  });

  test('dashed has no Humdrum sign and stays a plain bar', () {
    final base = Score.simple(
        timeSignature: TimeSignature.fourFour, notes: 'c5:w | d5:w');
    final score = base.copyWith(measures: [
      base.measures.first.copyWith(barline: BarlineStyle.dashed),
      base.measures.last,
    ]);
    expect(scoreFromKern(scoreToKern(score)).measures.first.barline,
        BarlineStyle.normal);
  });
}
