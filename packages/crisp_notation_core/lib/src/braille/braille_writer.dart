/// Unicode braille export for notes, rests, chords, tuplets, and expression.
///
/// The output includes key and time signatures, accidentals, octave signs,
/// and measure separators. [multiPartToBraille] writes a section for each part.
library;

import 'dart:math' show max, min;

import '../internal/volta.dart';
import '../layout/multi_part.dart';
import '../layout/staff_system.dart' show StaffBracketKind;
import '../model/element.dart';
import '../model/measure.dart';
import '../model/score.dart';
import '../smufl/glyph_names.dart';
import '../theory/clef.dart';
import '../theory/duration.dart';
import '../theory/fraction.dart';
import '../theory/key_signature.dart';
import '../theory/pitch.dart';
import '../theory/tempo.dart';
import '../theory/time_signature.dart';

/// Renders [score] as a string of Unicode braille-music cells (U+2800…), one
/// run of notes/rests per measure with measures separated by a braille space.
///
/// Voice 1 carries the marks (slurs, dynamics, ornaments, …); voices 2–4
/// follow it in each bar as full-measure in-accord parts (`⠣⠜`) with their
/// notes, chords, rests, accidentals and ties. Chords use intervals up from
/// the lowest note in bass and tenor clefs, and down from the highest note in
/// treble and alto clefs. A clef sign marks a change of reading direction. Standard
/// key and time signatures print as a leading header. Octave signs cover
/// octaves 0–8 and clamp outside that range.
/// Written chord symbols appear on a companion line below their measure.
String scoreToBraille(Score score) => _scoreBraille(score);

