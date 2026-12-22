/// Standard MIDI File (SMF) export off the playback timeline.
///
/// Emits a format-0 or format-1 `.mid` byte stream with note events, tempo,
/// and time-signature metadata for a synth or DAW. It reuses the score's
/// playback schedule, so
/// repeats, voltas and D.C./D.S./Coda jumps are unfolded into the MIDI just as
/// they are for the on-screen cursor.
library;

import 'dart:convert';
import 'dart:typed_data';

import '../layout/multi_part.dart';
import '../model/element.dart';
import '../model/score.dart';
import '../playback/playback_timeline.dart';
import '../playback/tempo_map.dart';
import '../theory/fraction.dart';
import '../theory/time_signature.dart';

/// Default note-on velocity — used for a note with no dynamic in force. Equal
/// to mezzo-forte, so a score that carries no dynamics exports byte-for-byte as
/// before.
const int _velocity = 80;

/// Note-on velocity per graduated dynamic level. `mf` == [_velocity] so an
/// unmarked score is unchanged. Levels absent here fall back to [_velocity].
const Map<DynamicLevel, int> _dynamicVelocity = {
  DynamicLevel.pppp: 8,
  DynamicLevel.ppp: 20,
  DynamicLevel.pp: 33,
  DynamicLevel.p: 49,
  DynamicLevel.mp: 64,
  DynamicLevel.mf: 80,
  DynamicLevel.f: 96,
  DynamicLevel.ff: 112,
  DynamicLevel.fff: 122,
  DynamicLevel.ffff: 127,
  // Accent-type marks — a strong attack on that one note (see [_momentary]).
  DynamicLevel.sf: 112,
  DynamicLevel.sfz: 118,
  DynamicLevel.sffz: 124,
  DynamicLevel.fz: 112,
  DynamicLevel.rf: 100,
  DynamicLevel.fp: 96, // forte attack; the piano tail isn't modeled
};

/// Dynamics that accent a single note rather than setting a lasting level — so
/// they do NOT carry forward to following notes the way p/f/… do.
const Set<DynamicLevel> _momentary = {
  DynamicLevel.sf,
  DynamicLevel.sfz,
  DynamicLevel.sffz,
  DynamicLevel.fz,
  DynamicLevel.rf,
  DynamicLevel.fp,
};

/// Serializes [score] to Standard MIDI File (format 0) bytes.
///
/// [quarterBpm] sets the initial tempo (quarter-note beats per minute). When
/// omitted it falls back to the score's own [Score.tempo] (normalized to
/// quarter-notes-per-minute), then to 120 — so an exported file plays at the
/// notated tempo instead of a fixed default. [ticksPerQuarter] is the file's
/// timing resolution (480 divides the common tuplets cleanly). Each voice is
/// written on its own channel (voice 1→0 … voice 4→3). Chords emit one note per
/// pitch. The timeline is unfolded ([playbackTimeline]), so a two-bar repeat
/// exports as four bars of notes. Measure meter and tempo changes follow that
/// same timeline. Sustain pedals use controller 64 on their voice's channel.
/// Grace notes carry no time and are omitted.
/// When [Score.metadata] carries a General-MIDI [ScoreMetadata.midiProgram]
/// (e.g. from a MusicXML `<midi-program>` or a tab track's instrument), a
/// program change is emitted on the voice channels at tick 0 so the file plays
/// with that instrument — unless the part is percussion. Deterministic.
Uint8List scoreToMidi(
  Score score, {
  double? quarterBpm,
  int ticksPerQuarter = 480,
}) {
  final meters = _initialMeter(score);
  final schedule = playbackSchedule(score, quarterBpm: quarterBpm,
      onMeasure: (_, onset, meter) {
    if (meter != null) meters[onset] = meter;
  });
  final track = _scoreTrack(
    score,
    schedule.timeline,
    ticksPerQuarter,
    channels: score.metadata.isPercussion
        ? const {0: 9, 1: 9, 2: 9, 3: 9}
        : const {0: 0, 1: 1, 2: 2, 3: 3},
    clock: _clockEvents(meters, schedule.tempoMap, ticksPerQuarter),
  );
  return _midiFile(0, ticksPerQuarter, [track]);
}

