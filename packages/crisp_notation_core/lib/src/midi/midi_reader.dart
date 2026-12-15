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
  _Note(this.start, this.end, this.key, this.velocity, this.channel,
      this.program);
}

class _Track {
  final notes = <_Note>[];
  final tempos = <int, Tempo>{};
  String? name;
  TimeSignature? meter;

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
  TimeSignature get meter {
    for (final track in tracks) {
      if (track.meter case final value?) return value;
    }
    return TimeSignature.fourFour;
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

/// One reconstructed event: a chord (or rest) of a whole number of
/// sixteenth-note units.
class _Ev {
  final bool isRest;
  final int units;
  final List<int> keys; // sorted MIDI keys (empty for a rest)
  final int velocity; // note-on velocity for the group (0 for a rest)
  _Ev(this.isRest, this.units, this.keys, [this.velocity = 0]);
}

/// Parses MIDI into a [Score]. The default merges tracks into one staff.
/// Specify a zero-based [trackIndex] to select a musical track, skipping
/// tracks that contain no notes. See [multiPartScoreFromMidi] for an ensemble.
Score scoreFromMidi(Uint8List bytes, {int? trackIndex}) {
  final file = _readMidi(bytes);
  final tracks = file.musicalTracks;
  if (trackIndex == null) {
    final metadata = tracks.length == 1
        ? tracks.single.metadata(0, fallbackName: false)
        : const ScoreMetadata();
    return _buildScore(
        tracks.expand((track) => track.notes), file.ticksPerQuarter, file.meter,
        metadata: metadata, tempos: file.tempos);
  }
  if (trackIndex < 0 || trackIndex >= tracks.length) {
    throw FormatException('no MIDI musical track at index $trackIndex');
  }
  final track = tracks[trackIndex];
  return _buildScore(track.notes, file.ticksPerQuarter,
      file.format == 2 ? track.meter ?? TimeSignature.fourFour : file.meter,
      metadata: track.metadata(trackIndex),
      tempos: file.format == 2 ? track.tempos : file.tempos);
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
/// track. The shared meter and tempo come from the conductor. Initial tempo
/// and changes at measure boundaries are preserved in the score model.
MultiPartScore multiPartScoreFromMidi(Uint8List bytes) {
  final file = _readMidi(bytes)..checkSharedTimeline();
  final tracks = file.musicalTracks;
  final tpq = file.ticksPerQuarter;
  final meter = file.meter;
  final tempos = file.tempos;
  if (tracks.isEmpty) {
    return MultiPartScore([_buildScore(const [], tpq, meter, tempos: tempos)]);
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
  final capacity = _measureUnits(meter);
  final bars = (end + capacity - 1) ~/ capacity;
  // A sparse file may have many short tracks and one very late note. Bound
  // the total number of padded measures before constructing the score.
  if (end > _maxMidiUnits || bars * tracks.length > _maxMidiUnits) {
    throw const FormatException('MIDI parts extend beyond supported range');
  }
  return MultiPartScore([
    for (final (index, track) in tracks.indexed)
      _buildScore(track.notes, tpq, meter,
          metadata: track.metadata(index),
          tempos: tempos,
          totalUnits: bars * capacity,
          idPrefix: 'p${index}e'),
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
  final pending = <int, Queue<({int start, int velocity, int? program})>>{};
  var tick = 0;
  int? status;

  void noteOff(int channel, int key) {
    final queue = pending[channel << 8 | key];
    if (queue == null || queue.isEmpty) return;
    final (:start, :velocity, :program) = queue.removeFirst();
    if (tick > start) {
      track.notes.add(_Note(start, tick, key, velocity, channel, program));
    }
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
        track.meter ??=
            TimeSignature.tryParse(data[0], data[1] < 31 ? 1 << data[1] : 0);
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
          (pending[channel << 8 | key] ??= Queue()).add(
              (start: tick, velocity: velocity, program: programs[channel]));
        }
      case 0xA0:
      case 0xB0:
      case 0xE0:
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
  return track;
}

const _maxMidiUnits = 1 << 20;
int _sixteenthUnits(int ticks, int tpq) => (ticks / (tpq / 4)).round();
int _measureUnits(TimeSignature meter) => meter.beats * 16 ~/ meter.beatUnit;

Score _buildScore(
  Iterable<_Note> notes,
  int tpq,
  TimeSignature ts, {
  ScoreMetadata metadata = const ScoreMetadata(),
  Map<int, Tempo> tempos = const {},
  int? totalUnits,
  String idPrefix = 'e',
}) {
  int toUnits(int ticks) => _sixteenthUnits(ticks, tpq);

  // GUARD:midibomb >>>
  // A note whose grid position or duration is astronomically large — reachable
  // from a *tiny* file via a max-length delta (a 4-byte VLQ is up to
  // 268,435,455 ticks) divided by a small `division` — would make the packing
  // loop below emit one measure per `cap` grid units, allocating and looping
  // over tens of millions of objects (an effectively unbounded hang from a
  // ~40-byte input). Reject such a file instead of building (or hanging on)
  // it. The ceiling is generous: 1<<20 sixteenth-units is ~65k measures of
  // 4/4, far beyond any real score. Bounding `toUnits(note.end)` bounds every
  // onset, every duration, and thus the packing loop's total iterations.
  for (final note in notes) {
    if (toUnits(note.end) > _maxMidiUnits) {
      throw const FormatException('MIDI note extends beyond supported range');
    }
  }
  // GUARD:midibomb <<<

  // Group notes that start on the same grid unit into a chord; the group's
  // duration is its longest member.
  final groupKeys = <int, List<int>>{};
  final groupDur = <int, int>{};
  final groupVel = <int, int>{}; // loudest note-on velocity in the group
  for (final note in notes) {
    final startUnit = toUnits(note.start);
    final dur = toUnits(note.end) - startUnit;
    final d = dur < 1 ? 1 : dur;
    (groupKeys[startUnit] ??= <int>[]).add(note.key);
    final existing = groupDur[startUnit];
    groupDur[startUnit] = existing == null || d > existing ? d : existing;
    final vExisting = groupVel[startUnit];
    groupVel[startUnit] = vExisting == null || note.velocity > vExisting
        ? note.velocity
        : vExisting;
  }

  final onsets = groupKeys.keys.toList()..sort();
  final events = <_Ev>[];
  var cursor = 0;
  for (var i = 0; i < onsets.length; i++) {
    final u = onsets[i];
    if (u > cursor) {
      events.add(_Ev(true, u - cursor, const []));
      cursor = u;
    }
    final next = i + 1 < onsets.length ? onsets[i + 1] : u + groupDur[u]!;
    var dur = groupDur[u]!;
    if (dur > next - u) dur = next - u;
    if (dur < 1) dur = 1;
    events.add(_Ev(false, dur, groupKeys[u]!..sort(), groupVel[u]!));
    cursor = u + dur;
  }

  if (totalUnits != null && cursor < totalUnits) {
    events.add(_Ev(true, totalUnits - cursor, const []));
  }

  final cap = _measureUnits(ts);
  final measures = <Measure>[];
  var current = <MusicElement>[];
  var filled = 0;
  var idCounter = 0;

  for (final ev in events) {
    // Split the event across barlines and into binary note values, so ties
    // can bind the fragments of one sounding note.
    final fragments = <int>[]; // each a power-of-two unit count
    var remaining = ev.units;
    var probe = filled;
    while (remaining > 0) {
      final space = cap - probe;
      final take = remaining < space ? remaining : space;
      fragments.addAll(_decomposeUnits(take));
      remaining -= take;
      probe += take;
      if (probe == cap) probe = 0;
    }

    for (var k = 0; k < fragments.length; k++) {
      final duration = _durationOfUnits(fragments[k]);
      final id = '$idPrefix${idCounter++}';
      if (ev.isRest) {
        current.add(RestElement(duration, id: id));
      } else {
        current.add(NoteElement(
          pitches: [for (final key in ev.keys) _pitchFromMidi(key)],
          duration: duration,
          tieToNext: k != fragments.length - 1,
          velocity: ev.velocity,
          id: id,
        ));
      }
      filled += fragments[k];
      if (filled == cap) {
        measures.add(Measure(current));
        current = <MusicElement>[];
        filled = 0;
      }
    }
  }
  if (current.isNotEmpty) measures.add(Measure(current));
  if (measures.isEmpty) {
    measures
        .add(Measure([RestElement(NoteDuration.whole, id: '${idPrefix}0')]));
  }

  for (final MapEntry(key: ticks, value: tempo) in tempos.entries) {
    // A sixteenth is tpq/4 ticks. Preserve only actual barline changes,
    // instead of rounding a mid-bar tempo to a different musical position.
    final scaled = ticks * 4;
    final bar = tpq * cap;
    final index = scaled ~/ bar;
    if (index > 0 && index < measures.length && scaled % bar == 0) {
      measures[index] = measures[index].copyWith(tempoChange: tempo);
    }
  }
  return Score(
    clef: metadata.isPercussion ? Clef.percussion : Clef.treble,
    timeSignature: ts,
    tempo: tempos[0],
    measures: measures,
    metadata: metadata,
  );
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

/// Spells a MIDI key as a [Pitch] using sharps (the common default).
Pitch _pitchFromMidi(int key) {
  const table = [
    (Step.c, 0), (Step.c, 1), (Step.d, 0), (Step.d, 1), //
    (Step.e, 0), (Step.f, 0), (Step.f, 1), (Step.g, 0),
    (Step.g, 1), (Step.a, 0), (Step.a, 1), (Step.b, 0),
  ];
  final (step, alter) = table[key % 12];
  return Pitch(step, alter: alter, octave: key ~/ 12 - 1);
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
