import 'dart:collection';
import 'dart:convert';
import 'dart:io';

import 'package:crisp_notation_core/crisp_notation_core.dart';
import 'package:test/test.dart';

class _CountingMeasures extends UnmodifiableListView<Measure> {
  _CountingMeasures(super.source);

  int reads = 0;

  @override
  Measure operator [](int index) {
    reads++;
    return super[index];
  }
}

/// A5: a bar can state its own number (`Measure.number`) — a one-off jump in
/// the count or a section restarting at 1 — and every consumer of
/// `Score.barNumberAt` (the overlay, the MusicXML and MEI writers) follows.
void main() {
  /// [bars] whole-note bars in 4/4, the bar at each key of [numbers] stating
  /// that number.
  Score numbered(int bars, Map<int, int> numbers, {bool pickup = false}) {
    final score = Score.simple(
      timeSignature: TimeSignature.fourFour,
      notes: [if (pickup) 'g4:q', for (var i = 0; i < bars; i++) 'c5:w']
          .join(' | '),
    );
    return score.copyWith(measures: [
      for (final (i, m) in score.measures.indexed)
        numbers[i] == null ? m : m.copyWith(number: numbers[i]),
    ]);
  }

  List<int?> barNumbers(Score score) =>
      [for (var i = 0; i < score.measures.length; i++) score.barNumberAt(i)];

  group('the model', () {
    test('equality, hashCode and copyWith carry the number', () {
      const a = Measure([], number: 12);
      expect(a, const Measure([], number: 12));
      expect(a.hashCode, const Measure([], number: 12).hashCode);
      expect(a, isNot(const Measure([], number: 13)));
      expect(a, isNot(const Measure([])));
      expect(a.copyWith(pickup: true).number, 12);
      expect(const Measure([]).copyWith(number: 1).number, 1);
      expect(a.toString(), contains('number 12'));
    });

    test('transposing keeps the number', () {
      final score = numbered(3, {1: 20});
      final up = score.transposedBy(Interval.majorSecond);
      expect(up.measures[1].number, 20);
      expect(barNumbers(up), [1, 20, 21]);
    });
  });

  group('Score.barNumberAt', () {
    test('looking up all numbers visits the measure list at most once', () {
      final base = numbered(100, {60: 201});
      final measures = _CountingMeasures(base.measures);
      final score = base.copyWith(measures: measures);
      expect(score.barNumberAt(99), 240);
      expect(barNumbers(score), [
        ...List.generate(60, (index) => index + 1),
        ...List.generate(40, (index) => index + 201)
      ]);
      expect(measures.reads, lessThanOrEqualTo(measures.length));
    });

    test('a bar that states a number takes it; later bars count on', () {
      expect(barNumbers(numbered(5, {2: 10})), [1, 2, 10, 11, 12]);
    });

    test('a section restarts at 1', () {
      expect(barNumbers(numbered(5, {3: 1})), [1, 2, 3, 1, 2]);
    });

    test('a number equal to the running count changes nothing', () {
      expect(barNumbers(numbered(3, {1: 2})), [1, 2, 3]);
    });

    test('the first bar can start the count anywhere', () {
      expect(barNumbers(numbered(3, {0: 41})), [41, 42, 43]);
    });

    test('a pickup stays unnumbered and ignores a stated number', () {
      final score = numbered(2, {0: 7}, pickup: true);
      expect(score.measures[0].pickup, isTrue);
      expect(barNumbers(score), [null, 1, 2]);
    });

    test('a pickup before a stated number does not count', () {
      final score = numbered(2, {1: 5}, pickup: true);
      expect(barNumbers(score), [null, 5, 6]);
    });

    test('a multi-measure rest counts every bar it stands for', () {
      final score = Score(
        clef: Clef.treble,
        timeSignature: TimeSignature.fourFour,
        measures: [
          Measure([RestElement(NoteDuration.whole, id: 'r0')]),
          Measure([], multiRest: 4),
          Measure([RestElement(NoteDuration.whole, id: 'r1')]),
          Measure([], multiRest: 3, number: 20),
          Measure([RestElement(NoteDuration.whole, id: 'r2')]),
        ],
      );
      expect(barNumbers(score), [1, 2, 6, 20, 23]);
    });

    test('collapsing rests into multi-rests keeps every bar number', () {
      final full = Score(
        clef: Clef.treble,
        timeSignature: TimeSignature.fourFour,
        measures: [
          for (var i = 0; i < 6; i++)
            Measure([RestElement(NoteDuration.whole, id: 'r$i')],
                number: i == 3 ? 30 : null),
        ],
      );
      expect(barNumbers(full), [1, 2, 3, 30, 31, 32]);
      final part = full.withMultiRests();
      // The renumbered bar starts a new rest: it must stay where a player
      // can see its number.
      expect([for (final m in part.measures) m.multiRest], [3, 3]);
      expect(barNumbers(part), [1, 30]);
    });
  });

  group('the measure-number overlay', () {
    late final LayoutSettings settings;
    setUpAll(() {
      final meta = SmuflMetadata.fromJson(jsonDecode(
          File('../crisp_notation/assets/smufl/bravura_metadata.json')
              .readAsStringSync()) as Map<String, Object?>);
      settings = LayoutSettings(metadata: meta);
    });

    List<String> labels(Score score, {int interval = 1}) =>
        (const LayoutEngine())
            .layout(score, settings,
                showMeasureNumbers: true, measureNumberInterval: interval)
            .primitives
            .whereType<TextPrimitive>()
            .map((t) => t.text)
            .toList();

    test('prints the stated number over its bar and counts on', () {
      expect(labels(numbered(4, {2: 1})), ['1', '2', '1', '2']);
      expect(labels(numbered(3, {2: 50}, pickup: true)), ['1', '50', '51']);
    });

    test('every-N numbering follows the stated numbers', () {
      // Bars read 1 2 3 | 9 10 11 12: bar 1 and the multiples of 5 are
      // labelled, counted from the stated number, not the bar's position.
      expect(labels(numbered(7, {3: 9}), interval: 5), ['1', '10']);
    });
  });

  group('MusicXML', () {
    String doc(List<String> measures) => '<?xml version="1.0"?>'
        '<score-partwise version="4.0"><part-list>'
        '<score-part id="P1"><part-name>M</part-name></score-part>'
        '</part-list><part id="P1">${measures.join()}</part></score-partwise>';
    String bar(String number, {bool first = false, bool implicit = false}) =>
        '<measure number="$number"${implicit ? ' implicit="yes"' : ''}>'
        '${first ? '<attributes><divisions>1</divisions>'
            '<time><beats>4</beats><beat-type>4</beat-type></time>'
            '<clef><sign>G</sign><line>2</line></clef></attributes>' : ''}'
        '<note><pitch><step>C</step><octave>5</octave></pitch>'
        '<duration>${implicit ? 1 : 4}</duration>'
        '<type>${implicit ? 'quarter' : 'whole'}</type></note></measure>';

    test('a file numbered 1..n imports with no overrides', () {
      final score = scoreFromMusicXml(
          doc([bar('1', first: true), bar('2'), bar('3'), bar('4')]));
      expect(score.measures.map((m) => m.number), everyElement(isNull));
      expect(barNumbers(score), [1, 2, 3, 4]);
    });

    test('a pickup numbered 0 then 1..n imports with no overrides', () {
      final score = scoreFromMusicXml(doc([
        bar('0', first: true, implicit: true),
        bar('1'),
        bar('2'),
      ]));
      expect(score.measures.map((m) => m.number), everyElement(isNull));
      expect(barNumbers(score), [null, 1, 2]);
    });

    test('a jump and a restart become overrides on those bars only', () {
      final score = scoreFromMusicXml(doc([
        bar('1', first: true),
        bar('2'),
        bar('10'),
        bar('11'),
        bar('1'),
        bar('2'),
      ]));
      expect([for (final m in score.measures) m.number],
          [null, null, 10, null, 1, null]);
      expect(barNumbers(score), [1, 2, 10, 11, 1, 2]);
    });

    test('a non-numeric label does not number the bar', () {
      final score =
          scoreFromMusicXml(doc([bar('1', first: true), bar('2a'), bar('3')]));
      expect(score.measures.map((m) => m.number), everyElement(isNull));
    });

    test('the writer writes barNumberAt and the reader takes it back', () {
      final score = numbered(6, {2: 10, 4: 1}, pickup: true);
      final xml = scoreToMusicXml(score);
      final written = [
        for (final m in RegExp(r'<measure number="(\d+)"').allMatches(xml))
          m[1],
      ];
      expect(written, ['0', '1', '10', '11', '1', '2', '3']);
      final back = scoreFromMusicXml(xml);
      expect([for (final m in back.measures) m.number],
          [for (final m in score.measures) m.number]);
      expect(barNumbers(back), barNumbers(score));
    });

    test('bars a multi-rest covers do not read as a renumbering', () {
      final score = Score(
        clef: Clef.treble,
        timeSignature: TimeSignature.fourFour,
        measures: [
          Measure([
            NoteElement.note(const Pitch(Step.c, octave: 5), NoteDuration.whole,
                id: 'a'),
          ]),
          Measure([], multiRest: 3),
          Measure([
            NoteElement.note(const Pitch(Step.d, octave: 5), NoteDuration.whole,
                id: 'b'),
          ]),
        ],
      );
      final xml = scoreToMusicXml(score);
      expect(xml, contains('<measure number="5">'));
      final back = scoreFromMusicXml(xml);
      expect(back.measures.map((m) => m.number), everyElement(isNull));
      expect(barNumbers(back), [1, 2, 5]);
    });
  });

  group('MEI', () {
    String doc(List<String> measures) =>
        '<?xml version="1.0"?><mei xmlns="http://www.music-encoding.org/ns/mei">'
        '<music><body><mdiv><score><scoreDef meter.count="4" meter.unit="4">'
        '<staffGrp><staffDef n="1" lines="5" clef.shape="G" clef.line="2"/>'
        '</staffGrp></scoreDef><section>${measures.join()}</section>'
        '</score></mdiv></body></music></mei>';
    String bar(String n) => '<measure n="$n"><staff n="1"><layer n="1">'
        '<note pname="c" oct="5" dur="1"/></layer></staff></measure>';

    test('a file numbered 1..n imports with no overrides', () {
      final score = scoreFromMei(doc([bar('1'), bar('2'), bar('3')]));
      expect(score.measures.map((m) => m.number), everyElement(isNull));
      expect(barNumbers(score), [1, 2, 3]);
    });

    test('@n that breaks the count becomes an override', () {
      final score =
          scoreFromMei(doc([bar('1'), bar('2'), bar('1'), bar('7'), bar('8')]));
      expect(
          [for (final m in score.measures) m.number], [null, null, 1, 7, null]);
      expect(barNumbers(score), [1, 2, 1, 7, 8]);
    });

    test('an opening bar numbered 0 is a pickup', () {
      final score = scoreFromMei(doc([
        '<measure n="0"><staff n="1"><layer n="1">'
            '<note pname="g" oct="4" dur="4"/></layer></staff></measure>',
        bar('1'),
        bar('2'),
      ]));
      expect(score.measures[0].pickup, isTrue);
      expect(score.measures.map((m) => m.number), everyElement(isNull));
      expect(barNumbers(score), [null, 1, 2]);
    });

    test('the writer writes barNumberAt as @n and the reader takes it back',
        () {
      final score = numbered(5, {1: 30, 3: 1}, pickup: true);
      final mei = scoreToMei(score);
      final written = [
        for (final m in RegExp(r'<measure n="(\d+)"').allMatches(mei)) m[1],
      ];
      expect(written, ['0', '30', '31', '1', '2', '3']);
      final back = scoreFromMei(mei);
      expect([for (final m in back.measures) m.number],
          [for (final m in score.measures) m.number]);
      expect(barNumbers(back), barNumbers(score));
    });
  });
}