/// [score]'s braille; without [header], no opening tempo, key or meter.
String _scoreBraille(Score score, {bool header = true, List<String>? bars}) {
  final out = StringBuffer();
  final first = score.measures.firstOrNull;
  final initialTempo = _barlineTempo(first) ?? score.tempo;
  final metronome = header ? _metronomeCells(initialTempo) : '';
  // Without a header, a first bar's own key or meter is a change, written
  // with the bar.
  var key =
      header ? first?.keyChange ?? score.keySignature : score.keySignature;
  var meter =
      header ? first?.timeChange ?? score.timeSignature : score.timeSignature;
  final signatures = !header
      ? ''
      : _keySignatureCells(key) +
          (meter == null ? '' : _timeSignatureCells(meter));
  out.write([metronome, signatures].where((part) => part.isNotEmpty).join(' '));
  var clef = score.clef;
  var readsUp = false; // direction indicated to the reader
  _ValueRange? valueRange;
  DurationBase? previousValue;
  Pitch? previous; // last note, for the octave-mark interval rule
  var incomingTies = const <Pitch>{};
  final dynamics = <String, List<DynamicLevel>>{};
  for (final mark in score.dynamics) {
    (dynamics[mark.elementId] ??= []).add(mark.level);
  }
  final expressions = <String, List<String>>{};
  final rehearsals = <String, List<String>>{};
  for (final annotation in score.annotations) {
    final cells = _annotationCells(annotation);
    if (cells.isEmpty) continue;
    final marks = annotation.rehearsal ? rehearsals : expressions;
    (marks[annotation.elementId] ??= []).add(cells);
  }
  final chordSymbols = _chordsByMeasure(score);
  final breaths = {
    for (final mark in score.breathMarks) mark.noteId: mark.symbol
  };
  final letRing = {for (final mark in score.laissezVibrer) mark.noteId};
  final pendingDynamics = <DynamicLevel>[];
  final (hairpinStarts, hairpinEnds) = _hairpinMarks(score);
  final (slursBefore, slursAfter) = _slurMarks(score);
  final (trillStarts, trillEnds) = _trillMarks(score);
  final (slideStarts, slideEnds, slideBars) = _slideMarks(score);
  final (pedalDown, pedalUp, pedalChanges) = _pedalMarks(score);
  final voiceSlurs = _voiceSlurs(score);
  final voiceHairpins = _voiceHairpins(score);
  var elementIndex = 0;
  var barNumber = score.measures.firstOrNull?.pickup == true ? 0 : 1;
  var followingChordLine = false;
  final repeatSources = <int?>[];
  for (var m = 0; m < score.measures.length; m++) {
    var afterWordSign = false;
    final accidentals = <int, int>{};
    final measure = score.measures[m];
    final measureChords = chordSymbols[m];
    final hasChordLine = measureChords != null;
    final measureLabel =
        hasChordLine ? '$_numberSign${_upperDigits(barNumber)} ' : '';
    final openingRehearsal = rehearsals[measure.elements.firstOrNull?.id];
    if (openingRehearsal != null) {
      if (out.isNotEmpty) out.write('\n');
      out.writeln(_rehearsalLines(openingRehearsal));
      previous = null;
    } else if (hasChordLine || followingChordLine) {
      if (out.isNotEmpty) out.write('\n');
      previous = null;
    } else if (m > 0 || out.isNotEmpty) {
      out.write(' '); // measure separator (blank cell)
    }
    followingChordLine = hasChordLine;
    final navigation = measure.navigation;
    final target = switch (navigation) {
      NavigationMark.segno => '⠬ ',
      NavigationMark.coda => '⠬⠇ ',
      _ => '',
    };
    if (target.isNotEmpty) previous = null;
    clef = measure.clefChange ?? clef;
    final inlineClefs = measure.inlineClefs.indexed.toList()
      ..sort((a, b) {
        final order = a.$2.onset.compareTo(b.$2.onset);
        return order == 0 ? a.$1.compareTo(b.$1) : order;
      });
    var clefIndex = 0;
    final barTempo = m == 0 ? null : _barlineTempo(measure);
    final tempoChanges = [
      if (barTempo case final tempo?) InlineTempoChange(Fraction.zero, tempo),
      for (final change in measure.inlineTempos)
        if (change.onset != Fraction.zero) change,
    ].where((change) => change.tempo.printed).indexed.toList()
      ..sort((a, b) {
        final order = a.$2.onset.compareTo(b.$2.onset);
        return order == 0 ? a.$1.compareTo(b.$1) : order;
      });
    var tempoIndex = 0;
    var onset = Fraction.zero;
    final buffer = StringBuffer();
    final chordColumns = <int, List<_BrailleChord>>{};
    void placeChords(int index, int column) {
      if (measureChords?[index] case final chords?) {
        (chordColumns[column] ??= []).addAll(chords);
      }
    }

    void writeTemposThrough(Fraction limit, {required bool followedByMusic}) {
      var wroteTempo = false;
      while (tempoIndex < tempoChanges.length &&
          tempoChanges[tempoIndex].$2.onset <= limit) {
        final mark = _metronomeCells(tempoChanges[tempoIndex++].$2.tempo);
        if (mark.isEmpty) continue;
        if (buffer.isNotEmpty && !buffer.toString().endsWith(' ')) {
          buffer.write(' ');
        }
        buffer.write('⠠⠄$mark⠠⠄');
        wroteTempo = true;
      }
      if (wroteTempo) {
        if (followedByMusic) buffer.write(' ');
        previous = null;
        afterWordSign = false;
      }
    }

    final volta = voltaStartsAt(score.measures, m) ? _voltaCells(measure) : '';
    if (volta.isNotEmpty) previous = null;
    if (measure.startRepeat) {
      buffer.write('⠣⠶');
      previous = null;
    }
    // Keep an inline signature separate from the music cells that follow.
    final signature = StringBuffer();
    if (m > 0 || !header) {
      if (measure.keyChange case final newKey?) {
        signature.write(_keyChangeCells(key, newKey));
        key = newKey;
      }
      if (measure.timeChange case final time?) {
        signature.write(_timeSignatureCells(time));
        meter = time;
      }
    }
    if (signature.isNotEmpty) {
      buffer.write('$signature ');
      previous = null;
    }
    writeTemposThrough(Fraction.zero, followedByMusic: true);
    final elements = measure.elements;
    final barCapacity = meter?.toFraction();
    late final markShortValues = barCapacity == null ||
        measure.pickup ||
        ((m == 0 || m == score.measures.length - 1) &&
            measure.totalDuration < barCapacity);
    if (slideBars.contains(m)) buffer.write('⠇ $_slideSign ⠇');
    final count = measure.multiRest;
    // A collapsed import can retain a rest as an anchor. Write the run once
    // while still visiting any retained anchors for expression marks.
    final restRun = count != null && elements.every((e) => e is RestElement)
        ? _multiRestCells(count)
        : null;
    if (restRun != null || elements.isEmpty) previousValue = null;
    if (restRun != null &&
        valueRange != null &&
        valueRange != _ValueRange.large) {
      buffer.write(_ValueRange.large.cells);
      valueRange = _ValueRange.large;
    }
    if (restRun != null && elements.isEmpty) {
      placeChords(0, buffer.length);
      buffer.write(restRun);
    }
    final repeat = measure.measureRepeat;
    if (repeat != null && elements.isEmpty && restRun == null) {
      // Resolve through simile marks to the written source. The model
      // stores one bar per mark, even for a two- or four-bar lookback.
      final source = repeat <= m ? repeatSources[m - repeat] : null;
      repeatSources.add(source);
      if (source == null &&
          valueRange != null &&
          valueRange != _ValueRange.large) {
        buffer.write(_ValueRange.large.cells);
        valueRange = _ValueRange.large;
      }
      placeChords(0, buffer.length);
      buffer.write(switch (source) {
        null => _restCell(DurationBase.whole),
        _ when repeat == 1 => '⠶',
        _ => '$_numberSign${_upperDigits(barNumber - source)}$_numberSign⠁',
      });
      previous = null;
      incomingTies = const {};
    } else {
      repeatSources
          .add(restRun == null && elements.isNotEmpty ? barNumber : null);
    }
    barNumber += restRun == null ? 1 : count!;
    final tupletMarks = _tupletMarks(measure);
    final split = restRun == null ? _partMeasureSplit(measure) : null;
    for (var i = 0; i < elements.length; i++, elementIndex++) {
      final element = elements[i];
      // A part-measure in-accord opens: the bar divides here.
      if (split != null && i == split.from && i > 0) {
        buffer.write(_measureDivisionSign);
        previous = null;
        afterWordSign = false;
      }
      while (clefIndex < inlineClefs.length &&
          inlineClefs[clefIndex].$2.onset <= onset) {
        clef = inlineClefs[clefIndex++].$2.clef;
      }
      writeTemposThrough(onset, followedByMusic: true);
      if (clefIndex < inlineClefs.length || tempoIndex < tempoChanges.length) {
        onset += measure.effectiveDurationAt(i);
      }
      if ((i > 0 ? rehearsals[element.id] : null) case final labels?) {
        buffer.write('⠐\n${_rehearsalLines(labels)}\n');
        accidentals.clear();
        previous = null;
        afterWordSign = false;
      }
      final chordStart = buffer.length;

      if (element is NoteElement && element.pitches.length > 1) {
        final ascending = _readsAscending(clef);
        if (ascending != readsUp) {
          buffer.write(_clefCells(clef));
          previous = null;
          afterWordSign = false;
          readsUp = ascending;
        }
      }
      if (pedalDown.contains(element.id)) {
        _writeMusicCells(
          buffer,
          pedalChanges.contains(element.id) ? '⠡⠣⠉' : '⠣⠉',
          afterWordSign: afterWordSign,
        );
        afterWordSign = false;
      }
      for (final text in expressions[element.id] ?? const <String>[]) {
        if (text.contains(' ')) {
          if (buffer.isNotEmpty && !buffer.toString().endsWith(' ')) {
            buffer.write(i > 0 ? '⠐ ' : ' ');
          }
          buffer.write('$_wordSign$text$_wordSign ');
          afterWordSign = false;
        } else {
          buffer.write('$_wordSign$text');
          afterWordSign = !text.endsWith('⠄');
        }
        previous = null;
      }
      final tuplet = tupletMarks[i] ?? '';
      if (dynamics[element.id] case final levels?) {
        pendingDynamics.addAll(levels);
      }
      if (element is NoteElement && pendingDynamics.isNotEmpty) {
        for (final level in pendingDynamics) {
          buffer.write(_dynamicCells(level));
        }
        pendingDynamics.clear();
        afterWordSign = true;
        previous = null;
      }
      if (hairpinStarts[elementIndex] case final start?) {
        buffer.write(start);
        afterWordSign = true;
        previous = null;
      }
      if (slursBefore[elementIndex] case final start?) {
        buffer.write(start);
        afterWordSign = false;
      }
      final slurAfter = slursAfter[elementIndex] ?? '';
      final base = element.duration.base;
      final graceValueSign = element is NoteElement &&
          element.graceNotes.isNotEmpty &&
          valueRange != null &&
          valueRange != _ValueRange.large;
      if (graceValueSign) valueRange = _ValueRange.large;
      final nextRange = restRun == null
          ? _valueRange(
              base,
              valueRange,
              ambiguous: _sharesValueCell(previousValue, base) ||
                  (base.flagCount >= 2 && markShortValues),
            )
          : valueRange;
      final valueSign = nextRange == valueRange ? '' : nextRange!.cells;
      valueRange = nextRange;
      if (restRun == null) previousValue = base;
      switch (element) {
        case NoteElement():
          final slide = slideStarts[element.id] ?? '';
          if (slideEnds.contains(element.id)) {
            buffer.write(_slideSign);
            afterWordSign = false;
          }
          if (graceValueSign) {
            buffer.write(_ValueRange.large.cells);
            afterWordSign = false;
          }
          final graces = element.graceNotes;
          final graceSign = graces.length == 1 &&
                  element.graceStyle == GraceStyle.appoggiatura
              ? '⠐⠢'
              : '⠢';
          for (final (index, pitch) in graces.indexed) {
            // Double the first sign in a run of four or more, then
            // restate a single sign on the final grace.
            final sign = graces.length < 4 || index == graces.length - 1
                ? graceSign
                : index == 0
                    ? graceSign * 2
                    : '';
            final accidental = _accidentalFor(pitch, key, accidentals,
                forced: false, tiedFromPrevious: false);
            final octave = _needsOctaveMark(previous, pitch)
                ? _octaveMark(pitch.octave)
                : '';
            final note = _noteCell(pitch.step, DurationBase.eighth);
            _writeMusicCells(buffer, '$sign$accidental$octave$note',
                afterWordSign: afterWordSign);
            if (element.graceTiesInto(index)) buffer.write(_noteTie);
            previous = pitch;
            afterWordSign = false;
          }
          final pitches = _pitchesInReadingOrder(element, ascending: readsUp);
          final next = i + 1 < elements.length
              ? elements[i + 1]
              : (m + 1 < score.measures.length
                  ? score.measures[m + 1].elements.firstOrNull
                  : null);
          final matching = element.hasOutgoingTie && next is NoteElement
              ? pitches
                  .map((entry) => entry.$2)
                  .toSet()
                  .intersection(next.pitches.toSet())
              : const <Pitch>{};
          final tied = matching.where(element.tiesPitchToNext).toSet();
          // A chord tie holds every pitch that appears in both chords. When a
          // shared pitch reattacks, mark each sustained pitch separately.
          final chordTie = tied.length > 1 && tied.length == matching.length;
          String accidentalFor(Pitch pitch) => _accidentalFor(
                pitch,
                key,
                accidentals,
                forced: element.showAccidental == true,
                tiedFromPrevious: incomingTies.contains(pitch),
              );
          final (refIndex, ref) = pitches.first;
          final acc = accidentalFor(ref);
          final octave =
              _needsOctaveMark(previous, ref) ? _octaveMark(ref.octave) : '';
          final articulation = _articulationPrefix(element);
          final ornament =
              _ornamentCells(element.ornament, trillStarts[element.id]);
          final head = _noteheadCells(element.noteheadForPitch(refIndex));
          final note = _noteCell(ref.step, base);
          final fingerings =
              _fingeringCells(element, pitches, ascending: readsUp);
          final ring = letRing.contains(element.id) ? '⠰⠉' : '';
          placeChords(i, graces.isEmpty ? chordStart : buffer.length);
          _writeMusicCells(buffer,
              '$tuplet$head$articulation$ornament$valueSign$acc$octave$note',
              afterWordSign: afterWordSign);
          buffer.write(_augmentationDots(element.duration.dots));
          if (fingerings.isNotEmpty) buffer.write(fingerings.first);
          if (pitches.length > 1) {
            buffer.write(ring);
            buffer.write(slide);
            if (!chordTie && tied.contains(ref)) buffer.write(_noteTie);
          }
          // Intervals are measured from the written note. Octave marks use
          // the distance from the preceding tone, including for unisons.
          final refPosition = _diatonic(ref);
          var previousTone = ref;
          for (final (index, (pitchIndex, tone)) in pitches.skip(1).indexed) {
            final position = _diatonic(tone);
            final gap = (_diatonic(previousTone) - position).abs();
            buffer.write(_noteheadCells(element.noteheadForPitch(pitchIndex)));
            buffer.write(accidentalFor(tone));
            if (gap == 0 || (index == 0 ? gap > 7 : gap >= 7)) {
              buffer.write(_octaveMark(tone.octave));
            }
            buffer.write(_intervalSign((refPosition - position).abs() % 7));
            if (index + 1 < fingerings.length) {
              buffer.write(fingerings[index + 1]);
            }
            if (index + 2 < pitches.length) {
              buffer.write(ring);
              buffer.write(slide);
              if (!chordTie && tied.contains(tone)) buffer.write(_noteTie);
            }
            previousTone = tone;
          }
          buffer.write(_tremoloCells(element));
          buffer.write(ring);
          buffer.write(slurAfter);
          buffer.write(slide);
          if (chordTie) {
            buffer.write(_chordTie);
          } else if (tied.contains(pitches.last.$2)) {
            buffer.write(_noteTie);
          }
          final endsTrill = trillEnds.contains(element.id);
          if (endsTrill) buffer.write('⠜⠄');
          if (element.articulations.contains(Articulation.fermata)) {
            buffer.write('⠣⠇');
          }
          previous = endsTrill ? null : ref;
          incomingTies = tied;
        case RestElement():
          placeChords(i, chordStart);
          if (restRun == null) {
            _writeMusicCells(buffer, '$tuplet$valueSign${_restCell(base)}',
                afterWordSign: afterWordSign);
            buffer.write(_augmentationDots(element.duration.dots));
          } else if (i == 0) {
            _writeMusicCells(buffer, restRun, afterWordSign: afterWordSign);
          }
          buffer.write(slurAfter);
          incomingTies = const {};
      }
      final breath = breaths[element.id] ??
          (element is NoteElement &&
                  element.articulations.contains(Articulation.breath)
              ? BreathSymbol.comma
              : null);
      buffer.write(switch (breath) {
        BreathSymbol.comma => '⠜⠂',
        BreathSymbol.caesura => '⠠⠌',
        null => '',
      });
      if (pedalUp.contains(element.id)) {
        buffer.write('⠡⠉');
      }
      final end = hairpinEnds[elementIndex];
      afterWordSign = end != null;
      if (end != null) {
        buffer.write(end);
        previous = null;
      }
      // Each further voice's share of the divided stretch, after the
      // first's; then the bar goes on undivided.
      if (split != null && i == split.to) {
        for (final (:voice, :start, :part) in split.parts) {
          final tuplets = _tupletMarks(measure, voice: voice);
          buffer.write(_partInAccordSign);
          buffer.write(_inAccordPart(
              part,
              {
                for (final MapEntry(:key, :value) in tuplets.entries)
                  if (key >= start) key - start: value,
              },
              key,
              ascending: readsUp,
              dynamics: dynamics,
              slurs: voiceSlurs,
              hairpins: voiceHairpins));
        }
        if (i + 1 < elements.length) buffer.write(_measureDivisionSign);
        previous = null;
        afterWordSign = false;
      }
    }
    writeTemposThrough(onset, followedByMusic: false);
    // Further voices follow the first as full-measure in-accord parts, each
    // after the in-accord sign; the next bar's first note restates its octave.
    for (var v = split == null ? 1 : 4; v < 4; v++) {
      final part = measure.voiceAt(v);
      if (!part.any((e) => e is NoteElement || e is RestElement && !e.hidden)) {
        continue;
      }
      buffer.write(_inAccordSign);
      buffer.write(_inAccordPart(part, _tupletMarks(measure, voice: v), key,
          ascending: readsUp,
          dynamics: dynamics,
          slurs: voiceSlurs,
          hairpins: voiceHairpins));
      previous = null;
    }
    // A later clef may apply only to other voices within this bar.
    if (inlineClefs.isNotEmpty) clef = inlineClefs.last.$2.clef;
    if (restRun != null && count! >= 4) previous = null;
    final label =
        navigation == null ? null : SmuflGlyph.navigationLabel(navigation);
    final closingBar = switch (measure) {
      Measure(endRepeat: true) => '⠣⠆',
      Measure(barline: BarlineStyle.doubleBar) when label != null => '⠣⠅⠄',
      Measure(barline: BarlineStyle.finalBar) when label != null => '⠣⠅',
      _ => '',
    };
    if (closingBar.isNotEmpty) {
      buffer.write(closingBar);
      previous = null;
    }
    if (label != null) {
      buffer.write(' $_wordSign${_uncontractedCells(label)}$_wordSign');
      previous = null;
    }
    final music = buffer.toString();
    final prefix = target +
        volta +
        (volta.isNotEmpty && music.isNotEmpty && _hasLeftDots(music)
            ? '⠄'
            : '');
    out.write(chordColumns.isEmpty
        ? prefix + music
        : _withChordLines(measureLabel + prefix, music, chordColumns));
    bars?.add(prefix + music);
  }
  return out.toString();
}

