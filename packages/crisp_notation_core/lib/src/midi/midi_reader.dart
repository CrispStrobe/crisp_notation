/// Imports Standard MIDI File tracks as quantized notation. Each decoded
/// staff groups simultaneous notes into chords and reconstructs ties at
/// measure boundaries. MIDI pitch spelling is inferred with sharps.
library;

import 'dart:collection';
import 'dart:convert';
import 'dart:typed_data';

import '../layout/multi_part.dart';
import '../model/element.dart';
import '../model/measure.dart';
import '../model/score.dart';
import '../theory/clef.dart';
import '../theory/duration.dart';
import '../theory/fraction.dart';
import '../theory/pitch.dart';
import '../theory/tempo.dart';
import '../theory/time_signature.dart';

/// One decoded note: absolute ticks, pitch, and instrument at note-on.
class _Note {
  final int start;
  final int end;
  final int key;
  final int velocity;
  final int channel;
  final int? program;

  /// The channel's pitch bend at the note's start, in cents.
  final int cents;
  _Note(
      this.start, this.end, this.key, this.velocity, this.channel, this.program,
      [this.cents = 0]);
}

class _Track {
  final notes = <_Note>[];
  final pedalSpans = <int, List<(int, int)>>{};
  final tempos = <int, Tempo>{};
  String? name;
  final meters = <int, TimeSignature>{};

  ScoreMetadata metadata(int index, {bool fallbackName = true}) {
    final percussion =
        notes.isNotEmpty && notes.every((note) => note.channel == 9);
    final programs = {for (final note in notes) note.program};
    return ScoreMetadata(
      instrument: name ?? (fallbackName ? 'Track ${index + 1}' : null),
      midiProgram: !percussion && programs.length == 1 ? programs.single : null,
      isPercussion: percussion,
    );
  }
}

class _MidiFile {
  final int format;
  final int ticksPerQuarter;
  final List<_Track> tracks;

  _MidiFile(this.format, this.ticksPerQuarter, this.tracks);

  List<_Track> get musicalTracks => [
        for (final track in tracks)
          if (track.notes.isNotEmpty) track,
      ];

  // The format-1 conductor is normally the first track. Some files put the
  // global metadata on the first instrument track instead.
  Map<int, TimeSignature> get meters {
    for (final track in tracks) {
      if (track.meters.isNotEmpty) return track.meters;
    }
    return const {};
  }

  Map<int, Tempo> get tempos {
    for (final track in tracks) {
      if (track.tempos.isNotEmpty) return track.tempos;
    }
    return const {};
  }

  void checkSharedTimeline() {
    if (format == 2) {
      throw const FormatException('MIDI format 2 uses independent sequences');
    }
  }
}

/// Notes with a shared onset and release on a sixteenth-note grid.
class _ChordSpan {
  final int start;
  int end;
  final List<int> keys;
  int velocity;
  Set<(_Track, int)>? pedalSources;

  /// The bend each key sounds with, in cents, where it is not 0.
  final Map<int, int> cents = {};

  _ChordSpan(this.start, this.end, int key, this.velocity, [int bend = 0])
      : keys = [key] {
    if (bend != 0) cents[key] = bend;
  }

  void include(int key, int release, int attack, [int bend = 0]) {
    keys.add(key);
    if (bend != 0) cents[key] = bend;
    if (release > end) end = release;
    if (attack > velocity) velocity = attack;
  }
}

/// Parses MIDI into a [Score]. The default merges tracks into one staff.
/// Specify a zero-based [trackIndex] to select a musical track, skipping
/// tracks that contain no notes. Single tracks use up to four notation voices
/// to retain overlapping note lengths. See [multiPartScoreFromMidi] for an
/// ensemble.
Score scoreFromMidi(Uint8List bytes, {int? trackIndex}) {
  final file = _readMidi(bytes);
  final tracks = file.musicalTracks;
  if (trackIndex == null) {
    final metadata = tracks.length == 1
        ? tracks.single.metadata(0, fallbackName: false)
        : const ScoreMetadata();
    return _buildScore(tracks, file.ticksPerQuarter, file.meters,
        metadata: metadata,
        tempos: file.tempos,
        separateVoices: tracks.length <= 1);
  }
  if (trackIndex < 0 || trackIndex >= tracks.length) {
    throw FormatException('no MIDI musical track at index $trackIndex');
  }
  final track = tracks[trackIndex];
  return _buildScore([track], file.ticksPerQuarter,
      file.format == 2 ? track.meters : file.meters,
      metadata: track.metadata(trackIndex),
      tempos: file.format == 2 ? track.tempos : file.tempos,
      separateVoices: true);
}

