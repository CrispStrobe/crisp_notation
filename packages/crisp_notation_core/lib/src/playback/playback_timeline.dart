/// Playback-cursor API: a deterministic timeline of element onsets so
/// apps can drive `highlightedIds` in sync with their own audio.
///
/// crisp_notation never produces sound (by design) — this module only
/// answers "which element ids sound when", in exact musical time.
library;

import 'dart:math';

import '../model/element.dart';
import '../model/measure.dart';
import '../model/score.dart';
import '../theory/duration.dart';
import '../theory/fraction.dart';
import '../theory/pitch.dart';
import '../theory/time_signature.dart';
import 'tempo_map.dart';

/// One entry of a [playbackTimeline]: an element and its exact time span.
class PlaybackNote {
  /// The element's id (`e0`, `e1`, …).
  final String elementId;

  /// Onset in whole-note units from the start of playback.
  final Fraction start;

  /// Sounding duration in whole-note units (tuplet-scaled where the
  /// measure defines a tuplet).
  final Fraction duration;

  /// Whether the element is a rest (apps usually skip highlighting).
  final bool isRest;

  /// Voice the element belongs to: 0 (voice 1) or 1 (voice 2).
  final int voice;

  /// Index of the measure in `Score.measures` this element came from
  /// (repeated passes reference the same original measure).
  final int measureIndex;

  /// The pitches a chord symbol sounds, for an entry that voices one (see
  /// `playbackTimeline`'s `voiceChordSymbols`): then [elementId] is the note
  /// the symbol stands over. Null for an ordinary element.
  final List<Pitch>? chordPitches;

  /// Creates a timeline entry.
  const PlaybackNote({
    required this.elementId,
    required this.start,
    required this.duration,
    required this.isRest,
    required this.voice,
    required this.measureIndex,
    this.chordPitches,
  });

  /// Time when the element stops sounding.
  Fraction get end => start + duration;

  @override
  bool operator ==(Object other) =>
      other is PlaybackNote &&
      other.elementId == elementId &&
      other.start == start &&
      other.duration == duration &&
      other.isRest == isRest &&
      other.voice == voice &&
      other.measureIndex == measureIndex &&
      _samePitches(other.chordPitches, chordPitches);