/// A bar whose further voices (2–4) all sound over only the same stretch
/// of it, which the first voice's notes begin and end with: the first
/// voice's first and last indices over the stretch, and each further
/// voice's elements there (from its index `start`). Null for any other bar,
/// which keeps full-measure in-accord.
({
  int from,
  int to,
  List<({int voice, int start, List<MusicElement> part})> parts
})? _partMeasureSplit(Measure measure) {
  bool silent(MusicElement e) => e is RestElement && e.hidden;
  final parts = <({int voice, int start, List<MusicElement> part})>[];
  Fraction? a, b;
  for (var v = 1; v < 4; v++) {
    final voice = measure.voiceAt(v);
    if (voice.isEmpty) continue;
    final first = voice.indexWhere((e) => !silent(e));
    final last = voice.lastIndexWhere((e) => !silent(e));
    if (first < 0) return null;
    if (voice.sublist(first, last + 1).any(silent)) return null;
    var t = Fraction.zero;
    Fraction? from, to;
    for (var i = 0; i < voice.length; i++) {
      if (i == first) from = t;
      t += measure.effectiveDurationAt(i, voice: v);
      if (i == last) to = t;
    }
    // Every further voice must divide the same stretch.
    if (a != null && (from != a || to != b)) return null;
    a = from;
    b = to;
    parts.add((voice: v, start: first, part: voice.sublist(first, last + 1)));
  }
  if (parts.isEmpty) return null;
  var t = Fraction.zero;
  int? from, to;
  for (var i = 0; i < measure.elements.length; i++) {
    if (t == a) from = i;
    t += measure.effectiveDurationAt(i);
    if (t == b) to = i;
  }
  if (from == null || to == null) return null;
  if (from == 0 && to == measure.elements.length - 1) return null;
  return (from: from, to: to, parts: parts);
}

/// The slurs within one of the further voices (2–4), as the cells after
/// each note: `⠉` after every note of a short slur, a doubled `⠉⠉` after
/// the first of four or more and `⠉` before the last.
Map<String, String> _voiceSlurs(Score score) {
  if (score.slurs.isEmpty) return const {};
  final out = <String, String>{};
  for (var v = 1; v < 4; v++) {
    final ids = [
      for (final m in score.measures)
        for (final e in m.voiceAt(v))
          if (e is NoteElement && e.id != null) e.id!,
    ];
    if (ids.isEmpty) continue;
    final order = {for (final (i, id) in ids.indexed) id: i};
    for (final slur in score.slurs) {
      final start = order[slur.startId], end = order[slur.endId];
      if (start == null || end == null || start >= end) continue;
      if (end - start >= 4) {
        out[ids[start]] = '⠉⠉';
        out[ids[end - 1]] = '⠉';
      } else {
        for (var j = start; j < end; j++) {
          out.putIfAbsent(ids[j], () => '⠉');
        }
      }
    }
  }
  return out;
}

/// The hairpins within one of the further voices (2–4): the cells before
/// each note that opens one and after each note that closes one, by id.
(Map<String, String>, Map<String, String>) _voiceHairpins(Score score) {
  final starts = <String, String>{};
  final ends = <String, String>{};
  if (score.hairpins.isEmpty) return (starts, ends);
  for (var v = 1; v < 4; v++) {
    final notes = [
      for (final m in score.measures)
        for (final e in m.voiceAt(v))
          if (e is NoteElement && e.id != null) e.id!,
    ];
    final order = {for (final (i, id) in notes.indexed) id: i};
    for (final hairpin in score.hairpins) {
      final first = order[hairpin.startId], last = order[hairpin.endId];
      if (first == null || last == null || first > last) continue;
      final (open, close) = switch (hairpin.type) {
        HairpinType.crescendo => ('⠉', '⠒'),
        HairpinType.diminuendo => ('⠙', '⠲'),
      };
      starts.update(notes[first], (c) => '$c$_wordSign$open',
          ifAbsent: () => '$_wordSign$open');
      ends.update(notes[last], (c) => '$c$_wordSign$close',
          ifAbsent: () => '$_wordSign$close');
    }
  }
  return (starts, ends);
}