/// Lists musical tracks in the same order used by [scoreFromMidi] and
/// [multiPartScoreFromMidi]. Conductor and other note-less tracks are skipped.
List<String> midiTrackNames(Uint8List bytes) {
  final file = _readMidi(bytes);
  return [
    for (final (index, track) in file.musicalTracks.indexed)
      track.name ?? 'Track ${index + 1}',
  ];
}

/// Imports a format-0 or format-1 MIDI file as aligned staves, one per musical
/// track. All parts use the conductor's meter and tempo changes.
/// A meter change within a bar closes it at the nearest sixteenth note.
/// A track with more than four independent overlaps uses a single-voice
/// approximation.
MultiPartScore multiPartScoreFromMidi(Uint8List bytes) {
  final file = _readMidi(bytes)..checkSharedTimeline();
  final tracks = file.musicalTracks;
  final tpq = file.ticksPerQuarter;
  final meters = file.meters;
  final tempos = file.tempos;
  if (tracks.isEmpty) {
    return MultiPartScore([_buildScore(const [], tpq, meters, tempos: tempos)]);
  }

  var end = 0;
  for (final track in tracks) {
    for (final note in track.notes) {
      final onset = _sixteenthUnits(note.start, tpq);
      final finish = _sixteenthUnits(note.end, tpq);
      final noteEnd = finish > onset ? finish : onset + 1;
      if (noteEnd > end) end = noteEnd;
    }
  }
  if (end > _maxMidiUnits) {
    throw const FormatException('MIDI parts extend beyond supported range');
  }
  // A sparse file may have many short tracks and one very late note. Bound
  // the total number of padded measures before constructing the score.
  final grid = _measureGrid(end, tpq, meters, tempos,
      maxBars: _maxMidiUnits ~/ tracks.length);
  return MultiPartScore([
    for (final (index, track) in tracks.indexed)
      _buildScore([track], tpq, meters,
          metadata: track.metadata(index),
          tempos: tempos,
          sharedGrid: grid,
          idPrefix: 'p${index}e',
          separateVoices: true),
  ]);
}

_MidiFile _readMidi(Uint8List bytes) {
  final r = _ByteReader(bytes);
  if (!r.matchAscii('MThd')) {
    throw const FormatException('not a MIDI file (missing MThd)');
  }
  final headerLen = r.u32();
  if (headerLen < 6) throw const FormatException('bad MThd length');
  final format = r.u16();
  if (format > 2) throw FormatException('unknown MIDI format $format');
  final trackCount = r.u16();
  final division = r.u16();
  r.skip(headerLen - 6);
  if (division & 0x8000 != 0 || division == 0) {
    throw const FormatException('unsupported MIDI division (SMPTE or zero)');
  }
  final tracks = <_Track>[];
  for (var index = 0; index < trackCount; index++) {
    if (!r.matchAscii('MTrk')) {
      throw const FormatException('malformed track (missing MTrk)');
    }
    final length = r.u32();
    final end = r.pos + length;
    if (end > bytes.length) throw const FormatException('truncated MIDI track');
    tracks
        .add(_readTrack(_ByteReader(Uint8List.sublistView(bytes, r.pos, end))));
    r.pos = end;
  }
  return _MidiFile(format, division, tracks);
}