  static bool _samePitches(List<Pitch>? a, List<Pitch>? b) {
    if (a == null || b == null) return a == b;
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  @override
  int get hashCode => Object.hash(
      elementId,
      start,
      duration,
      isRest,
      voice,
      measureIndex,
      chordPitches == null ? null : Object.hashAll(chordPitches!));

  @override
  String toString() =>
      'PlaybackNote($elementId @ $start + $duration, m$measureIndex'
      '${isRest ? ', rest' : ''}${voice == 1 ? ', v2' : ''})';
}

/// Converts a whole-note time to seconds at [quarterBpm] beats (quarter
/// notes) per minute — the usual tempo convention.
double secondsFor(Fraction wholeNotes, {required double quarterBpm}) =>
    wholeNotes.numerator / wholeNotes.denominator * 4 * 60 / quarterBpm;

/// The sounding MIDI pitch numbers of the note elements in [ids] — for driving
/// an instrument visualizer (piano keyboard / fretboard) from the playback
/// cursor's currently-highlighted ids. Each id maps to its
/// `NoteElement.pitches` (a chord contributes every pitch); rests, grace notes
/// and unknown ids contribute nothing. Scans every voice.
Set<int> pitchesForElements(Score score, Iterable<String> ids) {
  final want = ids is Set<String> ? ids : ids.toSet();
  if (want.isEmpty) return const {};
  final out = <int>{};
  for (final measure in score.measures) {
    for (final voice in [
      measure.elements,
      measure.voice2,
      measure.voice3,
      measure.voice4,
    ]) {
      for (final element in voice) {
        if (element is NoteElement &&
            element.id != null &&
            want.contains(element.id)) {
          for (final pitch in element.pitches) {
            out.add(pitch.midiNumber);
          }
        }
      }
    }
  }
  return out;
}

/// Flattens [score] into a timeline of element onsets sorted by start
/// (ties broken by voice), in exact whole-note [Fraction] time.
///
/// With [expandRepeats] (default), the score is linearized into performance
/// order: repeat barlines play their segment twice and voltas select their
/// pass (a `volta: 1` measure plays only on the first pass, `volta: 2` only
/// on the second; one listing several passes plays on each), nested repeats
/// expand via a stack (the inner repeat completes before the outer jumps
/// back), and navigation marks execute
/// their jumps (see [_navExpandedOrder] for the
/// supported D.C. / D.S. / To Coda / Fine semantics). Ties stay separate
/// entries — highlight both noteheads while the sound sustains. Grace notes
/// carry no time of their own. An element id appears once per pass, so ids
/// can repeat in the returned list when repeats or jumps are expanded.
///
/// With `expandRepeats: false` the measures play once in document order and
/// all repeat/navigation structure is ignored.
///
/// With [voiceChordSymbols], every chord symbol also sounds, as a block chord
/// in root position from middle C up (a slash bass below it) — the
/// way LilyPond's MIDI plays a ChordNames track — from the note it stands
/// over until the next symbol (the last until the end). Those entries carry
/// [PlaybackNote.chordPitches] and [PlaybackNote.voice] 4.
///
/// [repeatsOnReturn] takes repeats (and their endings) again after a D.C. or
/// D.S. return — "D.C. con ripetizione"; null uses [Score.repeatsOnReturn].
List<PlaybackNote> playbackTimeline(Score score,
        {bool expandRepeats = true,
        bool voiceChordSymbols = false,
        bool? repeatsOnReturn}) =>
    _playbackTimeline(score, expandRepeats, voiceChordSymbols,
        repeatsOnReturn: repeatsOnReturn ?? score.repeatsOnReturn);

/// Builds notes and a tempo map together using the same measure order and
/// onsets. Explicit measure tempos take effect on every visit, including
/// empty measures. [quarterBpm] overrides the score's starting tempo.
/// [onMeasure] receives each visit's written index, performed onset and meter.
/// [repeatsOnReturn] is as for [playbackTimeline].
({List<PlaybackNote> timeline, TempoMap tempoMap}) playbackSchedule(
  Score score, {
  bool expandRepeats = true,
  bool voiceChordSymbols = false,
  double? quarterBpm,
  void Function(int index, Fraction onset, TimeSignature? meter)? onMeasure,
  bool? repeatsOnReturn,
}) =>
    _playbackSchedule(score, expandRepeats, voiceChordSymbols, quarterBpm,
        onMeasure: onMeasure,
        repeatsOnReturn: repeatsOnReturn ?? score.repeatsOnReturn);

/// Schedules aligned staves on the first staff's repeat order, bar onsets and
/// tempo map. Parts must have the same number of measures.
({List<List<PlaybackNote>> tracks, TempoMap tempoMap}) ensemblePlaybackSchedule(
  List<Score> parts, {
  double? quarterBpm,
  void Function(int index, Fraction onset, TimeSignature? meter)? onMeasure,
}) {
  if (parts.isEmpty) throw const FormatException('an ensemble needs a staff');
  final leader = parts.first;
  if (parts.any((part) => part.measures.length != leader.measures.length)) {
    throw const FormatException('ensemble staves need the same measure count');
  }
  final visits = <_MeasureVisit>[];
  final schedule = _playbackSchedule(leader, true, false, quarterBpm,
      repeatsOnReturn: leader.repeatsOnReturn,
      onMeasure: (index, onset, meter) {
    visits.add((index, onset));
    onMeasure?.call(index, onset, meter);
  });
  return (
    tracks: [
      schedule.timeline,
      for (final part in parts.skip(1))
        _playbackTimeline(part, true, false, visits: visits),
    ],
    tempoMap: schedule.tempoMap,
  );
}

typedef _MeasureVisit = (int index, Fraction onset);

({List<PlaybackNote> timeline, TempoMap tempoMap}) _playbackSchedule(
  Score score,
  bool expandRepeats,
  bool voiceChordSymbols,
  double? quarterBpm, {
  void Function(int index, Fraction onset, TimeSignature? meter)? onMeasure,
  bool repeatsOnReturn = false,
}) {
  final changes = {
    Fraction.zero: quarterBpm ?? score.tempo?.quarterBpm ?? 120.0,
  };
  final timeline = _playbackTimeline(score, expandRepeats, voiceChordSymbols,
      repeatsOnReturn: repeatsOnReturn, onMeasure: (index, start, end, meter) {
    onMeasure?.call(index, start, meter);
    final measure = score.measures[index];
    final tempo = measure.tempoChange?.quarterBpm ??
        (index == 0 ? quarterBpm ?? score.tempo?.quarterBpm : null);
    if (tempo != null) changes[start] = tempo;
    for (final change in measure.inlineTempos) {
      final time = start + change.onset;
      if (time >= start && time <= end) {
        changes[time] = change.tempo.quarterBpm;
      }
    }
  });
  final ordered = changes.entries.toList()
    ..sort((a, b) => a.key.compareTo(b.key));
  final spans = <TempoSpan>[];
  for (final MapEntry(key: at, value: tempo) in ordered) {
    if (spans.isEmpty || spans.last.quarterBpm != tempo) {
      spans.add(TempoSpan(at, tempo));
    }
  }
  return (timeline: timeline, tempoMap: TempoMap(spans));
}

List<PlaybackNote> _playbackTimeline(
  Score score,
  bool expandRepeats,
  bool voiceChordSymbols, {
  void Function(int index, Fraction onset, Fraction end, TimeSignature? meter)?
      onMeasure,
  List<_MeasureVisit>? visits,
  bool repeatsOnReturn = false,
}) {
  final measures = score.measures;
  final order = visits?.map((visit) => visit.$1) ??
      (expandRepeats
          ? _performanceOrder(score, repeatsOnReturn)
          : [for (var i = 0; i < measures.length; i++) i]);

  final result = <PlaybackNote>[];
  var measureStart = Fraction(0, 1);
  var writtenMeter = score.timeSignature;
  final meters = <TimeSignature?>[];
  for (final measure in measures) {
    writtenMeter = measure.timeChange ?? writtenMeter;
    meters.add(writtenMeter);
  }
  var visitIndex = 0;
  for (final index in order) {
    if (visits != null) measureStart = visits[visitIndex++].$2;
    final meter = meters[index];
    // A measure-repeat bar (a simile sign) sounds the bar it repeats; with
    // repeats unexpanded it stays silent, as LilyPond's default MIDI plays a
    // percent repeat.
    final measure =
        measures[expandRepeats ? _measureRepeatSource(measures, index) : index];

    // A voice that is one whole rest rests the whole bar, whatever the meter
    // (a whole rest in 9/8 or 3/8 is a bar rest, by convention).
    final bar = measure.capacityGiven(meter);
    Fraction durationAt(List<MusicElement> voice, int i, int v) =>
        bar != null && voice.length == 1 && _isBarRest(voice.single)
            ? bar
            : measure.effectiveDurationAt(i, voice: v);

    var voice1End = measureStart;
    var clock = measureStart;
    for (var i = 0; i < measure.elements.length; i++) {
      final element = measure.elements[i];
      final duration = durationAt(measure.elements, i, 0);
      if (element.id != null) {
        result.add(PlaybackNote(
          elementId: element.id!,
          start: clock,
          duration: duration,
          isRest: element is RestElement,
          voice: 0,
          measureIndex: index,
        ));
      }
      clock = clock + duration;
    }
    voice1End = clock;

    clock = measureStart;
    for (var i = 0; i < measure.voice2.length; i++) {
      final element = measure.voice2[i];
      final duration = durationAt(measure.voice2, i, 1);
      if (element.id != null) {
        result.add(PlaybackNote(
          elementId: element.id!,
          start: clock,
          duration: duration,
          isRest: element is RestElement,
          voice: 1,
          measureIndex: index,
        ));
      }
      clock = clock + duration;
    }
    final voice2End = clock;

    // Voices 3–4 — now tuplet-aware too (via effectiveDurationAt per voice).
    final extraEnds = <Fraction>[];
    for (final (v, elements) in [(2, measure.voice3), (3, measure.voice4)]) {
      clock = measureStart;
      for (var i = 0; i < elements.length; i++) {
        final element = elements[i];
        final duration = durationAt(elements, i, v);
        if (element.id != null) {
          result.add(PlaybackNote(
            elementId: element.id!,
            start: clock,
            duration: duration,
            isRest: element is RestElement,
            voice: v,
            measureIndex: index,
          ));
        }
        clock = clock + duration;
      }
      extraEnds.add(clock);
    }

    var measureEnd = [voice1End, voice2End, ...extraEnds]
        .reduce((a, b) => a.compareTo(b) >= 0 ? a : b);
    if (measure.multiRest != null && meter != null) {
      // A multi-measure rest lasts its N bars, whatever anchor rest it keeps.
      measureEnd = measureStart +
          Fraction(meter.beats * measure.multiRest!, meter.beatUnit);
    } else if (measureEnd == measureStart && bar != null) {
      measureEnd = measureStart + bar;
    }
    onMeasure?.call(index, measureStart, measureEnd, meter);
    measureStart = measureEnd;
  }

  if (voiceChordSymbols && score.chordSymbols.isNotEmpty) {
    result.addAll(_voicedChordSymbols(score, result));
  }
  result.sort((a, b) {
    final byStart = a.start.compareTo(b.start);
    if (byStart != 0) return byStart;
    return a.voice.compareTo(b.voice);
  });
  return result;
}

/// One entry per sounding of each chord symbol's note in [timeline]: the
/// chord's pitches from the note's onset plus the symbol's
/// [ChordSymbol.offset], held for its [ChordSymbol.duration] or, without
/// one, until the next chord symbol starts. No chord (N.C.) ends the chord
/// before it and sounds nothing.
List<PlaybackNote> _voicedChordSymbols(
    Score score, List<PlaybackNote> timeline) {
  // Several symbols can stand over one note (a chord track denser than the
  // melody), each at its own offset.
  final symbolsOf = <String, List<ChordSymbol>>{};
  for (final c in score.chordSymbols) {
    (symbolsOf[c.elementId] ??= []).add(c);
  }
  final hits = [
    for (final n in timeline)
      for (final c in symbolsOf[n.elementId] ?? const <ChordSymbol>[])
        (start: n.start + c.offset, note: n, chord: c),
  ];
  // Two symbols at one time keep their order (List.sort is not stable).
  final order = {for (final (i, h) in hits.indexed) h: i};
  hits.sort((a, b) {
    final byStart = a.start.compareTo(b.start);
    return byStart != 0 ? byStart : order[a]!.compareTo(order[b]!);
  });
  if (hits.isEmpty) return const [];
  final end =
      timeline.fold<Fraction>(Fraction.zero, (e, n) => n.end > e ? n.end : e);
  final out = <PlaybackNote>[];
  for (var k = 0; k < hits.length; k++) {
    final (:start, :note, :chord) = hits[k];
    final next = k + 1 < hits.length ? hits[k + 1].start : null;
    var length = (next ?? end) - start;
    // A stated length ends the chord early (a rest in the chord track), but
    // never past the next symbol: one chord track sounds one chord at a time.
    // The last chord sounds its full length, as LilyPond plays a chord track
    // that runs on past the melody.
    if (chord.duration case final d?) {
      length = next == null || d < length ? d : length;
    }
    if (length <= Fraction.zero) continue;
    final pitches = _chordPitches(chord);
    if (pitches.isEmpty) continue;
    out.add(PlaybackNote(
      elementId: note.elementId,
      start: start,
      duration: length,
      isRest: false,
      voice: 4,
      measureIndex: note.measureIndex,
      chordPitches: pitches,
    ));
  }
  return out;
}

List<Pitch> _chordPitches(ChordSymbol chord) {
  // The root's pitch class from middle C up (MIDI 60 to 71), as LilyPond's
  // chord mode voices an unmarked root, or in the octave the symbol states.
  // The tones are the symbol's own (ChordSymbol.tones: its kind with its
  // degrees applied), each spelled as its degree. No chord (N.C.) sounds
  // nothing.
  final pc = Pitch(chord.root.step, alter: chord.root.alter).midiNumber % 12;
  final rootMidi = switch (chord.voicingOctave) {
    final octave? =>
      Pitch(chord.root.step, alter: chord.root.alter, octave: octave)
          .midiNumber,
    null => 60 + pc,
  };
  final rootOctave =
      (rootMidi - chord.root.step.semitonesFromC - chord.root.alter) ~/ 12 - 1;
  final rootDia = rootOctave * 7 + chord.root.step.index;
  // (diatonic index, MIDI number) of each tone, in LilyPond's pitch order.
  final tones = [
    for (final t in chord.tones.entries)
      (dia: rootDia + t.key - 1, midi: rootMidi + t.value),
  ]..sort((a, b) =>
      a.dia != b.dia ? a.dia.compareTo(b.dia) : a.midi.compareTo(b.midi));
  if (tones.isEmpty) return const [];
  List<Pitch> sounding(Iterable<int> midis) =>
      [for (final m in midis.toList()..sort()) Pitch.fromMidi(m)];
  final b = chord.bass;
  if (b == null) return sounding(tones.map((t) => t.midi));
  // A slash bass goes strictly below the root, by its letter: in the root's
  // octave when its letter is lower, else the octave below (LilyPond's
  // `pitch-octavated-strictly-below`).
  final downOctave =
      rootOctave + (chord.root.step.index > b.step.index ? 0 : -1);
  final down = Pitch(b.step, alter: b.alter, octave: downOctave);
  // A bass that is a chord tone — matched by spelling, as LilyPond does, so
  // `g:dim/ais` adds an A sharp under the B flat rather than inverting onto
  // it — inverts the chord. Any other bass, or an added one (`c/+e`), stands
  // under the whole chord.
  final bassPc = Pitch(b.step, alter: b.alter).midiNumber % 12;
  final at = chord.addedBass
      ? -1
      : tones.indexWhere((t) =>
          Step.values[t.dia % 7] == b.step && (t.midi - bassPc) % 12 == 0);
  if (at < 0) return sounding([down.midiNumber, ...tones.map((t) => t.midi)]);
  // The inversion, as LilyPond 2.24 builds it (`make-chord-elements`): the
  // tone moves down to the bass, and the tones above it come down the same
  // number of octaves for as long as they land below the lowest tone that
  // stayed — `g/b` is B D G, `c:9/e` is E G B♭ C D (the ninth stays up).
  final original = tones[at];
  final shift = (down.diatonicIndex ~/ 7 - original.dia ~/ 7) * 12;
  final rest = [...tones]..removeAt(at);
  final uninverted = [
    for (final t in rest)
      if (t.dia < original.dia ||
          (t.dia == original.dia && t.midi < original.midi))
        t.midi,
  ];
  final high = [
    for (final t in rest)
      if (!(t.dia < original.dia ||
          (t.dia == original.dia && t.midi < original.midi)))
        t,
  ];
  final out = [down.midiNumber, ...uninverted];
  var inverting = uninverted.isNotEmpty;
  for (final t in high) {
    // LilyPond compares pitches by letter first: a tone stays inverted while
    // it sits below the lowest uninverted one.
    inverting = inverting &&
        (t.dia + shift ~/ 12 * 7 < rest.first.dia ||
            (t.dia + shift ~/ 12 * 7 == rest.first.dia &&
                t.midi + shift < rest.first.midi));
    out.add(inverting ? t.midi + shift : t.midi);
  }
  return sounding(out);
}

bool _isBarRest(MusicElement e) =>
    e is RestElement &&
    !e.hidden &&
    e.duration.base == DurationBase.whole &&
    e.duration.dots == 0;

/// One open repeat during expansion: where its `|:` sits and how many jumps
/// back it still owes. A plain repeat owes one (body plays twice); the `pass`
/// derived from the remaining jumps drives volta-bracket selection.
class _RepeatFrame {
  final int start;

