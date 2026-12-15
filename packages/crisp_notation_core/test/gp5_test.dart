import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crisp_notation_core/crisp_notation_core.dart';
import 'package:test/test.dart';

void main() {
  test('rejects a file that is not .gp5', () {
    final bytes =
        Uint8List.fromList([5, ...'hello'.codeUnits, ...List.filled(25, 0)]);
    expect(() => gp5ToScore(bytes), throwsFormatException);
  });

  test('reads the opening tempo even when there are no tracks', () {
    final bytes = _gp5Header(minor: 0, bars: 0, tracks: 0).takeBytes();
    final score = gp5ToScore(bytes);
    expect(score.tempo, const Tempo(132));
    expect(score.measures.single.elements.single, isA<RestElement>());
  });

  for (final minor in [0, 10]) {
    test('GP5.$minor shares tempo changes using each voice’s beat positions',
        () {
      final bytes = _gp5WithTempoChanges(minor);
      final scores = gpToMultiPart(bytes).parts;
      expect(scores, hasLength(2));
      for (final score in scores) {
        expect(score.tempo, Tempo(132, printed: minor == 0));
        expect(score.measures.first.tupletsForVoice(0),
            [const TupletSpan(0, 2, actual: 3, normal: 2)]);
        expect(score.measures.first.inlineTempos, [
          InlineTempoChange(Fraction(1, 6), Tempo(86, printed: minor == 0)),
        ]);
        expect(
            score.measures.last.tempoChange, Tempo(108, printed: minor == 0));
        expect(playbackSchedule(score).tempoMap.spans.map((span) => span.at), [
          Fraction.zero,
          Fraction(1, 6),
          Fraction(1, 1),
        ]);
      }
      expect(gp5ToScore(bytes, trackIndex: 1).measures.first.inlineTempos,
          scores.first.measures.first.inlineTempos);
    });
  }

  test('GP5 keeps second-voice notes and techniques in their own lane', () {
    final score = gp5ToScore(_gp5WithTempoChanges(10), trackIndex: 1);
    final first = score.measures.first;
    final second = score.measures.last;
    final voice = first.voice2.whereType<NoteElement>().toList();
    expect(
        voice.map((note) => note.pitches.single.midiNumber), [69, 71, 72, 72]);
    expect(first.tupletsForVoice(1),
        [const TupletSpan(0, 2, actual: 3, normal: 2, voice: 1)]);

    final start = voice.last.id!;
    final end = second.voice2.single.id!;
    expect(score.slurs.single, Slur(start, end));
    expect(score.glissandos.single, Glissando(start, end));
    expect(score.palmMutes.single, PalmMute(start, end));
    expect(second.elements.single.id, isNot(end));
    expect(score.tabVoicings.where((voicing) => voicing.noteId == end), [
      TabVoicing(end, const [0])
    ]);

    for (final converted in [
      scoreFromGpif(scoreToGpif(score)),
      scoreFromMusicXml(scoreToMusicXml(score)),
    ]) {
      expect(
          converted.measures.first.voice2.whereType<NoteElement>().length, 4);
      expect(converted.measures.last.voice2.single, isA<NoteElement>());
    }

    final metadata = SmuflMetadata.fromJson(jsonDecode(
        File('../crisp_notation/assets/smufl/bravura_metadata.json')
            .readAsStringSync()) as Map<String, Object?>);
    final tab = const TabLayoutEngine().layout(
      score,
      Tuning.standardGuitar,
      LayoutSettings(metadata: metadata),
    );
    expect(tab.regions.map((region) => region.elementId),
        containsAll([for (final note in voice) note.id, end]));
    final svg = scoreToSvg(tab);
    expect(svg, contains('>2</text>')); // first voice
    expect(svg, contains('>10</text>')); // second voice, same string and onset

    final playback = playbackTimeline(score);
    final secondary = playback.where((event) => event.elementId == voice[1].id);
    expect(secondary.single.voice, 1);
    expect(secondary.single.start, Fraction(1, 6));
    expect(secondary.single.duration, Fraction(1, 6));
    final midi = scoreFromMidi(scoreToMidi(score));
    final pitches = [
      for (final measure in midi.measures)
        for (final lane in measure.voices)
          for (final note in lane.whereType<NoteElement>())
            ...note.pitches.map((pitch) => pitch.midiNumber),
    ];
    expect(pitches, containsAll([66, 69, 71, 72, 74]));
  });
}