_Track _readTrack(_ByteReader r) {
  final track = _Track();
  final programs = <int, int>{};
  final pedalDown = <int, int>{};
  final pending =
      <int, Queue<({int start, int velocity, int? program, int cents})>>{};
  // The pitch bend on each channel, in cents (±2 semitones full range).
  final bends = <int, int>{};
  var tick = 0;
  int? status;

  void noteOff(int channel, int key) {
    final queue = pending[channel << 8 | key];
    if (queue == null || queue.isEmpty) return;
    final (:start, :velocity, :program, :cents) = queue.removeFirst();
    if (tick > start) {
      track.notes
          .add(_Note(start, tick, key, velocity, channel, program, cents));
    }
  }

  void pedalUp(int channel, int start) {
    if (tick > start) (track.pedalSpans[channel] ??= []).add((start, tick));
  }

  while (r.pos < r.bytes.length) {
    tick += r.varLen();
    var b = r.u8();
    if (b < 0x80) {
      if (status == null) {
        throw const FormatException('running status with no prior status');
      }
      r.pos--;
      b = status;
    } else if (b < 0xF0) {
      status = b;
    }

    if (b == 0xFF) {
      final type = r.u8();
      final data = r.take(r.varLen());
      if (type == 0x2F) break;
      if (type == 0x58 && data.length >= 2) {
        // Reject out-of-range meter fields before the measure packing loop.
        final meter =
            TimeSignature.tryParse(data[0], data[1] < 31 ? 1 << data[1] : 0);
        if (meter != null) track.meters[tick] = meter;
      } else if (type == 0x51 && data.length == 3) {
        final microseconds = (data[0] << 16) | (data[1] << 8) | data[2];
        if (microseconds > 0) {
          track.tempos[tick] = Tempo(60000000 / microseconds, printed: false);
        }
      } else if (type == 0x03 && track.name == null) {
        final name = utf8.decode(data, allowMalformed: true).trim();
        if (name.isNotEmpty) track.name = name;
      }
      continue;
    }
    if (b == 0xF0 || b == 0xF7) {
      r.skip(r.varLen());
      continue;
    }

    final channel = b & 0x0F;
    switch (b & 0xF0) {
      case 0x80:
        final key = r.u8();
        r.u8();
        noteOff(channel, key);
      case 0x90:
        final key = r.u8();
        final velocity = r.u8();
        if (velocity == 0) {
          noteOff(channel, key);
        } else {
          (pending[channel << 8 | key] ??= Queue()).add((
            start: tick,
            velocity: velocity,
            program: programs[channel],
            cents: bends[channel] ?? 0,
          ));
        }
      case 0xB0:
        final controller = r.u8();
        final value = r.u8();
        if (controller == 64 && channel != 9) {
          if (value >= 64) {
            pedalDown.putIfAbsent(channel, () => tick);
          } else if (pedalDown.remove(channel) case final start?) {
            pedalUp(channel, start);
          }
        }
      case 0xE0:
        final value = r.u8() | r.u8() << 7;
        final cents = ((value - 8192) * 200 / 8192).round();
        // A wheel a cent or two off centre is not a tuning.
        bends[channel] = cents.abs() <= 2 ? 0 : cents;
      case 0xA0:
        r.u8();
        r.u8();
      case 0xC0:
        programs[channel] = r.u8().clamp(0, 127);
      case 0xD0:
        r.u8();
      default:
        throw FormatException(
            'unexpected MIDI status 0x${b.toRadixString(16)}');
    }
  }
  pedalDown.forEach(pedalUp);
  return track;
}

const _maxMidiUnits = 1 << 20;
int _sixteenthUnits(int ticks, int tpq) => (ticks / (tpq / 4)).round();
int _measureUnits(TimeSignature meter) => meter.beats * 16 ~/ meter.beatUnit;

typedef _MidiBar = ({
  int start,
  int end,
  TimeSignature? timeChange,
  Tempo? tempoChange,
  List<InlineTempoChange> inlineTempos,
  Fraction? actualDuration,
});
typedef _MidiGrid = ({
  TimeSignature initial,
  Tempo? tempo,
  List<_MidiBar> bars
});