/// Writes a format-1 MIDI file with a conductor track and one track per staff.
/// The first staff supplies the conductor's meter, repeat order, bar onsets,
/// and tempo. Staves must have the same written measure count.
/// Independent pitched voices use separate General MIDI channels. Percussion
/// uses channel 10. Throws [FormatException] above the 15 pitched channels
/// available on one MIDI port.
Uint8List multiPartScoreToMidi(
  MultiPartScore document, {
  double? quarterBpm,
  int ticksPerQuarter = 480,
}) {
  final parts = document.atConcertPitch().parts;
  if (ticksPerQuarter < 1 || ticksPerQuarter > 0x7fff) {
    throw ArgumentError.value(ticksPerQuarter, 'ticksPerQuarter');
  }
  final meters = _initialMeter(parts.first);
  final schedule = ensemblePlaybackSchedule(parts, quarterBpm: quarterBpm,
      onMeasure: (_, onset, meter) {
    if (meter != null) meters[onset] = meter;
  });
  final tracks = [
    _encodeTrack(_clockEvents(meters, schedule.tempoMap, ticksPerQuarter)),
  ];
  final pitched = [
    for (var ch = 0; ch < 16; ch++)
      if (ch != 9) ch
  ];
  var nextChannel = 0;
  for (var index = 0; index < parts.length; index++) {
    final part = parts[index];
    final timeline = schedule.tracks[index];
    final voices = {
      for (final event in timeline)
        if (!event.isRest) event.voice
    };
    final channels = <int, int>{};
    for (final voice in voices.toList()..sort()) {
      if (part.metadata.isPercussion) {
        channels[voice] = 9;
      } else {
        if (nextChannel == pitched.length) {
          throw const FormatException(
              'MIDI export supports 15 independent pitched voices per port');
        }
        channels[voice] = pitched[nextChannel++];
      }
    }
    tracks.add(_scoreTrack(part, timeline, ticksPerQuarter,
        channels: channels,
        name: part.metadata.instrument ?? 'Part ${index + 1}'));
  }
  return _midiFile(1, ticksPerQuarter, tracks);
}

// (tick, order, bytes). At equal ticks, meta and program changes are first,
// followed by note-off, pedal release, pedal press, and note-on.
typedef _MidiEvent = (int, int, List<int>);

Map<Fraction, TimeSignature> _initialMeter(Score score) => {
      if (score.timeSignature case final meter?) Fraction.zero: meter,
    };

List<_MidiEvent> _clockEvents(Map<Fraction, TimeSignature> meters,
    TempoMap tempoMap, int ticksPerQuarter) {
  final events = <_MidiEvent>[];
  for (final span in tempoMap.spans) {
    final us = (60000000 / span.quarterBpm).round();
    events.add((
      _ticks(span.at, ticksPerQuarter),
      0,
      [
        0xFF,
        0x51,
        0x03,
        (us >> 16) & 0xFF,
        (us >> 8) & 0xFF,
        us & 0xFF,
      ]
    ));
  }
  TimeSignature? previous;
  for (final MapEntry(key: onset, value: meter) in meters.entries) {
    if (meter == previous) continue;
    events.add((
      _ticks(onset, ticksPerQuarter),
      0,
      [0xFF, 0x58, 0x04, meter.beats, _log2(meter.beatUnit), 24, 8]
    ));
    previous = meter;
  }
  return events;
}