/// The cells of one in-accord part: its notes, chords and rests with their
/// values, accidentals, octave marks, ties, slurs ([slurs]), dynamics
/// ([dynamics]) and hairpins ([hairpins], opening and closing cells). The part starts afresh: its first note carries an octave
/// mark, a value sign is restated where needed, and accidentals hold only
/// within the part.
String _inAccordPart(
    List<MusicElement> elements, Map<int, String> tuplets, KeySignature key,
    {required bool ascending,
    Map<String, List<DynamicLevel>> dynamics = const {},
    Map<String, String> slurs = const {},
    (
      Map<String, String>,
      Map<String, String>
    ) hairpins = (const {}, const {})}) {
  final out = StringBuffer();
  final accidentals = <int, int>{};
  Pitch? previous;
  _ValueRange? valueRange;
  DurationBase? previousValue;
  var incomingTies = const <Pitch>{};
  for (var i = 0; i < elements.length; i++) {
    final element = elements[i];
    final base = element.duration.base;
    final nextRange = _valueRange(base, valueRange,
        ambiguous: _sharesValueCell(previousValue, base));
    final valueSign = nextRange == valueRange ? '' : nextRange!.cells;
    valueRange = nextRange;
    previousValue = base;
    final tuplet = tuplets[i] ?? '';
    switch (element) {
      case NoteElement(:final pitches) when pitches.isNotEmpty:
        final ordered = _pitchesInReadingOrder(element, ascending: ascending);
        final next = i + 1 < elements.length ? elements[i + 1] : null;
        final tied = element.hasOutgoingTie && next is NoteElement
            ? {
                for (final (_, p) in ordered)
                  if (next.pitches.contains(p) && element.tiesPitchToNext(p)) p,
              }
            : const <Pitch>{};
        String accidentalFor(Pitch pitch) =>
            _accidentalFor(pitch, key, accidentals,
                forced: element.showAccidental == true,
                tiedFromPrevious: incomingTies.contains(pitch));
        final (_, ref) = ordered.first;
        // A dynamic goes before its note, which then restates its octave.
        final levels = dynamics[element.id] ?? const [];
        for (final level in levels) {
          out.write(_dynamicCells(level));
        }
        final opens = hairpins.$1[element.id] ?? '';
        out.write(opens);
        if (levels.isNotEmpty || opens.isNotEmpty) previous = null;
        final octave =
            _needsOctaveMark(previous, ref) ? _octaveMark(ref.octave) : '';
        _writeMusicCells(
            out,
            '$tuplet$valueSign${accidentalFor(ref)}$octave'
            '${_noteCell(ref.step, base)}',
            afterWordSign: levels.isNotEmpty || opens.isNotEmpty);
        out.write(_augmentationDots(element.duration.dots));
        var previousTone = ref;
        for (final (index, (_, tone)) in ordered.skip(1).indexed) {
          final gap = (_diatonic(previousTone) - _diatonic(tone)).abs();
          out.write(accidentalFor(tone));
          if (gap == 0 || (index == 0 ? gap > 7 : gap >= 7)) {
            out.write(_octaveMark(tone.octave));
          }
          out.write(
              _intervalSign((_diatonic(ref) - _diatonic(tone)).abs() % 7));
          previousTone = tone;
        }
        out.write(slurs[element.id] ?? '');
        if (tied.length > 1) {
          out.write(_chordTie);
        } else if (tied.isNotEmpty) {
          out.write(_noteTie);
        }
        // A hairpin's close is a word sign: the next note restates its
        // octave.
        final close = hairpins.$2[element.id];
        if (close != null) out.write(close);
        previous = close == null ? ref : null;
        incomingTies = tied;
      case RestElement():
        _writeMusicCells(out, '$tuplet$valueSign${_restCell(base)}',
            afterWordSign: false);
        out.write(_augmentationDots(element.duration.dots));
        incomingTies = const {};
      default:
        break;
    }
  }
  return out.toString();
}

String _multiRestCells(int count) {
  final wholeRest = _restCell(DurationBase.whole);
  return count < 4
      ? wholeRest * count
      : '$_numberSign${_upperDigits(count)}$wholeRest';
}

/// Renders a multi-part [score] section-by-section: each part's braille in turn,
/// preceded by its name as a print heading line, parts separated by a blank
/// line. A pragmatic sequential layout — every part is preserved, where the
/// single-Score [scoreToBraille] kept only the first. [partNames] override the
/// per-part heading (falls back to the part's instrument name, then `Part N`).
///
/// Two staves joined by a brace (a keyboard part) are one section, written
/// in parallels by [grandStaffToBraille] under the upper staff's heading.
String multiPartToBraille(MultiPartScore score, {List<String>? partNames}) {
  final parts = score.parts;
  if (parts.length <= 1) {
    return parts.isEmpty ? '' : scoreToBraille(parts.first);
  }
  final keyboards = {
    for (final b in score.brackets)
      if (b.kind == StaffBracketKind.brace && b.last == b.first + 1) b.first,
  };
  final buffer = StringBuffer();
  for (var i = 0; i < parts.length; i++) {
    if (i > 0) buffer.write('\n\n');
    final named =
        partNames != null && i < partNames.length && partNames[i].isNotEmpty;
    final heading = named
        ? partNames[i]
        : (parts[i].metadata.instrument ?? 'Part ${i + 1}');
    buffer.writeln(heading); // print line identifying the part
    if (keyboards.contains(i)) {
      buffer.write(grandStaffToBraille(parts[i], parts[i + 1]));
      i++;
    } else {
      buffer.write(scoreToBraille(parts[i]));
    }
  }
  return buffer.toString();
}

/// A keyboard part's [upper] and [lower] staves in section-by-section
/// format: the key and meter once, then parallels of [barsPerParallel]
/// bars, each its bar number and the right hand (`⠨⠜`) on one line, the
/// left hand (`⠸⠜`) on the next, a blank line between parallels. Each line
/// restates its first note's octave. Both staves must have the same bars.
///
/// With [barOverBar], each left-hand bar starts in the column of the
/// right-hand bar above it, the shorter of the two padded with blanks.
String grandStaffToBraille(Score upper, Score lower,
    {int barsPerParallel = 4, bool barOverBar = false}) {
  if (upper.measures.length != lower.measures.length) {
    throw ArgumentError('the two staves must have the same bars');
  }
  final first = upper.measures.firstOrNull;
  final metronome = _metronomeCells(_barlineTempo(first) ?? upper.tempo);
  final key = first?.keyChange ?? upper.keySignature;
  final meter = first?.timeChange ?? upper.timeSignature;
  final out = StringBuffer([
    metronome,
    _keySignatureCells(key) + (meter == null ? '' : _timeSignatureCells(meter)),
  ].where((part) => part.isNotEmpty).join(' '));
  final pickup = first?.pickup ?? false;
  for (var start = 0; start < upper.measures.length; start += barsPerParallel) {
    final end = min(start + barsPerParallel, upper.measures.length);
    final number = start + (pickup ? 0 : 1);
    if (out.isNotEmpty) out.write('\n\n');
    final label = '$_numberSign${_upperDigits(number)} ';
    if (barOverBar) {
      final right = <String>[], left = <String>[];
      _scoreBraille(_sliceOf(upper, start, end), header: false, bars: right);
      _scoreBraille(_sliceOf(lower, start, end), header: false, bars: left);
      final widths = [
        for (var i = 0; i < right.length && i < left.length; i++)
          max(right[i].length, left[i].length),
      ];
      String line(List<String> bars) => [
            for (var i = 0; i < widths.length; i++)
              i + 1 < widths.length ? bars[i].padRight(widths[i]) : bars[i],
          ].join(' ');
      out
        ..writeln('$label$_rightHand${line(right)}')
        ..write('${' ' * label.length}$_leftHand${line(left)}');
      continue;
    }
    out.write('$label$_rightHand');
    out.writeln(_scoreBraille(_sliceOf(upper, start, end), header: false));
    out.write(_leftHand);
    out.write(_scoreBraille(_sliceOf(lower, start, end), header: false));
  }
  return out.toString();
}

/// [braille] set in lines of at most [width] cells: each line breaks
/// between bars (at a blank cell) and its run-over lines are indented by
/// [runoverIndent] cells. A bar longer than a line is divided, the music
/// hyphen `⠐` ending each part but the last. Existing line breaks stay.
String brailleLines(String braille, {int width = 40, int runoverIndent = 2}) {
  if (width <= runoverIndent + 1) {
    throw ArgumentError.value(width, 'width', 'leaves no room for music');
  }
  final indent = ' ' * runoverIndent;
  final out = <String>[];
  for (final source in braille.split('\n')) {
    var line = '';
    void flush() {
      out.add(line);
      line = indent;
    }

    for (var word in source.split(' ').where((w) => w.isNotEmpty)) {
      final lead = line.isEmpty || line == indent ? '' : ' ';
      if (line.length + lead.length + word.length <= width) {
        line += '$lead$word';
        continue;
      }
      if (line.isNotEmpty && line != indent) flush();
      // A bar longer than a line: divided, each part but the last ending
      // in the music hyphen.
      while (line.length + word.length > width) {
        final room = width - line.length - 1;
        line += '${word.substring(0, room)}⠐';
        word = word.substring(room);
        flush();
      }
      line += word;
    }
    out.add(line);
  }
  return out.join('\n');
}

/// [braille] set on pages of [linesPerPage] lines, each [width] cells wide
/// (see [brailleLines]): each page's top line carries the [runningHead]
/// (uncontracted, centred), when given, and the braille page number (the
/// number sign and its digits) at the right margin; the music fills the
/// lines below. Pages are parted by a form feed (`\f`), as embossers
/// expect.
String braillePages(String braille,
    {int width = 40, int linesPerPage = 25, String? runningHead}) {
  if (linesPerPage < 2) {
    throw ArgumentError.value(
        linesPerPage, 'linesPerPage', 'must be 2 or more');
  }
  final lines = brailleLines(braille, width: width).split('\n');
  final head = runningHead == null ? '' : _uncontractedCells(runningHead);
  final pages = <String>[];
  for (var start = 0, page = 1;
      start < lines.length;
      start += linesPerPage - 1, page++) {
    final number = '$_numberSign${_upperDigits(page)}';
    // The head, centred, gives way to the page number.
    final room = width - number.length - 1;
    final title = head.length > room ? head.substring(0, room) : head;
    final left =
        ((width - title.length) / 2).floor().clamp(0, room - title.length);
    final top = '${' ' * left}$title'.padRight(width - number.length) + number;
    final end = min(start + linesPerPage - 1, lines.length);
    pages.add([top, ...lines.sublist(start, end)].join('\n'));
  }
  return pages.join('\n\f');
}