_MidiGrid _measureGrid(
  int end,
  int tpq,
  Map<int, TimeSignature> meters,
  Map<int, Tempo> tempos, {
  int maxBars = _maxMidiUnits,
}) {
  final atUnit = <int, ({int tick, TimeSignature meter})>{};
  for (final MapEntry(key: tick, value: meter) in meters.entries) {
    final unit = _sixteenthUnits(tick, tpq);
    if (unit == 0 || unit < end) atUnit[unit] = (tick: tick, meter: meter);
  }
  final initial = atUnit[0]?.meter ?? TimeSignature.fourFour;
  var previous = initial;
  final changes = <MapEntry<int, ({int tick, TimeSignature meter})>>[];
  final sorted = atUnit.entries.toList()
    ..sort((a, b) => a.key.compareTo(b.key));
  for (final change in sorted) {
    if (change.value.meter != previous) {
      changes.add(change);
      previous = change.value.meter;
    }
  }

  // Meter changes are quantized together with the notes. When a tempo appears
  // on the same tick, carry it to the resulting barline. Other tempo offsets
  // retain MIDI's original tick resolution.
  final moved = {
    if (atUnit[0] case final opening?) opening.tick: Fraction.zero,
    for (final change in changes) change.value.tick: Fraction(change.key, 16),
  };
  final temposAt = {
    for (final MapEntry(key: tick, value: tempo) in tempos.entries)
      moved[tick] ?? Fraction(tick, 4 * tpq): tempo,
  };
  final orderedTempos = temposAt.entries.toList()
    ..sort((a, b) => a.key.compareTo(b.key));
  final finish = Fraction(end, 16);
  var tempoIndex = 0;
  final bars = <_MidiBar>[];
  var cursor = 0;
  var index = 0;
  var meter = initial;
  do {
    if (bars.length == maxBars) {
      throw const FormatException('MIDI parts extend beyond supported range');
    }
    TimeSignature? timeChange;
    if (index < changes.length && changes[index].key == cursor) {
      meter = timeChange = changes[index++].value.meter;
    }

    final regularEnd = cursor + _measureUnits(meter);
    final stop = index < changes.length && changes[index].key < regularEnd
        ? changes[index].key
        : regularEnd;
    final startTime = Fraction(cursor, 16);
    final stopTime = Fraction(stop, 16);
    Tempo? tempoChange;
    final inlineTempos = <InlineTempoChange>[];
    while (tempoIndex < orderedTempos.length) {
      final MapEntry(key: at, value: tempo) = orderedTempos[tempoIndex];
      if (at >= stopTime || at >= finish) break;
      if (at == startTime) {
        if (cursor != 0) tempoChange = tempo;
      } else {
        inlineTempos.add(InlineTempoChange(at - startTime, tempo));
      }
      tempoIndex++;
    }
    bars.add((
      start: cursor,
      end: stop,
      timeChange: timeChange,
      tempoChange: tempoChange,
      inlineTempos: inlineTempos,
      actualDuration: stop < regularEnd ? Fraction(stop - cursor, 16) : null,
    ));
    cursor = stop;
  } while (cursor < end);

  return (initial: initial, tempo: temposAt[Fraction.zero], bars: bars);
}

Score _buildScore(
  List<_Track> tracks,
  int tpq,
  Map<int, TimeSignature> meters, {
  ScoreMetadata metadata = const ScoreMetadata(),
  Map<int, Tempo> tempos = const {},
  _MidiGrid? sharedGrid,
  String idPrefix = 'e',
  bool separateVoices = false,
}) {
  final voices = (separateVoices
          ? _separateVoices(_chordSpans(tracks, tpq, keepReleases: true))
          : null) ??
      [_chordSpans(tracks, tpq, keepReleases: false)];
  var end = sharedGrid?.bars.last.end ?? 0;
  for (final voice in voices) {
    if (voice.isNotEmpty && voice.last.end > end) end = voice.last.end;
  }

  final grid = sharedGrid ?? _measureGrid(end, tpq, meters, tempos);
  var idCounter = 0;
  String id() => '$idPrefix${idCounter++}';
  final packed = <Map<int, List<MusicElement>>>[];
  final pedals = <Pedal>{};
  for (final (index, voice) in voices.indexed) {
    final anchors = <(_Track, int), List<_PedalAnchor>>{};
    packed.add(_packVoice(voice, grid.bars, end, id,
        primary: index == 0, pedalAnchors: anchors));
    for (final MapEntry(key: (track, channel), value: notes)
        in anchors.entries) {
      pedals.addAll(_anchorPedals(track.pedalSpans[channel]!, notes, tpq));
    }
  }
  final measures = <Measure>[
    for (final (index, bar) in grid.bars.indexed)
      Measure(
        packed[0][index] ?? [RestElement(NoteDuration.whole, id: id())],
        voice2: packed.length > 1 ? packed[1][index] ?? const [] : const [],
        voice3: packed.length > 2 ? packed[2][index] ?? const [] : const [],
        voice4: packed.length > 3 ? packed[3][index] ?? const [] : const [],
        timeChange: bar.timeChange,
        tempoChange: bar.tempoChange,
        inlineTempos: bar.inlineTempos,
        actualDuration: bar.actualDuration,
      ),
  ];
  return Score(
    clef: metadata.isPercussion ? Clef.percussion : Clef.treble,
    timeSignature: grid.initial,
    tempo: grid.tempo,
    measures: measures,
    pedals: pedals.toList(),
    metadata: metadata,
  );
}