  /// Jumps back this repeat still owes; one for a plain `:|` (body plays
  /// twice), more when its endings name later passes ("1., 2." then "3.").
  int jumpsLeft;

  /// The `:|` measure this frame jumped back from, once it has. A frame whose
  /// last pass ends in a volta bracket is never closed by its own `:|` (the
  /// final ending plays past it), so a LATER `:|` seeing an exhausted frame
  /// with a different end knows the frame is stale, not its own.
  int? end;
  _RepeatFrame(this.start, {int passes = 2})
      : _passes = passes,
        jumpsLeft = passes - 1;

  final int _passes;

  /// 1 on the first time through the body, 2 after the first jump back, …
  int get pass => _passes - jumpsLeft;
}

/// How many times the repeat whose body starts at [start] is played: the
/// closing bar's [Measure.repeatTimes] (twice by default), or as often as
/// the highest pass its endings name — an ending marked "1., 2." followed by
/// "3." plays the body three times.
int _repeatPasses(List<Measure> measures, int start, {int? closingBar}) {
  var end = closingBar ?? start;
  if (closingBar == null) {
    var nested = 0;
    for (; end < measures.length; end++) {
      final measure = measures[end];
      if (end != start && measure.startRepeat) nested++;
      if (!measure.endRepeat) continue;
      if (nested == 0) break;
      nested--;
    }
  }
  if (end >= measures.length) return 2;
  final times = measures[end].repeatTimes ?? 2;
  if (measures[end].volta == null) return times;
  // The run of endings around that `:|`: back to its first ending, then on
  // through the later ones (which may close with `:|` of their own).
  var first = end;
  while (first > start && measures[first - 1].volta != null) {
    first--;
  }
  var last = end;
  while (last + 1 < measures.length &&
      measures[last + 1].volta != null &&
      !measures[last + 1].startRepeat) {
    last++;
  }
  var passes = times;
  for (var k = first; k <= last; k++) {
    for (final pass in measures[k].voltaPasses) {
      passes = max(passes, pass);
    }
  }
  return passes;
}

/// Whether the bar at [index] belongs to the last ending of its run of
/// endings — the one taken on the highest pass. On a D.C./D.S. return only
/// that ending is played.
bool _isFinalEnding(List<Measure> measures, int index) {
  var first = index;
  while (first > 0 &&
      measures[first - 1].volta != null &&
      !measures[first].startRepeat) {
    first--;
  }
  var last = index;
  while (last + 1 < measures.length &&
      measures[last + 1].volta != null &&
      !measures[last + 1].startRepeat) {
    last++;
  }
  var highest = 0;
  for (var k = first; k <= last; k++) {
    for (final pass in measures[k].voltaPasses) {
      highest = max(highest, pass);
    }
  }
  return measures[index].voltaPasses.contains(highest);
}

bool _isDaCapo(NavigationMark? n) =>
    n == NavigationMark.daCapo ||
    n == NavigationMark.daCapoAlFine ||
    n == NavigationMark.daCapoAlCoda;

bool _isDalSegno(NavigationMark? n) =>
    n == NavigationMark.dalSegno ||
    n == NavigationMark.dalSegnoAlFine ||
    n == NavigationMark.dalSegnoAlCoda;

bool _isAlFine(NavigationMark? n) =>
    n == NavigationMark.daCapoAlFine || n == NavigationMark.dalSegnoAlFine;

bool _isAlCoda(NavigationMark? n) =>
    n == NavigationMark.daCapoAlCoda || n == NavigationMark.dalSegnoAlCoda;

/// The bar a measure-repeat bar at [index] sounds: the one [Measure.
/// measureRepeat] bars back, followed back through repeat signs; [index]
/// itself for an ordinary bar (or a sign with nothing before it).
int _measureRepeatSource(List<Measure> measures, int index) {
  var at = index;
  for (var guard = 0; guard < measures.length; guard++) {
    final n = measures[at].measureRepeat;
    if (n == null || at - n < 0) return at;
    at -= n;
  }
  return index;
}

/// The measure indices in performance order: [_navExpandedOrder] over the
/// whole score, or, when [Score.sectionOrder] names sections, over each named
/// section in turn. A section runs from the bar carrying its
/// [Measure.sectionLabel] to the next labelled bar; bars before the first
/// label play once, first; a name no bar carries is skipped.
List<int> _performanceOrder(Score score, bool repeatsOnReturn) {
  final measures = score.measures;
  final labelled = [
    for (var i = 0; i < measures.length; i++)
      if (measures[i].sectionLabel != null) i,
  ];
  if (score.sectionOrder.isEmpty || labelled.isEmpty) {
    return _navExpandedOrder(measures, repeatsOnReturn: repeatsOnReturn);
  }
  List<int> section(int start, int end) => [
        for (final k in _navExpandedOrder(measures.sublist(start, end),
            repeatsOnReturn: repeatsOnReturn))
          k + start,
      ];
  final order = [if (labelled.first > 0) ...section(0, labelled.first)];
  for (final label in score.sectionOrder) {
    final at = labelled.indexWhere((i) => measures[i].sectionLabel == label);
    if (at < 0) continue;
    final end = at + 1 < labelled.length ? labelled[at + 1] : measures.length;
    order.addAll(section(labelled[at], end));
  }
  return order;
}

/// The measure indices in performance order, expanding repeat barlines,
/// voltas and navigation-mark jumps.
///
/// Supported jump semantics (the common cases):
///
/// - **Repeat barlines** expand via a stack, so **nested** repeats
///   (`|: … |: … :| … :|`) unfold correctly — the inner repeat completes each
///   time before the outer jumps back. **Voltas** select their bracket by the
///   enclosing repeat's pass number.
/// - An **end repeat with no matching start** (`… :|` with no `|:` before it,
///   the usual way a piece's opening section is written) repeats from the end
///   of the previous repeated section — the measure after the last closed
///   `:|` or final volta ending — or from the first measure if there is none.
/// - **D.C.** (da capo) returns to the first measure; **D.S.** (dal segno)
///   returns to the [NavigationMark.segno] measure. The instruction sits at
///   the end of its measure (that measure is played, then the jump happens),
///   and fires **once**.
/// - **al Fine** variants stop after the [NavigationMark.fine] measure (which
///   is otherwise ignored on the first pass); **al Coda** variants arm the
///   [NavigationMark.toCoda] mark so that the next time it is reached, play
///   jumps to the [NavigationMark.coda] measure and continues to the end.
/// - After a D.C./D.S. return the score plays **straight through** — repeat
///   barlines are not re-expanded, the standard "no repeats on the D.C./D.S."
///   default — and of each run of endings only the **last** is played. With
///   [repeatsOnReturn] ("D.C. con ripetizione") the return takes its repeats
///   and endings again, as on the first time through.
///
/// Missing navigation targets are ignored. The traversal is bounded for
/// malformed scores or unusually large repeat counts.
List<int> _navExpandedOrder(List<Measure> measures,
    {bool repeatsOnReturn = false}) {
  int? indexOf(NavigationMark target) {
    for (var i = 0; i < measures.length; i++) {
      if (measures[i].navigation == target) return i;
    }
    return null;
  }

  final segnoIndex = indexOf(NavigationMark.segno);
  final codaIndex = indexOf(NavigationMark.coda);

  final order = <int>[];
  var i = 0;
  // A stack of active repeat frames so nested `|: … |: … :| … :|` structures
  // expand correctly (the inner repeat completes before the outer jumps back).
  // Each frame counts the jumps it still owes; a plain repeat owes one (so its
  // body plays twice). `pass` for a volta is the innermost frame's pass.
  final repeats = <_RepeatFrame>[];
  // Where an unmatched `:|` jumps back to: just past the last repeated
  // section (its closing `:|` or the final volta ending), else the top.
  var sectionStart = 0;
  var navReturned = false; // a D.C./D.S. jump has already fired
  var codaArmed = false; // an al Coda return is waiting for `toCoda`
  var stopAtFine = false; // an al Fine return will stop at `fine`
  final guardLimit = max(100000, measures.length * 6 + 100);
  var guard = 0;

  while (i < measures.length) {
    // A cycle of jumps (malformed marks) stops playback where it is rather
    // than throwing: an imported score must still play.
    if (++guard > guardLimit) break;
    final measure = measures[i];
    final nav = measure.navigation;

    // Repeat/volta expansion runs only on the primary pass, unless the
    // return takes its repeats; otherwise the score plays straight through.
    final expanding = !navReturned || repeatsOnReturn;
    if (expanding) {
      // Play has moved past the final ending of an exhausted repeat: that
      // repeat is over, so its pass number must not select later voltas.
      while (repeats.isNotEmpty &&
          repeats.last.jumpsLeft == 0 &&
          measure.volta == null &&
          i > repeats.last.end!) {
        repeats.removeLast();
      }
      // A volta bracket is played only on its own pass of the enclosing repeat
      // — not of a repeat the bracket itself opens (`[2 |: … :|`).
      final enclosing = repeats.isNotEmpty && repeats.last.start == i
          ? repeats.length - 2
          : repeats.length - 1;
      final pass = enclosing < 0 ? 1 : repeats[enclosing].pass;
      final volta = measure.volta;
      if (volta != null && !measure.voltaPasses.contains(pass)) {
        i++;
        continue;
      }
      // The final ending of a volta-bracketed repeat closes that section.
      if (volta != null &&
          enclosing >= 0 &&
          repeats[enclosing].jumpsLeft == 0) {
        sectionStart = i + 1;
      }
      // Open a repeat frame on its start barline (but not when we have just
      // jumped back to it — the frame is already open).
      if (measure.startRepeat && (repeats.isEmpty || repeats.last.start != i)) {
        repeats.add(_RepeatFrame(i, passes: _repeatPasses(measures, i)));
      }
    } else if (measure.volta != null && !_isFinalEnding(measures, i)) {
      // On the return the earlier endings are passed over.
      i++;
      continue;
    }

    order.add(i);

    // Stop at Fine once an al Fine jump has armed it.
    if (stopAtFine && nav == NavigationMark.fine) break;

    // Jump to the coda once an al Coda jump has armed it.
    // With no coda to jump to, the "To Coda" mark is read as text and play
    // goes on: a file whose coda was lost still plays.
    if (codaArmed && nav == NavigationMark.toCoda && codaIndex != null) {
      codaArmed = false;
      i = codaIndex;
      continue;
    }

    // Repeat barline (primary pass only): jump back to the innermost open
    // repeat's start until it has paid its jumps, then close the frame.
    if (expanding && measure.endRepeat) {
      // An exhausted frame that ended at a different `:|` was closed by a volta
      // ending, not by this barline — drop it.
      while (repeats.isNotEmpty &&
          repeats.last.jumpsLeft == 0 &&
          repeats.last.end != i) {
        repeats.removeLast();
      }
      // No open `|:` — this `:|` implies one at the start of its section.
      if (repeats.isEmpty) {
        repeats.add(_RepeatFrame(sectionStart,
            passes: _repeatPasses(measures, sectionStart, closingBar: i)));
      }
      final frame = repeats.last;
      if (frame.jumpsLeft > 0) {
        frame.jumpsLeft -= 1;
        frame.end = i;
        i = frame.start;
        continue;
      }
      repeats.removeLast();
      sectionStart = i + 1;
    }

    // D.C./D.S. return instruction — fires once, then plays straight through.
    if (!navReturned && (_isDaCapo(nav) || _isDalSegno(nav))) {
      navReturned = true;
      stopAtFine = _isAlFine(nav);
      codaArmed = _isAlCoda(nav);
      if (_isDalSegno(nav)) {
        // No segno: the D.S. is read as text and play goes on, as when a
        // file's sign was lost (a LilyPond source playing straight through).
        if (segnoIndex == null) {
          navReturned = false;
          stopAtFine = false;
          codaArmed = false;
          i++;
          continue;
        }
        i = segnoIndex;
      } else {
        i = 0; // da capo
      }
      if (repeatsOnReturn) {
        // The return starts its repeats afresh from where it lands.
        repeats.clear();
        sectionStart = i;
      }
      continue;
    }

    i++;
  }
  return order;
}

/// The element ids sounding at [time] (rests excluded) — a convenience
/// for driving `highlightedIds` from a position in seconds mapped back
/// to whole notes.
Set<String> soundingAt(List<PlaybackNote> timeline, Fraction time) => {
      for (final note in timeline)
        if (!note.isRest &&
            note.start.compareTo(time) <= 0 &&
            time.compareTo(note.end) < 0)
          note.elementId,
    };