const _rightHand = '⠨⠜';
const _leftHand = '⠸⠜';

/// Bars [start]..[end] of [score] as a score of their own, opening in the
/// key, meter and clef in force at [start].
Score _sliceOf(Score score, int start, int end) {
  var key = score.keySignature;
  var meter = score.timeSignature;
  var clef = score.clef;
  for (final m in score.measures.take(start)) {
    key = m.keyChange ?? key;
    meter = m.timeChange ?? meter;
    clef = m.clefChange ?? clef;
    if (m.inlineClefs.isNotEmpty) {
      clef = (m.inlineClefs.toList()
            ..sort((a, b) => a.onset.compareTo(b.onset)))
          .last
          .clef;
    }
  }
  return score.copyWith(
    measures: score.measures.sublist(start, end),
    keySignature: key,
    timeSignature: meter,
    clef: clef,
  );
}

/// A braille cell from its raised dot numbers (1–6). `_cell([1,4,5])` → ⠙.
String _cell(List<int> dots) {
  var bits = 0;
  for (final d in dots) {
    bits |= 1 << (d - 1);
  }
  return String.fromCharCode(0x2800 + bits);
}

final _noteTie = _cell([4]) + _cell([1, 4]);

/// The full-measure in-accord sign, between the parts of a bar.
final _inAccordSign = _cell([1, 2, 6]) + _cell([3, 4, 5]);

/// The part-measure in-accord sign, between the parts of a divided stretch.
final _partInAccordSign = _cell([5]) + _cell([2]);

/// The measure-division sign, around a part-measure in-accord.
final _measureDivisionSign = _cell([4, 6]) + _cell([1, 3]);
final _chordTie = _cell([4, 6]) + _cell([1, 4]);

const _wordSign = '⠜';
const _slideSign = '⠈⠁';

enum _ValueRange {
  large('⠘⠣⠂'),
  small('⠠⠣⠂'),
  twoHundredFiftySixth('⠰⠣⠂');

  const _ValueRange(this.cells);

  final String cells;
}

_ValueRange? _valueRange(DurationBase base, _ValueRange? current,
    {required bool ambiguous}) {
  if (base == DurationBase.twoHundredFiftySixth) {
    return _ValueRange.twoHundredFiftySixth;
  }
  // Leave ordinary passages to meter and context. Once a range is
  // explicit, mark changes out of that range as well.
  if (current == null && !ambiguous) return null;
  return base.flagCount >= 2 ? _ValueRange.small : _ValueRange.large;
}

bool _sharesValueCell(DurationBase? previous, DurationBase next) {
  if (previous == null) return false;
  final before = previous.log2Value;
  final after = next.log2Value;
  return before >= -7 &&
      before <= 0 &&
      after >= -7 &&
      after <= 0 &&
      (before - after).abs() == 4;
}

List<String> _fingeringCells(NoteElement note, List<(int, Pitch)> readingOrder,
    {required bool ascending}) {
  if (note.fingerings.isEmpty) return const [];
  if (note.fingeringPitchIndices.isNotEmpty) {
    return [
      for (final (index, _) in readingOrder)
        note.fingeringsForPitch(index).map(_fingeringCell).join(),
    ];
  }
  final marks = note.fingerings.map(_fingeringCell).toList();
  // A full stack runs from the lowest pitch up. Retain the written stack
  // on the reference note when there is no one-to-one assignment.
  if (marks.length != note.pitches.length) return [marks.join()];
  return ascending ? marks : marks.reversed.toList();
}

String _fingeringCell(int finger) => switch (finger) {
      kFingeringThumb => '⠡⠅',
      0 || 5 => '⠅', // Open string, or the fifth finger.
      1 => '⠁',
      2 => '⠃',
      3 => '⠇',
      4 => '⠂',
      _ => '',
    };

String _noteheadCells(NoteheadShape shape) => switch (shape) {
      NoteheadShape.x => '⠢⠃',
      NoteheadShape.diamond => '⠢⠇',
      _ => '',
    };

String _tremoloCells(NoteElement note) {
  final strokes = note.tremolo;
  if (strokes == null || strokes <= 0) return '';
  // The strokes add to the flags or beams already in the written value.
  return switch (note.duration.base.flagCount + strokes) {
    1 => '⠘⠃',
    2 => '⠘⠇',
    3 => '⠘⠂',
    4 => '⠘⠅',
    5 => '⠘⠄',
    _ => '',
  };
}

String _articulationPrefix(NoteElement note) {
  final marks = note.articulations;
  if (marks.isEmpty && note.arpeggio == null) return '';
  // Bowing precedes the nuances. Within the nuances, the arpeggio comes
  // first, then staccato, accents, and tenuto (Music Braille Code §22.1).
  final arpeggio = switch (note.arpeggio) {
    Arpeggio.up => '⠜⠅',
    Arpeggio.down => '⠜⠅⠅',
    null => '',
  };
  return [
    if (marks.contains(Articulation.upBow)) '⠣⠄',
    if (marks.contains(Articulation.downBow)) '⠣⠃',
    arpeggio,
    if (marks.contains(Articulation.staccato)) '⠦',
    if (marks.contains(Articulation.staccatissimo)) '⠠⠦',
    if (marks.contains(Articulation.accent)) '⠨⠦',
    if (marks.contains(Articulation.marcato)) '⠰⠦',
    if (marks.contains(Articulation.tenuto)) '⠸⠦',
  ].join();
}

String _ornamentCells(
    Ornament? ornament, ({bool continues, int? auxiliaryAlter})? extension) {
  // The auxiliary accidental belongs to the ornament, so it leaves the
  // written note's accidental state intact.
  final ornamentAlter = ornament?.trillAccidentalAlter;
  final auxiliary =
      _accidentalCells(extension?.auxiliaryAlter ?? ornamentAlter);
  final cells = switch (ornament) {
    null => '',
    Ornament.shortTrill => '⠐⠖',
    Ornament.mordent => '⠐⠖⠇',
    Ornament.turn => '⠠⠲',
    Ornament.invertedTurn => '⠠⠲⠇',
    // No Music Braille Code sign is implemented for these; they are dropped
    // rather than brailled as a trill.
    Ornament.schleifer || Ornament.haydn || Ornament.verticalTurn => '',
    Ornament.trill ||
    Ornament.trillSharp ||
    Ornament.trillFlat ||
    Ornament.trillNatural =>
      '$auxiliary⠖',
  };
  if (extension == null) return cells;
  final trill =
      ornament == Ornament.trill || ornamentAlter != null ? '' : '$auxiliary⠖';
  final continuation = extension.continues ? '⠄⠄' : '';
  return '$cells$trill$continuation';
}

String _dynamicCells(DynamicLevel level) =>
    '$_wordSign${_uncontractedCells(level.name)}';

const _brailleLetters = '⠁⠃⠉⠙⠑⠋⠛⠓⠊⠚⠅⠇⠍⠝⠕⠏⠟⠗⠎⠞⠥⠧⠺⠭⠽⠵';

typedef _BrailleChord = ({ChordSymbol symbol, Fraction delay});
typedef _BrailleEvent = ({
  int bar,
  int index,
  Fraction start,
  Fraction end,
});

