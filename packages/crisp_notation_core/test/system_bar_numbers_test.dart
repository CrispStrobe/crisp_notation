import 'dart:convert';
import 'dart:io';

import 'package:crisp_notation_core/crisp_notation_core.dart';
import 'package:test/test.dart';

/// The bar number at a system's start comes from `Score.barNumberAt`. It was
/// `firstMeasure + 1`, so after a pickup every system read one too high, and
/// a bar that states its own number (`Measure.number`) was ignored.
late final LayoutSettings settings;

const _bars = 'c5:q d5 e5 f5 | g5:q a5 b5 c6 | c6:q b5 a5 g5 | f5:q e5 d5 c5 | '
    'e5:q f5 g5 a5 | b5:q a5 g5 f5 | e5:q d5 c5 d5 | c5:w';

Score withPickup() {
  final score = Score.simple(
      timeSignature: TimeSignature.fourFour, notes: 'g4:q | $_bars');
  expect(score.measures.first.pickup, isTrue);
  return score;
}

void main() {
  setUpAll(() {
    final source = File('../crisp_notation/assets/smufl/bravura_metadata.json')
        .readAsStringSync();
    settings = LayoutSettings(
        metadata:
            SmuflMetadata.fromJson(jsonDecode(source) as Map<String, Object?>));
  });

  test('a wrapped score numbers its systems by barNumberAt', () {
    final score = withPickup();
    final wrapped = layoutSystems(score, settings, maxWidth: 40);
    expect(wrapped.systems.length, greaterThan(1));
    expect(wrapped.systems.first.firstBarNumber, isNull); // the pickup
    for (final system in wrapped.systems.skip(1)) {
      expect(system.firstBarNumber, score.barNumberAt(system.firstMeasure));
      expect(system.firstBarNumber, system.firstMeasure); // one less
    }
  });

  test('a stated bar number carries into the systems after it', () {
    final base =
        Score.simple(timeSignature: TimeSignature.fourFour, notes: _bars);
    final score = base.copyWith(measures: [
      base.measures.first.copyWith(number: 10),
      ...base.measures.skip(1),
    ]);
    final wrapped = layoutSystems(score, settings, maxWidth: 40);
    expect(wrapped.systems.first.firstBarNumber, 10);
    for (final system in wrapped.systems.skip(1)) {
      expect(system.firstBarNumber, 10 + system.firstMeasure);
    }
  });

  test('a wrapped grand staff numbers by its upper staff', () {
    final upper = withPickup();
    final lower = Score.simple(
      clef: Clef.bass,
      timeSignature: TimeSignature.fourFour,
      notes: 'r:q | c3:h e3 | g3:h c4 | e3:h c3 | g2:h c3 | '
          'c3:h g3 | e3:h c3 | g3:h g2 | c3:w',
    );
    final wrapped = layoutGrandStaffSystems(
        GrandStaff(upper: upper, lower: lower), settings,
        maxWidth: 40);
    expect(wrapped.systems.length, greaterThan(1));
    for (final system in wrapped.systems) {
      expect(system.firstBarNumber, upper.barNumberAt(system.firstMeasure));
    }
  });

  test('SVG prints the system numbers of a score with a pickup', () {
    final document = StaffSystem([withPickup()]);
    final wrapped = layoutStaffSystemSystems(document, settings, maxWidth: 40);
    expect(wrapped.systems.length, greaterThan(1));
    final svg =
        staffSystemSystemsToSvg(wrapped, showSystemMeasureNumbers: true);
    for (final system in wrapped.systems.skip(1)) {
      expect(system.firstBarNumber, system.firstMeasure);
      expect(svg, contains('>${system.firstMeasure}</text>'));
    }
    final last = wrapped.systems.last;
    expect(svg, isNot(contains('>${last.firstMeasure + 1}</text>')));
  });
}