List<int> _scoreTrack(
  Score score,
  List<PlaybackNote> timeline,
  int ticksPerQuarter, {
  required Map<int, int> channels,
  List<_MidiEvent> clock = const [],
  String? name,
}) {
  final byId = <String, NoteElement>{};
  final targets = <String, String>{};
  final previous = List<NoteElement?>.filled(4, null);
  for (final measure in score.measures) {
    final voices = [
      measure.elements,
      measure.voice2,
      measure.voice3,
      measure.voice4,
    ];
    for (final (voice, elements) in voices.indexed) {
      if (elements.isEmpty) previous[voice] = null;
      for (final element in elements) {
        final note = element is NoteElement ? element : null;
        final before = previous[voice];
        if (note?.id case final id?) {
          byId[id] = note!;
          if (before != null && before.hasOutgoingTie && before.id != null) {
            targets[before.id!] = id;
          }
        }
        previous[voice] = note;
      }
    }
  }

  final events = <_MidiEvent>[...clock];
  void add(int tick, int order, List<int> bytes) {
    events.add((tick, order, bytes));
  }

  if (name != null) {
    final label = utf8.encode(name);
    final data = <int>[0xFF, 0x03];
    _writeVarLen(data, label.length);
    add(0, 0, [...data, ...label]);
  }

  // Instrument: a General-MIDI program change on each voice channel at tick 0,
  // so the file plays with the score's instrument instead of the default piano.
  // Skipped for a percussion part (drum kits are channel-routed, not a program).
  final program = score.metadata.midiProgram;
  if (program != null && !score.metadata.isPercussion) {
    final p = program.clamp(0, 127);
    for (final ch in channels.values.toSet()) {
      add(0, 0, [0xC0 | ch, p]);
    }
  }

  // A graduated dynamic sets the level of its voice. An accent can override
  // that level for one attack, including when marked on the preceding rest.
  final dynAt = <String, List<DynamicLevel>>{};
  for (final mark in score.dynamics) {
    (dynAt[mark.elementId] ??= []).add(mark.level);
  }
  final hairpinPoints = _hairpinPoints(score);
  final ramps =
      <int, ({String id, String endId, int from, int to, double progress})>{};
  final levels = List<int>.filled(4, _velocity);
  final accents = List<int?>.filled(4, null);

  // Defer note-off while a written tie might continue this pitch. Match the
  // next written element and exact onset so a jump cannot extend a tie to a
  // different occurrence just because it has the same pitch.
  final releases = <(int, int), ({String target, Fraction onset, int tick})>{};
  // The pitch bend in force on each channel, in cents.
  final bends = <int, int>{};
  for (final note in timeline) {
    final voice = note.voice;
    var hasLevel = false;
    for (final mark in dynAt[note.elementId] ?? const <DynamicLevel>[]) {
      final velocity = _dynamicVelocity[mark] ?? _velocity;
      if (_momentary.contains(mark)) {
        accents[voice] = velocity;
      } else {
        levels[voice] = velocity;
        hasLevel = true;
      }
    }
    if (note.isRest) continue;
    final element = byId[note.elementId];
    if (element == null) continue;

    final point = hairpinPoints[note.elementId];
    var baseVelocity = levels[voice];
    if (point == null) {
      ramps.remove(voice);
    } else if (point.startId == note.elementId) {
      if (!hasLevel && ramps[voice]?.endId == note.elementId) {
        baseVelocity = ramps[voice]!.to;
      }
      final endLevel = dynAt[point.endId]
          ?.where((mark) => !_momentary.contains(mark))
          .lastOrNull;
      final target = endLevel == null
          ? (baseVelocity + point.delta).clamp(1, 127)
          : _dynamicVelocity[endLevel] ?? _velocity;
      ramps[voice] = (
        id: point.startId,
        endId: point.endId,
        from: baseVelocity,
        to: target,
        progress: 0,
      );
    } else if (ramps[voice] case final ramp?
        when ramp.id == point.startId && ramp.progress < point.progress) {
      if (!hasLevel) {
        baseVelocity =
            (ramp.from + (ramp.to - ramp.from) * point.progress).round();
      }
      ramps[voice] = (
        id: ramp.id,
        endId: ramp.endId,
        from: ramp.from,
        to: ramp.to,
        progress: point.progress,
      );
    } else {
      ramps.remove(voice);
    }
    baseVelocity = accents[voice] ?? baseVelocity;
    accents[voice] = null;
    if (element.articulations.contains(Articulation.marcato)) {
      baseVelocity += 20;
    } else if (element.articulations.contains(Articulation.accent)) {
      baseVelocity += 15;
    }
    // An explicit performed velocity (e.g. from a MIDI import) wins over the
    // notation-derived one, so a MIDI's per-note dynamics round-trip.
    final velocity = (element.velocity ?? baseVelocity).clamp(1, 127);

    // Each voice on its own channel (voice 1→ch0, 2→ch1, 3→ch2, 4→ch3), so all
    // four voices sound and stay separable. PlaybackNote.voice is 0-based.
    final channel = channels[voice]!;
    final onTick = _ticks(note.start, ticksPerQuarter);
    var durTicks = _ticks(note.duration, ticksPerQuarter);
    // Staccato: detach the note by cutting its sounding length ~in half.
    if (element.articulations.contains(Articulation.staccato)) {
      durTicks = (durTicks * 0.5).round();
    }
    final offTick = onTick + (durTicks < 1 ? 1 : durTicks);
    // A microtonal note bends its channel (a chord takes its first pitch's
    // offset: a channel has one bend).
    final bend =
        element.pitches.isEmpty ? 0 : element.pitches.first.centsOffset;
    if ((bends[channel] ?? 0) != bend) {
      add(onTick, 3, _pitchBend(channel, bend));
      bends[channel] = bend;
    }
    for (final pitch in element.pitches) {
      final key = pitch.midiNumber.clamp(0, 127);
      final identity = (voice, key);
      final pending = releases.remove(identity);
      final continues = pending != null &&
          pending.target == note.elementId &&
          pending.onset == note.start;
      if (!continues) {
        if (pending != null) add(pending.tick, 1, [0x80 | channel, key, 0x40]);
        add(onTick, 4, [0x90 | channel, key, velocity]);
      }
      if (targets[note.elementId] case final next?
          when element.tiesPitchToNext(pitch)) {
        releases[identity] = (target: next, onset: note.end, tick: offTick);
      } else {
        add(offTick, 1, [0x80 | channel, key, 0x40]);
      }
    }
  }

  for (final MapEntry(key: (voice, pitch), value: release)
      in releases.entries) {
    add(release.tick, 1, [0x80 | channels[voice]!, pitch, 0x40]);
  }
  if (!score.metadata.isPercussion && score.pedals.isNotEmpty) {
    events.addAll(_pedalEvents(score, timeline, channels, ticksPerQuarter));
  }
  return _encodeTrack(events);
}