/// Resolves symbols in written order against the sounding spans of voice 1.
/// A compressed sign can take a chord at its onset. Other entries outside
/// written events keep the source anchor.
Map<int, Map<int, List<_BrailleChord>>> _chordsByMeasure(Score score) {
  if (score.chordSymbols.isEmpty) return const {};
  final byId = <String, _BrailleEvent>{};
  final spans = <_BrailleEvent>[];
  final signsAt = <Fraction, _BrailleEvent>{};
  final barLengths = <Fraction>[];
  var meter = score.timeSignature;
  var barStart = Fraction.zero;
  for (final (bar, measure) in score.measures.indexed) {
    meter = measure.timeChange ?? meter;
    final capacity = measure.capacityGiven(meter);
    final minimum = measure.pickup && measure.actualDuration == null
        ? Fraction.zero
        : capacity ?? Fraction.zero;
    final restRun = measure.multiRest;
    final runLength = restRun == null
        ? null
        : (capacity ?? Fraction(1, 1)) * Fraction(restRun, 1);
    var clock = barStart;
    for (final (index, element) in measure.elements.indexed) {
      final wholeBarRest = measure.elements.length == 1 &&
          element is RestElement &&
          !element.hidden &&
          element.duration.base == DurationBase.whole &&
          element.duration.dots == 0;
      final duration = wholeBarRest && capacity != null
          ? capacity
          : measure.effectiveDurationAt(index);
      final end = clock + duration;
      final span = (bar: bar, index: index, start: clock, end: end);
      spans.add(span);
      if (element.id case final id?) byId[id] = span;
      clock = end;
    }
    final repeat = measure.measureRepeat;
    final sourceLength = repeat != null && repeat <= bar
        ? barLengths[bar - repeat]
        : Fraction.zero;
    final minimumEnd = barStart +
        (runLength ??
            (measure.elements.isEmpty && capacity == null
                ? sourceLength
                : minimum));
    final barEnd = clock > minimumEnd ? clock : minimumEnd;
    if (measure.elements.isEmpty &&
        (restRun != null || repeat != null) &&
        barEnd > barStart) {
      signsAt[barStart] = (bar: bar, index: 0, start: barStart, end: barEnd);
    }
    barLengths.add(barEnd - barStart);
    barStart = barEnd;
  }

  _BrailleEvent? eventAt(Fraction time) {
    var low = 0;
    var high = spans.length;
    while (low < high) {
      final mid = (low + high) ~/ 2;
      if (spans[mid].end <= time) {
        low = mid + 1;
      } else {
        high = mid;
      }
    }
    return low < spans.length && spans[low].start <= time ? spans[low] : null;
  }

  final result = <int, Map<int, List<_BrailleChord>>>{};
  for (final symbol in score.chordSymbols) {
    final origin = byId[symbol.elementId];
    if (origin == null) continue;
    final time = origin.start + symbol.offset;
    final target = symbol.offset == Fraction.zero
        ? origin
        : signsAt[time] ?? eventAt(time) ?? origin;
    final events = result[target.bar] ??= {};
    (events[target.index] ??= [])
        .add((symbol: symbol, delay: time - target.start));
  }
  return result;
}

/// Lays out each pair of lines independently across rehearsal breaks.
String _withChordLines(
    String prefix, String music, Map<int, List<_BrailleChord>> columns) {
  final lines = <String>[];
  final entries = columns.entries.toList();
  var index = 0;
  var lineStart = 0;
  for (final (lineIndex, line) in music.split('\n').indexed) {
    final lineEnd = lineStart + line.length;
    final notes = StringBuffer(lineIndex == 0 ? prefix : '');
    final chords = StringBuffer();
    var cursor = 0;
    var separate = false;
    while (index < entries.length && entries[index].key <= lineEnd) {
      final entry = entries[index++];
      final column = entry.key - lineStart;
      notes.write(line.substring(cursor, column));
      final ordered = entry.value.indexed.toList()
        ..sort((a, b) {
          final order = a.$2.delay.compareTo(b.$2.delay);
          return order != 0 ? order : a.$1.compareTo(b.$1);
        });
      final minimum = chords.length +
          ((separate || ordered.first.$2.symbol.quality == ChordSymbolKind.none)
              ? 1
              : 0);
      final gap = minimum - notes.length;
      if (gap > 0) {
        notes.write(switch (gap) {
          1 => ' ',
          > 6 => '⠐ ${'⠄' * (gap - 3)} ',
          _ => '⠐${' ' * (gap - 1)}',
        });
      }
      chords.write(' ' * (notes.length - chords.length));
      separate = false;
      for (final (groupIndex, (_, (:symbol, :delay))) in ordered.indexed) {
        final noChord = symbol.quality == ChordSymbolKind.none;
        if (groupIndex > 0 && (separate || noChord)) chords.write(' ');
        if (delay > Fraction.zero) chords.write('⠤');
        chords.write(_chordSymbolCells(symbol));
        separate = symbol.bass != null || noChord;
      }
      cursor = column;
    }
    notes.write(line.substring(cursor));
    lines.add(notes.toString());
    if (chords.isNotEmpty) lines.add(chords.toString());
    lineStart = lineEnd + 1;
  }
  return lines.join('\n');
}

String _chordSymbolCells(ChordSymbol chord) {
  if (chord.quality == ChordSymbolKind.none) return '⠠⠠⠝⠉';
  String pitchCells(Pitch pitch) => '⠠${_uncontractedCells(pitch.step.name)}'
      '${pitch.alter == 0 ? '' : _accidentalCells(pitch.alter)}';
  final out = StringBuffer(pitchCells(chord.root));
  // The model's canonical suffix uses 'b' only for flats (e.g. m7b5).
  final suffix = chord.suffixText;
  var inNumber = false;
  for (var index = 0; index < suffix.length; index++) {
    final char = suffix[index];
    if (_upperDigit[char] case final digit?) {
      if (!inNumber) out.write(_numberSign);
      out.write(_cell(digit));
      inNumber = true;
      continue;
    }
    inNumber = false;
    out.write(switch (char) {
      'b' => '⠣',
      '#' => '⠩',
      '(' || ')' => '⠶',
      '/' => '⠌',
      ',' => '⠂',
      '+' => '⠬',
      '-' => '⠤',
      _ => '${char == char.toUpperCase() ? '⠠' : ''}'
          '${_uncontractedCells(char)}',
    });
  }
  if (chord.bass case final bass?) out.write('⠌${pitchCells(bass)}');
  return out.toString();
}

/// Braille letters and punctuation for the score's fixed English labels.
String _uncontractedCells(String text) {
  return text
      .toLowerCase()
      .codeUnits
      .map((code) => switch (code) {
            0x20 => ' ',
            0x2e => '⠄',
            _ => _brailleLetters[code - 0x61],
          })
      .join();
}

String _rehearsalLines(List<String> labels) =>
    labels.map((label) => '$_wordSign$label$_wordSign').join('\n');

/// Uncontracted letters, numbers, and punctuation used in score directions.
/// Expressions use lower case. Rehearsal labels retain their capitals.
String _annotationCells(Annotation annotation) {
  const punctuation = {
    ' ': ' ',
    '.': '⠄',
    ',': '⠂',
    ';': '⠆',
    ':': '⠒',
    '!': '⠖',
    '?': '⠦',
    '-': '⠤',
    '–': '⠠⠤',
    '—': '⠐⠠⠤',
    "'": '⠄',
    '’': '⠄',
    '/': '⠸⠌',
    '(': '⠐⠣',
    ')': '⠐⠜',
  };
  const accents = [
    ('àèìòù', 'aeiou', '⠘⠡'),
    ('áéíóúý', 'aeiouy', '⠘⠌'),
    ('âêîôû', 'aeiou', '⠘⠩'),
    ('äëïöüÿ', 'aeiouy', '⠘⠒'),
    ('ç', 'c', '⠘⠯'),
  ];
  final out = StringBuffer();
  final letters =
      annotation.text.trim().replaceAll(RegExp(r'\s+'), ' ').split('');
  var numeric = false;
  for (final (index, original) in letters.indexed) {
    final lower = original.toLowerCase();
    if (_upperDigit[lower] case final digit?) {
      if (!numeric) out.write(_numberSign);
      out.write(_cell(digit));
      numeric = true;
      continue;
    }
    if ((lower == '.' || lower == ',') &&
        numeric &&
        index + 1 < letters.length &&
        _upperDigit.containsKey(letters[index + 1])) {
      out.write(lower == '.' ? '⠲' : '⠂');
      continue;
    }
    final code = lower.codeUnitAt(0) - 0x61;
    if (0 <= code && code < _brailleLetters.length) {
      if (numeric && code < 10) out.write('⠰');
      if (annotation.rehearsal && original != lower) out.write('⠠');
      out.write(_brailleLetters[code]);
    } else if (punctuation[lower] case final cells?) {
      out.write(cells);
    } else {
      final group =
          accents.where((entry) => entry.$1.contains(lower)).firstOrNull;
      if (group == null) return '';
      final (marked, plain, prefix) = group;
      if (annotation.rehearsal && original != lower) out.write('⠠');
      out.write('$prefix${_uncontractedCells(plain[marked.indexOf(lower)])}');
    }
    numeric = false;
  }
  return out.toString();
}

void _writeMusicCells(StringBuffer out, String cells,
    {required bool afterWordSign}) {
  // The word sign needs a dot-3 terminator if the next music sign uses any
  // left-column dots. An intervening bar space already separates the signs.
  if (afterWordSign && _hasLeftDots(cells)) out.write(_cell([3]));
  out.write(cells);
}

bool _hasLeftDots(String cells) => (cells.codeUnitAt(0) & 7) != 0;

String _voltaCells(Measure measure) {
  final passes = measure.voltaPasses;
  final range = RegExp(r'^\s*(\d+)\.?\s*[-–]\s*(\d+)\.?\s*$')
      .firstMatch(measure.voltaText ?? '');
  if (range != null) {
    final first = int.tryParse(range[1]!);
    final last = int.tryParse(range[2]!);
    if (first != null &&
        last != null &&
        passes.length == last - first + 1 &&
        passes.indexed.every((entry) => entry.$2 == first + entry.$1)) {
      return '$_numberSign${_lowerDigits(first)}⠤${_lowerDigits(last)}';
    }
  }
  return passes.map((pass) => '$_numberSign${_lowerDigits(pass)}').join();
}

