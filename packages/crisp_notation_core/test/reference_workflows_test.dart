import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crisp_notation_core/crisp_notation_core.dart';
import 'package:test/test.dart';

void main() {
  const fixtures = 'test/data/reference';
  final references =
      (jsonDecode(File('$fixtures/verovio.json').readAsStringSync())
          as Map<String, dynamic>)['scores'] as Map<String, dynamic>;
  final metadata = SmuflMetadata.fromJson(jsonDecode(
    File('../crisp_notation/assets/smufl/bravura_metadata.json')
        .readAsStringSync(),
  ) as Map<String, Object?>);
  final settings = LayoutSettings(metadata: metadata);

  for (final name in references.keys) {
    final expected = references[name] as Map<String, dynamic>;
    final document = multiPartScoreFromMusicXml(
        File('$fixtures/$name.musicxml').readAsStringSync());

    test('$name matches Verovio written pitches and playback onsets', () {
      final actual = <(num, num, int)>[];
      for (final staff in document.parts) {
        final schedule = playbackSchedule(staff);
        for (final event in schedule.timeline) {
          if (event.isRest) continue;
          for (final midi in pitchesForElements(staff, {event.elementId})) {
            final quarters =
                event.start.numerator * 4 / event.start.denominator;
            final millis =
                (schedule.tempoMap.secondsAt(event.start) * 1000).round();
            actual.add((quarters, millis, midi));
          }
        }
      }
      actual.sort((a, b) {
        final time = a.$1.compareTo(b.$1);
        return time != 0 ? time : a.$3.compareTo(b.$3);
      });
      expect(actual.map((event) => [event.$1, event.$2, event.$3]),
          expected['onsets']);
    });

    test('$name preserves aligned barlines and the reference page breaks', () {
      final pages = layoutMultiPartPages(
        document,
        settings,
        metrics: pageMetricsFor(PaperSize.a4, const Spatium(1.75)),
      ).pages;
      final systems = [
        for (final page in pages)
          [
            for (final placement in page.systems)
              placement.system.lastMeasure - placement.system.firstMeasure + 1
          ]
      ];
      if (name == 'quartet') {
        expect(systems, expected['pageSystems']);
        final roundTrip =
            multiPartScoreFromMusicXml(multiPartToMusicXml(document));
        expect(roundTrip.pageBreaks, {2});
        expect(roundTrip.parts.first.transposition, Transposition.bFlat);
      }
      if (name == 'cross_staff') {
        expect(document.crossStaffChords, hasLength(1));
      }

      for (final page in pages) {
        for (final placement in page.systems) {
          final staves = placement.system.layout.staves;
          for (var measure = 0;
              measure < staves.first.measureRegions.length;
              measure++) {
            final rightEdges = [
              for (final staff in staves) staff.measureRegions[measure].endX,
            ];
            expect(rightEdges.reduce(max) - rightEdges.reduce(min),
                lessThan(0.01));
          }
          if (name == 'lyrics') {
            final words = staves.single.primitives
                .whereType<TextPrimitive>()
                .where((text) => {
                      'First',
                      'another',
                      'crowded',
                      'syllable',
                      'again'
                    }.contains(text.text))
                .toList()
              ..sort((a, b) => a.position.x.compareTo(b.position.x));
            expect(words, isNotEmpty);
            for (var i = 1; i < words.length; i++) {
              final a = words[i - 1];
              final b = words[i];
              expect(
                a.position.x + estimateTextHalfWidth(a.text, a.size),
                lessThanOrEqualTo(
                    b.position.x - estimateTextHalfWidth(b.text, b.size)),
              );
            }
          }
        }
      }
    });
  }

  test('MIDI writes the recurring tempo events at the repeated barlines', () {
    final score = scoreFromMusicXml(
        File('$fixtures/repeat_tempo.musicxml').readAsStringSync());
    final midi = scoreToMidi(score);
    final tempos = <int>[];
    for (var i = 22; i + 5 < midi.length; i++) {
      if (midi[i] == 0xff && midi[i + 1] == 0x51 && midi[i + 2] == 3) {
        if (tempos.isNotEmpty) {
          // 1920 ticks = one whole note at 480 ticks per quarter.
          expect(midi.sublist(i - 2, i), [0x8f, 0x00]);
        }
        tempos.add(midi[i + 3] << 16 | midi[i + 4] << 8 | midi[i + 5]);
      }
    }
    expect(tempos, [500000, 1000000, 500000, 1000000]);
  });

  test('an empty measure sets the playback tempo at its start', () {
    final score = Score.simple(
            timeSignature: TimeSignature.fourFour, notes: 'c4:w | d4:w | e4:w')
        .copyWith(tempo: const Tempo(120));
    final schedule = playbackSchedule(score.copyWith(measures: [
      score.measures.first,
      const Measure([], tempoChange: Tempo(60)),
      score.measures.last,
    ]));
    expect(schedule.tempoMap.spans.last.at, Fraction(1, 1));
    expect(schedule.tempoMap.secondsAt(schedule.timeline.last.start), 6);
  });
}
