/// Beginner fingerings for a single bowed-string melody.
library;

import 'model/element.dart';
import 'model/measure.dart';
import 'model/score.dart';
import 'theory/clef.dart';
import 'theory/duration.dart';
import 'theory/fraction.dart';
import 'theory/interval.dart';
import 'theory/key_signature.dart';
import 'theory/transposition.dart';

/// Open pitches in written MIDI order from string I to IV.
/// Bass input and output use written pitches (one octave above sounding).
enum BowedTeachingInstrument {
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
  const BowedTeachingInstrument(this.open, this.clef);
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

/// Count attacks by finger (index 0 is open) and changes between strings.
/// A tie continuation is not another attack. A rest resets the crossing count.
({List<int> attacksByFinger, int stringsUsed, int crossings}) teachingStats(
    TeachingEdition edition) {
  final counts = List.filled(5, 0);
  final used = <int>{};
  var crossings = 0, index = 0;
  int? previous;
  var tied = false;
  for (final measure in edition.score.measures) {
    for (final element in measure.elements) {
      if (element is RestElement) previous = null;
      if (element is! NoteElement) continue;
      final stop = edition.stops[index++];
      used.add(stop.string);
      if (!tied) counts[stop.finger]++;
      if (previous != null && previous != stop.string) crossings++;
      previous = stop.string;
      tied = element.hasOutgoingTie;
    }
  }
  return (
    attacksByFinger: counts,
    stringsUsed: used.length,
    crossings: crossings
  );
}

/// Extract a one-based melody voice, retaining its lyrics, tuplets, slurs,
/// dynamics, hairpins, chord symbols and text. With [fillRests], match the
/// longest sounding voice in each bar without expanding pickups to full bars.
Score teachingVoice(Score source, int voice, {bool fillRests = false}) {
  if (voice < 1 || voice > 4) throw RangeError.range(voice, 1, 4);
  if (!source.measures.any((m) => m.voiceAt(voice - 1).isNotEmpty)) {
    throw FormatException('Voice $voice is absent throughout the score');
  }
  final ids = <String>{};
  final measures = <Measure>[];
  for (final (index, m) in source.measures.indexed) {
    final elements = [...m.voiceAt(voice - 1)];
    if (!fillRests && elements.isEmpty && m.voices.any((v) => v.isNotEmpty)) {
      throw FormatException('Voice $voice is absent in bar ${index + 1}');
    }
    ids.addAll(elements.map((e) => e.id).whereType<String>());
    TupletSpan? pad;
    if (fillRests) {
      Fraction length(int v) {
        var total = Fraction.zero;
        for (var i = 0; i < m.voiceAt(v).length; i++) {
          total += m.effectiveDurationAt(i, voice: v);
        }
        return total;
      }

      final selected = length(voice - 1);
      var longest = selected;
      for (var v = 0; v < 4; v++) {
        final duration = length(v);
        if (duration > longest) longest = duration;
      }
      var gap = longest - selected;
      if ((gap.denominator & (gap.denominator - 1)) != 0) {
        // Write the gap exactly as a time-modified rest. Pick the nearest
        // longer base so the ratio shortens the printed duration.
        final base = _restValues.lastWhere(
            (d) => d.dots == 0 && d.toFraction() > gap,
            orElse: () =>
                throw FormatException('Unsupported rest in bar ${index + 1}'));
        final duration = base.toFraction();
        final ratio = gap * Fraction(duration.denominator, duration.numerator);
        pad = TupletSpan(elements.length, elements.length,
            actual: ratio.denominator, normal: ratio.numerator, hidden: true);
        elements.add(RestElement(base));
      } else if (gap > Fraction.zero) {
        for (final duration in _restValues) {
          while (gap >= duration.toFraction()) {
            elements.add(RestElement(duration));
            gap -= duration.toFraction();
          }
        }
        if (gap != Fraction.zero) {
          throw FormatException(
              'Bar ${index + 1} needs a fractional tuplet rest');
        }
      }
    }
    measures.add(m.copyWith(
        elements: elements,
        voice2: const [],
        voice3: const [],
        voice4: const [],
        tuplets: [
          if (pad != null) pad,
          for (final t in m.tupletsForVoice(voice - 1))
            TupletSpan(t.startIndex, t.endIndex,
                actual: t.actual, normal: t.normal, hidden: t.hidden)
        ]));
  }
  bool span(String a, String b) => ids.contains(a) && ids.contains(b);
  return Score(
      clef: source.clef,
      keySignature: source.keySignature,
      timeSignature: source.timeSignature,
      metadata: source.metadata,
      tempo: source.tempo,
      transposition: source.transposition,
      measures: measures,
      tabVoicings:
          source.tabVoicings.where((v) => ids.contains(v.noteId)).toList(),
      annotations:
          source.annotations.where((a) => ids.contains(a.elementId)).toList(),
      chordSymbols:
          source.chordSymbols.where((a) => ids.contains(a.elementId)).toList(),
      lyrics: source.lyrics.where((a) => ids.contains(a.elementId)).toList(),
      dynamics:
          source.dynamics.where((a) => ids.contains(a.elementId)).toList(),
      slurs: source.slurs.where((a) => span(a.startId, a.endId)).toList(),
      hairpins: source.hairpins.where((a) => span(a.startId, a.endId)).toList(),
      beamSpans:
          source.beamSpans.where((a) => span(a.startId, a.endId)).toList(),
      beamsExplicit: source.beamsExplicit);
}

final _restValues = [
  for (final base in DurationBase.values)
    for (var dots = 0; dots <= 2; dots++) NoteDuration(base, dots: dots)
]..sort((a, b) => b.toFraction().compareTo(a.toFraction()));

// Reduce each group of seven fifths to a chromatic unison, then move
// the remaining fifths within one octave. This preserves the requested
// spelling even for enharmonic changes such as Gb to F#.
Score _moveSignature(Score score, int fifths, int shift) {
  const withinOctave = [
    Interval.perfectUnison,
    Interval.perfectFifth,
    Interval.majorSecond,
    Interval.majorSixth,
    Interval.majorThird,
    Interval.majorSeventh,
    Interval.augmentedFourth
  ];
  void move(Interval interval) {
    score = score.transposedBy(interval, descending: fifths < 0);
    shift -= fifths.sign * interval.semitones;
  }

  for (var i = 0; i < fifths.abs() ~/ 7; i++) {
    move(const Interval(IntervalQuality.augmented, 1));
  }
  if (fifths % 7 != 0) move(withinOctave[fifths.abs() % 7]);
  assert(shift % 12 == 0);
  for (var i = 0; i < shift.abs() ~/ 12; i++) {
    score = score.transposedBy(Interval.perfectOctave, descending: shift < 0);
  }
  return score;
}

/// Find a minimum-cost path through a monophonic melody. Position 1 uses
/// closed cello hand shape, low/high second violin/viola, or Simandl bass.
/// Position 2 moves this pattern up a whole tone. Open strings can ring
/// in either position. A tied continuation never changes the chosen stop.
/// [targetKey] searches playable octaves in the requested initial signature
/// while retaining the source mode. It excludes [transpose] and [semitones].
/// [maxFinger] limits the hand to the digits already learned, with 0 for
/// open strings only. Existing constraints are never silently overridden.
TeachingEdition? teachingEdition(
    Score source, BowedTeachingInstrument instrument,
    {bool transpose = false,
    int? semitones,
    KeySignature? targetKey,
    int maxPosition = 1,
    int maxFinger = 4,
    bool preferOpen = true,
    bool keepFingering = false,
    bool noteNames = false,
    bool bowings = false,
    bool replaceStringLabels = false,
    bool romanStrings = false}) {
  if (targetKey != null &&
      (!source.keySignature.isStandard || !targetKey.isStandard)) {
    throw const FormatException('Key selection requires standard signatures');
  }
  final fifths =
      targetKey == null ? null : targetKey.fifths - source.keySignature.fifths;
  final search = transpose || targetKey != null;
  if ((search && semitones != null) || (transpose && targetKey != null)) {
    throw const FormatException('Choose only one transposition method');
  }
  if (maxFinger < 0 || maxFinger > 4) {
    throw RangeError.range(maxFinger, 0, 4);
  }
  if (maxPosition < 1 || maxPosition > 2) {
    throw RangeError.range(maxPosition, 1, 2);
  }
  final lockedStrings = <String, int>{};
  if (keepFingering) {
    for (final v in source.tabVoicings) {
      if (v.strings.length != 1 ||
          v.strings.single < 0 ||
          v.strings.single > 3) {
        throw FormatException('Invalid string assignment on ${v.noteId}');
      }
      lockedStrings[v.noteId] = v.strings.single;
    }
  }
  final notes = <NoteElement>[];
  var afterRest = false;
  final freshStarts = <int>{};
  for (final m in source.measures) {
    if (m.voice2.isNotEmpty || m.voice3.isNotEmpty || m.voice4.isNotEmpty) {
      throw const FormatException('Teaching editions require one voice');
    }
    for (final n in m.elements) {
      if (n is RestElement) {
        if (notes.isNotEmpty && notes.last.hasOutgoingTie) {
          throw const FormatException('A tie cannot continue through a rest');
        }
        afterRest = true;
        continue;
      }
      if (n is! NoteElement) continue;
      if (afterRest) freshStarts.add(notes.length);
      afterRest = false;
      if (keepFingering && n.fingerings.length > 1) {
        throw FormatException('Ambiguous fingering on ${n.id}');
      }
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
    BowedTeachingInstrument.cello => const {2: 1, 3: 2, 4: 3, 5: 4},
    BowedTeachingInstrument.bass => const {2: 1, 3: 2, 4: 4},
    _ => const {2: 1, 3: 2, 4: 2, 5: 3, 6: 3, 7: 4},
  };
  final pitches = notes.map((n) => n.pitches.single.midiNumber).toList();
  final low = pitches.reduce((a, b) => a < b ? a : b),
      high = pitches.reduce((a, b) => a > b ? a : b);
  TeachingEdition? best;
  final from = search ? instrument.open.last - low : (semitones ?? 0);
  final to = search
      ? instrument.open.first + pattern.keys.last + 2 * (maxPosition - 1) - high
      : (semitones ?? 0);
  for (var shift = from; shift <= to; shift++) {
    if (fifths != null && (shift - 7 * fifths) % 12 != 0) continue;
    final layers = <Map<StringStop, (int, StringStop?)>>[];
    for (final (i, pitch) in pitches.indexed) {
      final layer = <StringStop, (int, StringStop?)>{};
      final tied = i > 0 && notes[i - 1].hasOutgoingTie;
      final locked = lockedStrings[notes[i].id];
      for (final (s, open) in instrument.open.indexed) {
        if (locked != null && locked != s) continue;
        for (var pos = 1; pos <= maxPosition; pos++) {
          final delta = pitch + shift - open;
          final finger = delta == 0 ? 0 : pattern[delta - 2 * (pos - 1)];
          if (finger == null || finger > maxFinger) continue;
          if (keepFingering &&
              notes[i].fingerings.isNotEmpty &&
              notes[i].fingerings.single != finger) {
            continue;
          }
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
    if (fifths != null) {
      score = _moveSignature(score, fifths, shift);
    } else {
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
        score =
            score.transposedBy(Interval.perfectOctave, descending: shift < 0);
      }
      if (shift.abs() % 12 != 0) {
        score = score.transposedBy(intervals[shift.abs() % 12],
            descending: shift < 0);
      }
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
    final existing = {
      for (final a in annotations)
        if (!a.rehearsal && a.placement == AnnotationPlacement.above)
          (a.elementId, a.text)
    };
    final strings = <TabVoicing>[];
    final ids = {
      for (final m in score.measures)
        for (final e in m.elements) e.id
    };
    final insideSlur = <int>{};
    if (bowings) {
      final indices = {
        for (final (i, n) in notes.indexed)
          if (n.id != null) n.id!: i
      };
      for (final slur in score.slurs) {
        final start = indices[slur.startId], end = indices[slur.endId];
        if (start != null && end != null) {
          for (var j = start + 1; j <= end; j++) {
            insideSlur.add(j);
          }
        }
      }
    }
    var i = 0;
    var down = true;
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
      if (index == 0 ||
          freshStarts.contains(index) ||
          stop.string != stops[index - 1].string) {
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
        final text = label.join(' ');
        if (!existing.contains((id, text))) {
          annotations.add(Annotation(id, text, bold: true));
        }
      }
      final marks = {...n.articulations};
      if (bowings) {
        if (marks.contains(Articulation.upBow)) {
          down = true;
        } else if (marks.contains(Articulation.downBow)) {
          down = false;
        } else if (!tied && !insideSlur.contains(index)) {
          marks.add(down ? Articulation.downBow : Articulation.upBow);
          down = !down;
        }
      }
      // The source may have forced stems for two voices on a single staff.
      // Let the new clef and register determine stem directions.
      return NoteElement(
          id: id,
          pitches: n.pitches,
          duration: n.duration,
          showAccidental:
              shift == 0 && (fifths ?? 0) == 0 ? n.showAccidental : null,
          tieToNext: n.tieToNext,
          tiedPitches: n.tiedPitches,
          articulations: marks,
          ornament: n.ornament,
          fingerings: tied ? [] : [stop.finger],
          arpeggio: n.arpeggio,
          tremolo: n.tremolo,
          flutterTongue: n.flutterTongue,
          notehead: n.notehead,
          noteheadsByPitch: n.noteheadsByPitch,
          velocity: n.velocity);
    }

    final sustained = {
      for (final n in notes)
        if (n.hasOutgoingTie) n.id
    };
    score = score.copyWith(
        lyrics: [
          for (final l in score.lyrics)
            if (sustained.contains(l.elementId) &&
                !l.elidesToNext &&
                !l.hyphenToNext)
              Lyric(l.elementId, l.text, verse: l.verse, extender: true)
            else
              l
        ],
        clef: instrument.clef,
        metadata: score.metadata.copyWith(
            instrument: instrument.name, midiProgram: 40 + instrument.index),
        transposition: instrument == BowedTeachingInstrument.bass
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