BytesBuilder _gp5Header({
  required int minor,
  required int bars,
  required int tracks,
}) {
  final b = BytesBuilder();
  final version = 'FICHIER GUITAR PRO v5.${minor.toString().padLeft(2, '0')}';
  b.addByte(version.length);
  b.add(version.codeUnits);
  b.add(List.filled(30 - version.length, 0));
  for (var i = 0; i < 9; i++) {
    _emptyString(b); // score information
  }
  b.add(_le32(0)); // notice count
  b.add(_le32(0)); // lyric track
  for (var i = 0; i < 5; i++) {
    b.add(_le32(0)); // lyric measure
    b.add(_le32(0)); // lyric byte length
  }
  if (minor == 10) b.add(List.filled(19, 0)); // RSE master effect
  b.add(List.filled(24, 0)); // page setup
  b.add(_le32(0)); // page proportion
  b.add([0, 0]); // header/footer flags
  for (var i = 0; i < 11; i++) {
    _emptyString(b); // page strings and tempo name
  }
  b.add(_le32(132));
  if (minor == 10) b.addByte(1); // hide opening tempo
  b.addByte(0); // key
  b.add(_le32(0)); // octave
  b.add(List.filled(64 * 12, 0)); // MIDI channels
  b.add(List.filled(19 * 2, 0)); // directions
  b.add(_le32(0)); // master reverb
  b.add(_le32(bars));
  b.add(_le32(tracks));
  return b;
}

Uint8List _gp5WithTempoChanges(int minor) {
  final b = _gp5Header(minor: minor, bars: 2, tracks: 2);
  b.add([3, 4, 4, 0, 0, 0, 0, 0, 0]); // 4/4 master bar
  b.add([0, 0, 0, 0]); // separator, then unchanged master bar
  for (var track = 0; track < 2; track++) {
    if (track == 0 || minor == 0) b.addByte(0);
    b.addByte(0); // track flags
    b.add(List.filled(41, 0)); // track name and padding
    b.add(_le32(6)); // string count
    for (final pitch in [64, 59, 55, 50, 45, 40, 0]) {
      b.add(_le32(pitch));
    }
    b.add(List.filled(24, 0)); // MIDI routing, fret count, capo, colour
    b.add(List.filled(minor == 10 ? 49 : 44, 0)); // track properties
    if (minor == 10) {
      _emptyString(b);
      _emptyString(b);
    }
  }
  b.add(List.filled(minor == 10 ? 1 : 2, 0)); // track list padding

  void beat({
    required int code,
    int? status,
    bool triplet = false,
    int? bpm,
    int? fret,
    bool hammerAndSlide = false,
    bool palmMute = false,
  }) {
    b.addByte((status == null ? 0 : 0x40) |
        (triplet ? 0x20 : 0) |
        (bpm == null ? 0 : 0x10));
    if (status != null) b.addByte(status);
    b.addByte(code & 0xFF);
    if (triplet) b.add(_le32(3));
    if (bpm != null) {
      b.addByte(0xFF); // unchanged instrument
      b.add(List.filled(16, 0)); // RSE bank
      b.add(List.filled(6, 0xFF)); // unchanged mix controls
      _emptyString(b); // tempo name
      b.add(_le32(bpm));
      b.addByte(0); // immediate transition
      if (minor == 10) b.addByte(1); // hide this tempo
      b.add([0, 0xFF]); // track flags and wah
      if (minor == 10) {
        _emptyString(b);
        _emptyString(b);
      }
    }
    if (fret == null) {
      b.addByte(0); // no strings played
    } else {
      final effects = hammerAndSlide || palmMute;
      b.addByte(0x40); // first string
      b.add([0x20 | (effects ? 0x08 : 0), 1, fret, 0]);
      if (effects) {
        b.add([
          hammerAndSlide ? 0x02 : 0,
          (palmMute ? 0x02 : 0) | (hammerAndSlide ? 0x08 : 0),
          if (hammerAndSlide) 1, // shift slide
        ]);
      }
    }
    b.add([0, 0]); // beat display flags
  }

  for (var bar = 0; bar < 2; bar++) {
    for (var track = 0; track < 2; track++) {
      if (bar == 0) {
        b.add(_le32(4)); // three quarter-note triplets and a half rest
        for (var index = 0; index < 3; index++) {
          beat(code: 0, status: 2, triplet: true);
        }
        beat(code: -1, status: 2);
      } else {
        b.add(_le32(1));
        if (track == 1) {
          beat(code: -2, fret: 2, bpm: 108);
        } else {
          beat(code: -2, status: 2);
        }
      }

      if (bar == 0 && track == 1) {
        b.add(_le32(5)); // second voice, on the other track
        beat(code: -2, status: 0); // empty beat must not advance the clock
        beat(code: 0, fret: 5, triplet: true);
        beat(code: 0, fret: 7, triplet: true, bpm: 86);
        beat(code: 0, fret: 8, triplet: true);
        beat(code: -1, fret: 8, hammerAndSlide: true, palmMute: true);
      } else if (bar == 1 && track == 1) {
        b.add(_le32(1));
        beat(code: -2, fret: 10, palmMute: true);
      } else {
        b.add(_le32(0)); // empty second voice
      }
      b.addByte(0); // separator between tracks and measures
    }
  }
  return b.takeBytes();
}

void _emptyString(BytesBuilder b) => b.add([1, 0, 0, 0, 0]);

List<int> _le32(int v) =>
    [v & 0xFF, (v >> 8) & 0xFF, (v >> 16) & 0xFF, (v >> 24) & 0xFF];