List<_ChordSpan> _chordSpans(
  List<_Track> tracks,
  int tpq, {
  required bool keepReleases,
}) {
  final groups = <(int, int), _ChordSpan>{};
  for (final (track, note) in tracks.expand(
    (track) => track.notes.map((note) => (track, note)),
  )) {
    final start = _sixteenthUnits(note.start, tpq);
    final release = _sixteenthUnits(note.end, tpq);
    final end = release > start ? release : start + 1;
    // Bound the score's quantized length before allocating any measures.
    if (end > _maxMidiUnits) {
      throw const FormatException('MIDI note extends beyond supported range');
    }
    final key = (start, keepReleases ? end : 0);
    if (groups[key] case final chord?) {
      chord.include(note.key, end, note.velocity, note.cents);
    } else {
      groups[key] = _ChordSpan(start, end, note.key, note.velocity, note.cents);
    }
    if (track.pedalSpans.containsKey(note.channel)) {
      (groups[key]!.pedalSources ??= {}).add((track, note.channel));
    }
  }

  final ordered = groups.values.toList()
    ..sort((a, b) {
      final onset = a.start.compareTo(b.start);
      return onset != 0 ? onset : b.end.compareTo(a.end);
    });
  for (final (index, chord) in ordered.indexed) {
    chord.keys.sort();
    if (!keepReleases && index + 1 < ordered.length) {
      final next = ordered[index + 1].start;
      if (chord.end > next) chord.end = next;
    }
  }
  return ordered;
}

/// Assigns intervals to the first free lane. With chords sorted by onset,
/// a fifth occupied lane means the staff's four voices cannot fit them.
List<List<_ChordSpan>>? _separateVoices(List<_ChordSpan> chords) {
  final voices = <List<_ChordSpan>>[[]];
  for (final chord in chords) {
    final available = voices
        .indexWhere((voice) => voice.isEmpty || voice.last.end <= chord.start);
    if (available >= 0) {
      voices[available].add(chord);
    } else if (voices.length < 4) {
      voices.add([chord]);
    } else {
      return null;
    }
  }
  return voices;
}

typedef _PedalAnchor = ({int start, int end, String id});

/// Projects controller times onto note fragments of one notation voice.
List<Pedal> _anchorPedals(
    List<(int, int)> spans, List<_PedalAnchor> notes, int tpq) {
  final pedals = <Pedal>[];
  var first = 0;
  int? precedingRelease;
  for (final (press, release) in spans) {
    final start = _sixteenthUnits(press, tpq);
    final quantizedEnd = _sixteenthUnits(release, tpq);
    final end = quantizedEnd > start ? quantizedEnd : start + 1;
    while (first < notes.length && notes[first].end <= start) {
      first++;
    }
    if (first == notes.length) break;
    if (notes[first].start >= end) continue;
    var last = first;
    while (last + 1 < notes.length && notes[last + 1].start < end) {
      last++;
    }
    // At a retake the release and next press share the new note's anchor.
    final startId = notes[first].id;
    if (press == precedingRelease) {
      final previous = pedals.removeLast();
      pedals.add(Pedal(previous.startId, startId));
    }
    pedals.add(Pedal(startId, notes[last].id));
    precedingRelease = release;
  }
  return pedals;
}

/// Places one lane into bars, splitting notes with ties where necessary.
/// The primary voice supplies the bar duration. Other voices only get
/// transparent leading rests inside bars where they actually play.
Map<int, List<MusicElement>> _packVoice(
  List<_ChordSpan> chords,
  List<_MidiBar> grid,
  int end,
  String Function() id, {
  required bool primary,
  required Map<(_Track, int), List<_PedalAnchor>> pedalAnchors,
}) {
  final bars = <int, List<MusicElement>>{};
  var barIndex = 0;
  void advanceTo(int position) {
    while (position >= grid[barIndex].end) {
      barIndex++;
    }
  }

  void write(int start, int end, [_ChordSpan? chord]) {
    final pitches = chord?.keys
        .map((key) => _pitchFromMidi(key, chord.cents[key] ?? 0))
        .toList();
    var position = start;
    while (position < end) {
      advanceTo(position);
      final boundary = grid[barIndex].end;
      final stop = end < boundary ? end : boundary;
      final elements = bars.putIfAbsent(barIndex, () => []);
      for (final units in _decomposeUnits(stop - position)) {
        final elementId = id();
        if (chord?.pedalSources case final sources?) {
          for (final source in sources) {
            (pedalAnchors[source] ??= [])
                .add((start: position, end: position + units, id: elementId));
          }
        }
        position += units;
        final duration = _durationOfUnits(units);
        elements.add(chord == null
            ? RestElement(duration, id: elementId, hidden: !primary)
            : NoteElement(
                pitches: pitches!,
                duration: duration,
                tieToNext: position < end,
                velocity: chord.velocity,
                id: elementId,
              ));
      }
    }
  }

  var cursor = 0;
  for (final chord in chords) {
    if (!primary) advanceTo(chord.start);
    final barStart = grid[barIndex].start;
    write(primary || cursor > barStart ? cursor : barStart, chord.start);
    write(chord.start, chord.end, chord);
    cursor = chord.end;
  }
  if (primary) write(cursor, end);
  return bars;
}