(Map<int, String>, Map<int, String>) _hairpinMarks(Score score) {
  final starts = <int, String>{};
  final ends = <int, String>{};
  if (score.hairpins.isEmpty) return (starts, ends);
  final events = score.measures.expand((measure) => measure.elements).toList();
  final order = {
    for (final (index, event) in events.indexed)
      if (event.id case final id?) id: index,
  };
  for (final hairpin in score.hairpins) {
    final first = order[hairpin.startId];
    final last = order[hairpin.endId];
    if (first == null || last == null) continue;
    var start = first;
    var end = last;
    while (start <= end && events[start] is RestElement) {
      start++;
    }
    while (start <= end && events[end] is RestElement) {
      end--;
    }
    if (start > end) continue;
    final (open, close) = switch (hairpin.type) {
      HairpinType.crescendo => ('⠉', '⠒'),
      HairpinType.diminuendo => ('⠙', '⠲'),
    };
    starts.update(start, (cells) => '$cells$_wordSign$open',
        ifAbsent: () => '$_wordSign$open');
    ends.update(end, (cells) => '$cells$_wordSign$close',
        ifAbsent: () => '$_wordSign$close');
  }
  return (starts, ends);
}

Map<String, int> _noteOrder(Score score) => {
      for (final (index, element)
          in score.measures.expand((measure) => measure.elements).indexed)
        if (element is NoteElement && element.id != null) element.id!: index,
    };

(Set<String>, Set<String>, Set<String>) _pedalMarks(Score score) {
  if (score.pedals.isEmpty) return (const {}, const {}, const {});
  final order = _noteOrder(score);
  final starts = <String>{};
  final ends = <String>{};
  final releases = <String>{};
  final singleNoteReleases = <String>{};
  for (final pedal in score.pedals) {
    final start = order[pedal.startId];
    final end = order[pedal.endId];
    if (start == null || end == null || start > end) continue;
    starts.add(pedal.startId);
    ends.add(pedal.endId);
    if (start < end) {
      releases.add(pedal.endId);
    } else {
      singleNoteReleases.add(pedal.endId);
    }
  }
  final changes = starts.intersection(releases);
  ends.removeAll(changes.difference(singleNoteReleases));
  return (starts, ends, changes);
}

(Map<String, String>, Set<String>, Set<int>) _slideMarks(Score score) {
  if (score.glissandos.isEmpty && score.portamentos.isEmpty) {
    return (const {}, const {}, const {});
  }
  final order = _noteOrder(score);
  final bars = {
    for (final (index, measure) in score.measures.indexed)
      for (final note in measure.elements.whereType<NoteElement>())
        if (note.id case final id?) id: index,
  };
  final starts = <String, String>{};
  final ends = <String>{};
  final emptyBars = <int>{};
  final spans = {
    for (final span in score.glissandos) (span.startId, span.endId),
    for (final span in score.portamentos) (span.startId, span.endId),
  };
  for (final (startId, endId) in spans) {
    final start = order[startId];
    final end = order[endId];
    if (start == null || end == null || start >= end) continue;
    if (end > start + 1) {
      starts[startId] = _slideSign * 2;
      ends.add(endId);
    } else {
      starts.putIfAbsent(startId, () => _slideSign);
    }
    for (var index = bars[startId]! + 1; index < bars[endId]!; index++) {
      final measure = score.measures[index];
      if (measure.elements.isEmpty &&
          measure.multiRest == null &&
          measure.measureRepeat == null) {
        emptyBars.add(index);
      }
    }
  }
  return (starts, ends, emptyBars);
}

(Map<String, ({bool continues, int? auxiliaryAlter})>, Set<String>) _trillMarks(
    Score score) {
  if (score.trillExtensions.isEmpty) return (const {}, const {});
  final order = _noteOrder(score);
  final starts = <String, ({bool continues, int? auxiliaryAlter})>{};
  final ends = <String>{};
  for (final trill in score.trillExtensions) {
    final start = order[trill.startId];
    final end = order[trill.endId];
    if (start == null || end == null || start > end) continue;
    final mark = (continues: start < end, auxiliaryAlter: trill.auxiliaryAlter);
    if (start < end) {
      starts[trill.startId] = mark;
      ends.add(trill.endId);
    } else {
      starts.putIfAbsent(trill.startId, () => mark);
    }
  }
  return (starts, ends);
}

(Map<int, String>, Map<int, String>) _slurMarks(Score score) {
  if (score.slurs.isEmpty) return (const {}, const {});
  final order = _noteOrder(score);
  final spans = <(int, int)>{};
  for (final slur in score.slurs) {
    final start = order[slur.startId];
    final end = order[slur.endId];
    if (start != null && end != null && start < end) spans.add((start, end));
  }
  final sorted = spans.toList()
    ..sort((a, b) {
      final start = a.$1.compareTo(b.$1);
      return start != 0 ? start : b.$2.compareTo(a.$2);
    });
  final shortStarts = <int>{};
  final shortEnds = <int>{};
  final bracketStarts = <int>{};
  final bracketEnds = <int>{};
  final connectors = <int, String>{};
  var bracketEnd = -1;
  for (final (i, (start, end)) in sorted.indexed) {
    final long = end - start >= 4;
    final overlapsNext = i + 1 < sorted.length && sorted[i + 1].$1 < end;
    // Keep an enclosing phrase in brackets. Within it, use single or
    // doubled slurs so the closing marks can identify the two layers.
    if (start >= bracketEnd && (long || overlapsNext)) {
      bracketStarts.add(start);
      bracketEnds.add(end);
      bracketEnd = end;
    } else if (long) {
      connectors[start] = '⠉⠉';
      connectors[end - 1] = '⠉';
    } else {
      shortStarts.add(start);
      shortEnds.add(end);
      for (var j = start; j < end; j++) {
        connectors.putIfAbsent(j, () => '⠉');
      }
    }
  }
  for (final shared in shortStarts.intersection(shortEnds)) {
    connectors[shared - 1] = '⠠⠉';
  }
  const open = '⠰⠃';
  const close = '⠘⠆';
  return (
    {
      for (final i in bracketStarts)
        i: bracketEnds.contains(i) ? '$open$close' : open
    },
    {
      ...connectors,
      for (final i in bracketEnds.difference(bracketStarts))
        i: '${connectors[i] ?? ''}$close',
    },
  );
}

/// One group sign at the first event of each visible tuplet in voice 1.
Map<int, String> _tupletMarks(Measure measure, {int voice = 0}) {
  final spans = TupletSpan.outermostFirst(
      measure.tupletsForVoice(voice).where((span) => !span.hidden));
  final mixed = spans.any((span) => span.actual != 3);
  final marks = <int, String>{};
  var outerEnd = -1;
  for (final span in spans) {
    final nested = span.startIndex <= outerEnd;
    // The full numeral distinguishes inner triplets and triplets alongside
    // other grouping sizes. A standalone triplet uses the compact sign.
    final sign = span.actual == 3 && !nested && !mixed
        ? '⠆'
        : '⠸${_lowerDigits(span.actual)}⠄';
    final start = span.startIndex;
    marks[start] = '${marks[start] ?? ''}$sign';
    if (!nested) outerEnd = span.endIndex;
  }
  return marks;
}

bool _readsAscending(Clef clef) => switch (clef) {
      Clef.bass ||
      Clef.bass8vb ||
      Clef.tenor ||
      Clef.baritone ||
      Clef.subbass =>
        true,
      _ => false,
    };

String _clefCells(Clef clef) => switch (clef) {
      Clef.bass || Clef.bass8vb => '⠜⠼⠇',
      Clef.tenor => '⠜⠬⠐⠇',
      Clef.baritone => '⠜⠼⠸⠇',
      Clef.subbass => '⠜⠼⠨⠇',
      Clef.alto => '⠜⠬⠇',
      Clef.soprano => '⠜⠬⠈⠇',
      Clef.mezzoSoprano => '⠜⠬⠘⠇',
      Clef.frenchViolin => '⠜⠌⠈⠇',
      _ => '⠜⠌⠇',
    };

List<(int, Pitch)> _pitchesInReadingOrder(NoteElement note,
        {required bool ascending}) =>
    note.pitches.indexed.toList()
      ..sort((left, right) {
        final (leftIndex, a) = left;
        final (rightIndex, b) = right;
        final position = _diatonic(a).compareTo(_diatonic(b));
        final order = position == 0
            ? (a.midiNumber * 100 + a.centsOffset)
                .compareTo(b.midiNumber * 100 + b.centsOffset)
            : position;
        if (order == 0) return leftIndex.compareTo(rightIndex);
        return ascending ? order : -order;
      });

/// The base note-name dots (a subset of {1,2,4,5}) — the eighth-note signs,
/// which share the dot patterns of the literary letters d–j.
const _noteNameDots = <Step, List<int>>{
  Step.c: [1, 4, 5], // d
  Step.d: [1, 5], // e
  Step.e: [1, 2, 4], // f
  Step.f: [1, 2, 4, 5], // g
  Step.g: [1, 2, 5], // h
  Step.a: [2, 4], // i
  Step.b: [2, 4, 5], // j
};