typedef _HairpinPoint = ({
  String startId,
  String endId,
  double progress,
  int delta,
});

/// Finds the affected notes in written score order, so each repeat uses
/// the same relative positions and a jump into the middle cannot start a ramp.
Map<String, _HairpinPoint> _hairpinPoints(Score score) {
  if (score.hairpins.isEmpty) return const {};
  final voices = List.generate(4, (_) => <PlaybackNote>[]);
  final positions = <String, (int, int)>{};
  for (final event in playbackTimeline(score, expandRepeats: false)) {
    final voice = voices[event.voice];
    positions[event.elementId] = (event.voice, voice.length);
    voice.add(event);
  }
  final points = <String, _HairpinPoint>{};
  for (final hairpin in score.hairpins) {
    final start = positions[hairpin.startId];
    final end = positions[hairpin.endId];
    if (start == null || end == null || start.$1 != end.$1) continue;
    final voice = voices[start.$1];
    var first = start.$2;
    var last = end.$2;
    while (first <= last && voice[first].isRest) {
      first++;
    }
    while (first <= last && voice[last].isRest) {
      last--;
    }
    if (first >= last) continue;
    final opening = voice[first];
    final closing = voice[last];
    final length = (closing.start - opening.start).toDouble();
    if (length <= 0) continue;
    final delta = hairpin.type == HairpinType.crescendo ? 16 : -16;
    for (var index = first; index <= last; index++) {
      final event = voice[index];
      if (event.isRest) continue;
      final previous = points[event.elementId];
      if (previous?.startId == event.elementId && index != first) continue;
      points[event.elementId] = (
        startId: opening.elementId,
        endId: closing.elementId,
        progress: (event.start - opening.start).toDouble() / length,
        delta: delta,
      );
    }
  }
  return points;
}