/// Decomposes [units] sixteenth-note units into a descending list of writable
/// note-value sizes, each a single note. Includes dotted (·1.5) and
/// double-dotted (·1.75) values, largest first, so a 6-unit span reads as one
/// dotted quarter rather than a quarter tied to an eighth. Any leftover that
/// isn't a single value ties on (e.g. 5 → quarter + sixteenth).
List<int> _decomposeUnits(int units) {
  // whole·(1|1.5|1.75), half·(…), quarter·(…), eighth·(1|1.5), sixteenth.
  const sizes = [24, 16, 14, 12, 8, 7, 6, 4, 3, 2, 1];
  final out = <int>[];
  var remaining = units;
  for (final size in sizes) {
    while (remaining >= size) {
      out.add(size);
      remaining -= size;
    }
  }
  return out;
}

NoteDuration _durationOfUnits(int units) => switch (units) {
      24 => const NoteDuration(DurationBase.whole, dots: 1),
      16 => NoteDuration.whole,
      14 => const NoteDuration(DurationBase.half, dots: 2),
      12 => const NoteDuration(DurationBase.half, dots: 1),
      8 => NoteDuration.half,
      7 => const NoteDuration(DurationBase.quarter, dots: 2),
      6 => const NoteDuration(DurationBase.quarter, dots: 1),
      4 => NoteDuration.quarter,
      3 => const NoteDuration(DurationBase.eighth, dots: 1),
      2 => NoteDuration.eighth,
      _ => NoteDuration.sixteenth,
    };

/// Spells a MIDI key as a [Pitch] using sharps (the common default), bent
/// by [cents]: a bend past a quarter tone moves to the nearer key.
Pitch _pitchFromMidi(int key, [int cents = 0]) {
  while (cents > 50) {
    key++;
    cents -= 100;
  }
  while (cents < -50) {
    key--;
    cents += 100;
  }
  const table = [
    (Step.c, 0), (Step.c, 1), (Step.d, 0), (Step.d, 1), //
    (Step.e, 0), (Step.f, 0), (Step.f, 1), (Step.g, 0),
    (Step.g, 1), (Step.a, 0), (Step.a, 1), (Step.b, 0),
  ];
  final (step, alter) = table[key % 12];
  return Pitch(step, alter: alter, octave: key ~/ 12 - 1, cents: cents);
}

/// A minimal big-endian byte cursor over a [Uint8List].
class _ByteReader {
  final Uint8List bytes;
  int pos = 0;
  _ByteReader(this.bytes);

  int u8() {
    if (pos >= bytes.length) throw const FormatException('unexpected end');
    return bytes[pos++];
  }

  int u16() => (u8() << 8) | u8();

  int u32() => (u8() << 24) | (u8() << 16) | (u8() << 8) | u8();

  /// Reads a MIDI variable-length quantity.
  int varLen() {
    var value = 0;
    for (var i = 0; i < 4; i++) {
      final b = u8();
      value = (value << 7) | (b & 0x7F);
      if (b & 0x80 == 0) return value;
    }
    throw const FormatException('variable-length quantity too long');
  }

  List<int> take(int n) {
    if (pos + n > bytes.length) throw const FormatException('unexpected end');
    final slice = bytes.sublist(pos, pos + n);
    pos += n;
    return slice;
  }

  void skip(int n) {
    if (pos + n > bytes.length) throw const FormatException('unexpected end');
    pos += n;
  }

  bool matchAscii(String tag) {
    if (pos + tag.length > bytes.length) return false;
    for (var i = 0; i < tag.length; i++) {
      if (bytes[pos + i] != tag.codeUnitAt(i)) return false;
    }
    pos += tag.length;
    return true;
  }
}