/// The value dots added to the note-name pattern (Music Braille Code): eighth
/// adds nothing, quarter adds dot 6, half adds dot 3, whole adds dots 3 and 6.
/// (16th/32nd/64th/128th reuse the same four cells — 16th↔whole, 32nd↔half,
/// 64th↔quarter, 128th↔eighth — disambiguated by context, a follow-up.)
List<int> _valueDots(DurationBase base) => switch (base) {
      DurationBase.whole ||
      DurationBase.breve ||
      DurationBase.long ||
      DurationBase.maxima ||
      DurationBase.sixteenth ||
      DurationBase.twoHundredFiftySixth =>
        [3, 6],
      DurationBase.half ||
      DurationBase.thirtySecond ||
      DurationBase.fiveHundredTwelfth =>
        [3],
      DurationBase.quarter ||
      DurationBase.sixtyFourth ||
      DurationBase.oneThousandTwentyFourth =>
        [6],
      DurationBase.eighth || DurationBase.oneHundredTwentyEighth => [],
    };

String _noteCell(Step step, DurationBase base) {
  final note = _cell([..._noteNameDots[step]!, ..._valueDots(base)]);
  // The compound breve stays distinct from a whole note with a fifth-finger
  // or open-string mark, which has the same cells as the short breve.
  return base == DurationBase.breve ? '$note⠘⠉$note' : note;
}

/// The rest sign for a value category: whole ⠍, half ⠥, quarter ⠧, eighth ⠭.
String _restCell(DurationBase base) => switch (base) {
      DurationBase.breve => '⠍⠅',
      DurationBase.whole ||
      DurationBase.long ||
      DurationBase.maxima ||
      DurationBase.sixteenth ||
      DurationBase.twoHundredFiftySixth =>
        _cell([1, 3, 4]),
      DurationBase.half ||
      DurationBase.thirtySecond ||
      DurationBase.fiveHundredTwelfth =>
        _cell([1, 3, 6]),
      DurationBase.quarter ||
      DurationBase.sixtyFourth ||
      DurationBase.oneThousandTwentyFourth =>
        _cell([1, 2, 3, 6]),
      DurationBase.eighth ||
      DurationBase.oneHundredTwentyEighth =>
        _cell([1, 3, 4, 6]),
    };

/// One augmentation-dot cell (dot 3) per notated dot.
String _augmentationDots(int dots) => _cell([3]) * dots;

/// Accidentals carry at the same written pitch within the measure. A tied
/// continuation keeps its alteration without changing the measure's state.
String _accidentalFor(Pitch pitch, KeySignature key, Map<int, int> accidentals,
    {required bool forced, required bool tiedFromPrevious}) {
  final position = _diatonic(pitch);
  final keyAlter = key.isStandard ? key.alterFor(pitch.step) * 100 : 0;
  final alteration = pitch.alter * 100 + pitch.centsOffset;
  final current = accidentals[position] ?? keyAlter;
  if (!forced && (tiedFromPrevious || alteration == current)) return '';
  final sign = switch (pitch.microtone) {
    MicrotonalAccidental.halfFlat => '⠈⠣',
    MicrotonalAccidental.halfSharp => '⠈⠩',
    MicrotonalAccidental.sesquiFlat => '⠸⠣',
    MicrotonalAccidental.sesquiSharp => '⠸⠩',
    null => _accidentalCells(pitch.alter),
  };
  if (sign.isNotEmpty) accidentals[position] = alteration;
  return sign;
}

String _accidentalCells(int? alter) => switch (alter) {
      2 => '⠩⠩',
      1 => '⠩',
      0 => '⠡',
      -1 => '⠣',
      -2 => '⠣⠣',
      _ => '',
    };

/// The octave sign for [octave], with doubled cells for octaves 0 and 8.
String _octaveMark(int octave) {
  const marks = <List<int>>[
    [4], // 1
    [4, 5], // 2
    [4, 5, 6], // 3
    [5], // 4
    [4, 6], // 5
    [5, 6], // 6
    [6], // 7
  ];
  if (octave < 1) return _cell(marks.first) * 2;
  if (octave > 7) return _cell(marks.last) * 2;
  return _cell(marks[octave - 1]);
}

/// Whether [pitch] needs an octave mark given the [previous] note, by the
/// standard rule: always on the first note; never for a 2nd/3rd; for a 4th/5th
/// only when the octave changes; always for a 6th or larger.
bool _needsOctaveMark(Pitch? previous, Pitch pitch) {
  if (previous == null) return true;
  final distance = (_diatonic(pitch) - _diatonic(previous)).abs();
  if (distance <= 2) return false; // unison, 2nd, 3rd
  if (distance <= 4) return previous.octave != pitch.octave; // 4th, 5th
  return true; // 6th or more
}

/// A note's absolute diatonic position (octave × 7 + letter index), for
/// measuring letter-name intervals.
int _diatonic(Pitch pitch) => pitch.octave * 7 + pitch.step.index;

/// The braille chord sign for [steps] diatonic steps, reduced modulo seven.
String _intervalSign(int steps) => switch (steps) {
      1 => _cell([3, 4]), // 2nd
      2 => _cell([3, 4, 6]), // 3rd
      3 => _cell([3, 4, 5, 6]), // 4th
      4 => _cell([3, 5]), // 5th
      5 => _cell([3, 5, 6]), // 6th
      6 => _cell([2, 5]), // 7th
      _ => _cell([3, 6]), // octave or marked unison
    };

/// At a barline, prefer the last printable inline mark at offset zero.
Tempo? _barlineTempo(Measure? measure) {
  if (measure == null) return null;
  for (final change in measure.inlineTempos.reversed) {
    if (change.onset == Fraction.zero &&
        _metronomeCells(change.tempo).isNotEmpty) {
      return change.tempo;
    }
  }
  return measure.tempoChange;
}

String _metronomeCells(Tempo? tempo) {
  if (tempo == null ||
      !tempo.printed ||
      !tempo.bpm.isFinite ||
      tempo.bpm <= 0) {
    return '';
  }
  final number = tempo.bpm.toString().replaceFirst(RegExp(r'\.0$'), '');
  if (!RegExp(r'^\d+(?:\.\d+)?$').hasMatch(number)) return '';
  final digits = number
      .split('')
      .map((d) => d == '.' ? '⠲' : _cell(_upperDigit[d]!))
      .join();
  final base = tempo.beatUnit;
  final value = _valueRange(base, null, ambiguous: base.flagCount >= 2);
  final signature = _noteCell(Step.c, base);
  return '${value?.cells ?? ''}$signature${_augmentationDots(tempo.dots)}'
      '⠶$_numberSign$digits';
}

/// The braille cells for a standard key signature (empty for C major / atonal).
String _keySignatureCells(KeySignature key) =>
    _signatureAccidentals(key.fifths.abs(), key.fifths > 0 ? '⠩' : '⠣');

String _keyChangeCells(KeySignature previous, KeySignature next) {
  if (previous.fifths == next.fifths) return '';
  final kept = previous.fifths.sign == next.fifths.sign ? next.fifths.abs() : 0;
  final cancelled = previous.fifths.abs() - kept;
  return '${_signatureAccidentals(cancelled, '⠡')}${_keySignatureCells(next)}';
}

String _signatureAccidentals(int count, String sign) {
  if (count <= 0) return '';
  return count <= 3 ? sign * count : _numberSign + _upperDigits(count) + sign;
}

/// Braille meter signs follow the printed symbols and grouping.
String _timeSignatureCells(TimeSignature time) {
  final primary = switch (time.symbol) {
    TimeSymbol.common => '⠨⠉',
    TimeSymbol.cut => '⠸⠉',
    TimeSymbol.numeric => '$_numberSign'
        '${(time.components ?? [time.beats]).map(_upperDigits).join('⠬')}'
        '${_lowerDigits(time.beatUnit)}',
  };
  final alternate = time.alternate;
  return alternate == null ? primary : primary + _timeSignatureCells(alternate);
}

/// The braille number sign (dots 3-4-5-6), prefacing numeric signs.
final String _numberSign = _cell([3, 4, 5, 6]);

/// Upper-cell digits (the letters a–j), for a numerator and counts.
String _upperDigits(int value) =>
    value.toString().split('').map((d) => _cell(_upperDigit[d]!)).join();

/// Lower-cell digits (a–j shifted down a row), for a time-signature denominator.
String _lowerDigits(int value) =>
    value.toString().split('').map((d) => _cell(_lowerDigit[d]!)).join();

const _upperDigit = <String, List<int>>{
  '1': [1], '2': [1, 2], '3': [1, 4], '4': [1, 4, 5], '5': [1, 5], //
  '6': [1, 2, 4], '7': [1, 2, 4, 5], '8': [1, 2, 5], '9': [2, 4],
  '0': [2, 4, 5],
};

const _lowerDigit = <String, List<int>>{
  '1': [2], '2': [2, 3], '3': [2, 5], '4': [2, 5, 6], '5': [2, 6], //
  '6': [2, 3, 5], '7': [2, 3, 5, 6], '8': [2, 3, 6], '9': [3, 5],
  '0': [3, 5, 6],
};