List<_MidiEvent> _pedalEvents(Score score, List<PlaybackNote> timeline,
    Map<int, int> channels, int ticksPerQuarter) {
  final written = <String, (int, int)>{};
  for (final measure in score.measures) {
    for (var voice = 0; voice < 4; voice++) {
      for (final note in measure.voiceAt(voice).whereType<NoteElement>()) {
        if (note.id case final id?) written[id] = (voice, written.length);
      }
    }
  }
  final endsByStart = <String, Set<int>>{};
  for (final pedal in score.pedals) {
    final start = written[pedal.startId];
    final end = written[pedal.endId];
    if (start != null &&
        end != null &&
        start.$1 == end.$1 &&
        start.$2 <= end.$2) {
      (endsByStart[pedal.startId] ??= {}).add(end.$2);
    }
  }
  if (endsByStart.isEmpty) return const [];

  final notesByVoice = <int, List<PlaybackNote>>{};
  for (final note in timeline) {
    if (!note.isRest) (notesByVoice[note.voice] ??= []).add(note);
  }
  final events = <_MidiEvent>[];
  for (final entry in notesByVoice.entries) {
    final notes = entry.value;
    final controller = 0xB0 | channels[entry.key]!;
    final spans = <(int, int)>[];
    for (final (index, note) in notes.indexed) {
      final ends = endsByStart[note.elementId];
      if (ends == null) continue;
      final on = _ticks(note.start, ticksPerQuarter);
      for (final end in ends) {
        var cursor = index;
        var writtenIndex = written[note.elementId]!.$2;
        // Stop at the span's end, or at the last played note before a jump
        // leaves it. A repeated start gets its own span on the next pass.
        while (writtenIndex < end && cursor + 1 < notes.length) {
          final next = written[notes[cursor + 1].elementId]!.$2;
          if (next <= writtenIndex || next > end) break;
          cursor++;
          writtenIndex = next;
        }
        final last = notes[cursor];
        final retake = cursor > index &&
            writtenIndex == end &&
            endsByStart.containsKey(last.elementId);
        final off = _ticks(retake ? last.start : last.end, ticksPerQuarter);
        spans.add((on, off > on ? off : on + 1));
      }
    }
    spans.sort((a, b) => a.$1.compareTo(b.$1));
    var off = -1;
    for (final (start, end) in spans) {
      // Overlaps share a held pedal. A touching endpoint remains a retake.
      if (start >= off) {
        if (off >= 0) events.add((off, 2, [controller, 64, 0]));
        events.add((start, 3, [controller, 64, 127]));
      }
      if (end > off) off = end;
    }
    if (off >= 0) events.add((off, 2, [controller, 64, 0]));
  }
  return events;
}

List<int> _encodeTrack(List<_MidiEvent> events) {
  final ordered = events.indexed.toList()
    ..sort((a, b) {
      final byTick = a.$2.$1.compareTo(b.$2.$1);
      if (byTick != 0) return byTick;
      final byType = a.$2.$2.compareTo(b.$2.$2);
      return byType != 0 ? byType : a.$1.compareTo(b.$1);
    });
  final track = <int>[];
  var previous = 0;
  for (final (_, (tick, _, bytes)) in ordered) {
    _writeVarLen(track, tick - previous);
    track.addAll(bytes);
    previous = tick;
  }
  track.addAll(const [0, 0xFF, 0x2F, 0x00]);
  return track;
}

Uint8List _midiFile(int format, int ticksPerQuarter, List<List<int>> tracks) {
  final out = <int>[];
  out.addAll('MThd'.codeUnits);
  _writeUint32(out, 6);
  _writeUint16(out, format);
  _writeUint16(out, tracks.length);
  _writeUint16(out, ticksPerQuarter);
  for (final track in tracks) {
    out.addAll('MTrk'.codeUnits);
    _writeUint32(out, track.length);
    out.addAll(track);
  }
  return Uint8List.fromList(out);
}

/// Rounds a whole-note [time] to an integer tick count (a whole note is
/// 4 × [ticksPerQuarter]). Exact rational rounding, no floating point.
/// A pitch-bend message on [channel] moving the pitch by [cents], for the
/// General MIDI default bend range of ±2 semitones.
List<int> _pitchBend(int channel, int cents) {
  final value = (8192 + cents * 8192 / 200).round().clamp(0, 16383);
  return [0xE0 | channel, value & 0x7F, value >> 7];
}

int _ticks(Fraction time, int ticksPerQuarter) {
  final num = time.numerator * 4 * ticksPerQuarter;
  final den = time.denominator;
  return (num + den ~/ 2) ~/ den;
}

int _log2(int value) {
  var v = value;
  var result = 0;
  while (v > 1) {
    v >>= 1;
    result++;
  }
  return result;
}

void _writeVarLen(List<int> out, int value) {
  var v = value < 0 ? 0 : value;
  final buffer = <int>[v & 0x7F];
  v >>= 7;
  while (v > 0) {
    buffer.add((v & 0x7F) | 0x80);
    v >>= 7;
  }
  out.addAll(buffer.reversed);
}

void _writeUint32(List<int> out, int value) {
  out.add((value >> 24) & 0xFF);
  out.add((value >> 16) & 0xFF);
  out.add((value >> 8) & 0xFF);
  out.add(value & 0xFF);
}

void _writeUint16(List<int> out, int value) {
  out.add((value >> 8) & 0xFF);
  out.add(value & 0xFF);
}
