/// Beginner fingerings for a single bowed-string melody.
library;

import 'model/element.dart';
import 'model/score.dart';
import 'theory/clef.dart';
import 'theory/interval.dart';
import 'theory/transposition.dart';

/// Open pitches in written MIDI order from string I to IV.
/// Bass input and output use written pitches (one octave above sounding).
enum BowedInstrument {
  /// Violin in fifths.
  violin([76, 69, 62, 55], Clef.treble),

  /// Viola in fifths.
  viola([69, 62, 55, 48], Clef.alto),

  /// Cello in fifths.
  cello([57, 50, 43, 36], Clef.bass),

  /// Double bass in fourths.
  bass([55, 50, 45, 40], Clef.bass);

  /// Written MIDI numbers, highest string first.
  final List<int> open;

  /// Conventional reading clef.
  final Clef clef;
  const BowedInstrument(this.open, this.clef);
}

/// One playable choice. String numbers start at 1 on the highest string.
typedef StringStop = ({int string, int finger, int position});

/// Result with a semitone shift relative to the written input.
typedef TeachingEdition = ({
  Score score,
  int shift,
  int cost,
  List<StringStop> stops
});

/// Find a minimum-cost path through a monophonic melody. Position 1 uses
/// closed cello hand shape, low/high second violin/viola, or Simandl bass.
/// Position 2 moves this pattern up a whole tone. Open strings can ring
/// in either position. A tied continuation never changes the chosen stop.
TeachingEdition? teachingEdition(Score source, BowedInstrument instrument,
    {bool transpose = false,
    int maxPosition = 1,
    bool preferOpen = true,
    bool noteNames = false,
    bool bowings = false,
    bool replaceStringLabels = false,
    bool romanStrings = false}) {
  if (maxPosition < 1 || maxPosition > 2) {
    throw RangeError.range(maxPosition, 1, 2);
  }
  final notes = <NoteElement>[];
  for (final m in source.measures) {
    if (m.voice2.isNotEmpty || m.voice3.isNotEmpty || m.voice4.isNotEmpty) {
      throw const FormatException('Teaching editions require one voice');
    }
    for (final n in m.elements.whereType<NoteElement>()) {
      if (n.pitches.length != 1 ||
          n.pitches.single.microtone != null ||
          n.pitches.single.cents != 0 ||
          n.graceNotes.isNotEmpty) {
        throw const FormatException(
            'Expected single chromatic notes without grace notes');
      }
      notes.add(n);
    }
  }
  if (notes.isEmpty) return null;
  final pattern = switch (instrument) {
    BowedInstrument.cello => const {2: 1, 3: 2, 4: 3, 5: 4},
    BowedInstrument.bass => const {2: 1, 3: 2, 4: 4},
    _ => const {2: 1, 3: 2, 4: 2, 5: 3, 6: 3, 7: 4},
  };
  final pitches = notes.map((n) => n.pitches.single.midiNumber).toList();
  final low = pitches.reduce((a, b) => a < b ? a : b),
      high = pitches.reduce((a, b) => a > b ? a : b);
  TeachingEdition? best;
  final from = transpose ? instrument.open.last - low : 0;
  final to = transpose
      ? instrument.open.first + pattern.keys.last + 2 * (maxPosition - 1) - high
      : 0;
  for (var shift = from; shift <= to; shift++) {
    final layers = <Map<StringStop, (int, StringStop?)>>[];
    for (final (i, pitch) in pitches.indexed) {
      final layer = <StringStop, (int, StringStop?)>{};
      final tied = i > 0 && notes[i - 1].hasOutgoingTie;
      for (final (s, open) in instrument.open.indexed) {
        for (var pos = 1; pos <= maxPosition; pos++) {
          final delta = pitch + shift - open;
          final finger = delta == 0 ? 0 : pattern[delta - 2 * (pos - 1)];
          if (finger == null) continue;
          final stop = (string: s + 1, finger: finger, position: pos);
          final effort = (preferOpen && finger != 0 ? 1 : 0) + (pos - 1) * 2;
          if (i == 0) {
            layer[stop] = (effort, null);
            continue;
          }
          for (final entry in layers.last.entries) {
            final prev = entry.key;
            if (tied && (prev != stop || pitches[i - 1] != pitch)) continue;
            final change = (prev.string - stop.string).abs();
            final cost = entry.value.$1 +
                (tied
                    ? 0
                    : effort +
                        change * 3 +
                        (change > 1 ? 5 : 0) +
                        (prev.position == pos ? 0 : 9));
            if (!layer.containsKey(stop) || cost < layer[stop]!.$1) {
              layer[stop] = (cost, prev);
            }
          }
        }
      }
      if (layer.isEmpty) break;
      layers.add(layer);
    }
    if (layers.length != notes.length) continue;
    final end =
        layers.last.entries.reduce((a, b) => a.value.$1 <= b.value.$1 ? a : b);
    final cost = end.value.$1;
    if (best != null &&
        (best.cost < cost ||
            best.cost == cost && best.shift.abs() <= shift.abs())) {
      continue;
    }
    final path = <StringStop>[];
    StringStop? cursor = end.key;
    for (final layer in layers.reversed) {
      path.add(cursor!);
      cursor = layer[cursor]!.$2;
    }
    final stops = path.reversed.toList();
    var score = source.transposition == null
        ? source
        : source.transposedBy(Interval.perfectUnison, keepTransposition: false);
    const intervals = [
      Interval.perfectUnison,
      Interval.minorSecond,
      Interval.majorSecond,
      Interval.minorThird,
      Interval.majorThird,
      Interval.perfectFourth,
      Interval.augmentedFourth,
      Interval.perfectFifth,
      Interval.minorSixth,
      Interval.majorSixth,
      Interval.minorSeventh,
      Interval.majorSeventh
    ];
    for (var j = 0; j < shift.abs() ~/ 12; j++) {
      score = score.transposedBy(Interval.perfectOctave, descending: shift < 0);
    }
    if (shift.abs() % 12 != 0) {
      score = score.transposedBy(intervals[shift.abs() % 12],
          descending: shift < 0);
    }
    // Free text may be a rehearsal mark. Only remove conventional labels
    // when the caller identifies the source as an annotated string part.
    final annotations = [
      for (final a in score.annotations)
        if (!replaceStringLabels ||
            a.rehearsal ||
            a.placement != AnnotationPlacement.above ||
            !const {'A', 'B', 'C', 'D', 'E', 'G', 'I', 'II', 'III', 'IV'}
                .contains(a.text))
          a
    ];
    final strings = <TabVoicing>[];
    final ids = {
      for (final m in score.measures)
        for (final e in m.elements) e.id
    };
    var i = 0, attack = 0;
    NoteElement mark(NoteElement n) {
      final index = i++, stop = stops[index];
      final tied = index > 0 && notes[index - 1].hasOutgoingTie;
      var id = n.id ?? 'teaching-$index';
      if (n.id == null) {
        while (!ids.add(id)) {
          id += '-';
        }
      }
      strings.add(TabVoicing(id, [stop.string - 1]));
      final label = <String>[];
      if (maxPosition > 1 &&
          (index == 0 || stop.position != stops[index - 1].position)) {
        label.add('Pos. ${stop.position}');
      }
      if (index == 0 || stop.string != stops[index - 1].string) {
        label.add(romanStrings
            ? const ['I', 'II', 'III', 'IV'][stop.string - 1]
            : const [
                'C',
                'C#',
                'D',
                'Eb',
                'E',
                'F',
                'F#',
                'G',
                'Ab',
                'A',
                'Bb',
                'B'
              ][instrument.open[stop.string - 1] % 12]);
      }
      if (noteNames && !tied) label.add(n.pitches.single.toString());
      if (label.isNotEmpty) {
        annotations.add(Annotation(id, label.join(' '), bold: true));
      }
      final marks = {...n.articulations};
      if (!tied &&
          bowings &&
          !marks.contains(Articulation.upBow) &&
          !marks.contains(Articulation.downBow)) {
        marks.add(attack.isEven ? Articulation.downBow : Articulation.upBow);
      }
      if (!tied) attack++;
      return n.copyWith(
          id: id, fingerings: tied ? [] : [stop.finger], articulations: marks);
    }

    score = score.copyWith(
        clef: instrument.clef,
        metadata: score.metadata.copyWith(
            instrument: instrument.name, midiProgram: 40 + instrument.index),
        transposition: instrument == BowedInstrument.bass
            ? const Transposition(Interval.perfectUnison, octaves: 1)
            : null,
        measures: [
          for (final m in score.measures)
            m.copyWith(
                clefChange: m.clefChange == null ? null : instrument.clef,
                inlineClefs: const [],
                elements: [
                  for (final e in m.elements) e is NoteElement ? mark(e) : e
                ])
        ],
        annotations: annotations,
        tabVoicings: strings);
    best = (score: score, shift: shift, cost: cost, stops: stops);
  }
  return best;
}
