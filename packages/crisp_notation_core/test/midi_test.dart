import 'dart:typed_data';

import 'package:crisp_notation_core/crisp_notation_core.dart';
import 'package:test/test.dart';

/// Whether [haystack] contains [needle] as a contiguous subsequence.
bool _contains(List<int> haystack, List<int> needle) {
  for (var i = 0; i + needle.length <= haystack.length; i++) {
    var match = true;
    for (var j = 0; j < needle.length; j++) {
      if (haystack[i + j] != needle[j]) {
        match = false;
        break;
      }
    }
    if (match) return true;
  }
  return false;
}

int _u16(Uint8List b, int at) => (b[at] << 8) | b[at + 1];

void main() {
  test('MIDI writes pedal retakes and final releases on each repeat pass', () {
    final score = Score.simple(notes: '!repeat c4:q d4:q !endrepeat').copyWith(
      pedals: const [Pedal('e0', 'e1'), Pedal('e1', 'e1')],
    );
    final midi = scoreToMidi(score, ticksPerQuarter: 4);
    const press = [0, 0xB0, 64, 127];
    const release = [0, 0xB0, 64, 0];
    const pass = [
      ...press,
      0,
      0x90,
      60,
      80,
      4,
      0x80,
      60,
      64,
      ...release,
      ...press,
      0,
      0x90,
      62,
      80,
      4,
      0x80,
      62,
      64,
      ...release,
    ];
    expect(_contains(midi, [...pass, ...pass, 0, 0xFF, 0x2F, 0]), isTrue);
  });

  test('MIDI releases a pedal when a repeat skips its written endpoint', () {
    final score = Score.simple(
      notes: '!repeat c4:q | !volta=1 d4:q !endrepeat | !volta=2 e4:q',
    ).copyWith(pedals: const [Pedal('e0', 'e1')]);
    final midi = scoreToMidi(score, ticksPerQuarter: 4);
    // On the second visit to C, D is skipped. Release before E sounds.
    expect(
        _contains(midi, [
          0xB0,
          64,
          127,
          0,
          0x90,
          60,
          80,
          4,
          0x80,
          60,
          64,
          0,
          0xB0,
          64,
          0,
          0,
          0x90,
          64,
          80,
        ]),
        isTrue);
  });

  test('multipart MIDI sends pedal events to the assigned channel', () {
    final lead = Score.simple(notes: 'c5:w');
    final bass = Score.simple(notes: 'c3:w').copyWith(
      pedals: const [Pedal('e0', 'e0')],
    );
    final midi = multiPartScoreToMidi(MultiPartScore([lead, bass]));
    expect(_contains(midi, [0xB1, 64, 127]), isTrue);
    expect(_contains(midi, [0xB1, 64, 0]), isTrue);
    expect(_contains(midi, [0xB0, 64, 127]), isFalse);
  });

  test('MIDI import preserves a one-note pedal retake', () {
    final score = Score.simple(notes: 'c4:q d4:q e4:q').copyWith(
      pedals: const [Pedal('e0', 'e1'), Pedal('e1', 'e1')],
    );
    final imported = scoreFromMidi(scoreToMidi(score));
    final notes = imported.measures.single.elements.whereType<NoteElement>();
    expect(imported.pedals, [
      Pedal(notes.first.id!, notes.elementAt(1).id!),
      Pedal(notes.elementAt(1).id!, notes.elementAt(1).id!),
    ]);
    expect(
        notes.map((note) => note.duration), everyElement(NoteDuration.quarter));
    expect(scoreToBraille(imported), contains('⠡⠣⠉⠱⠡⠉'));
    expect(
        scoreFromMusicXml(scoreToMusicXml(imported)).pedals, imported.pedals);
  });

  test('multipart MIDI import keeps the pedal on its musical track', () {
    final lead = Score.simple(notes: 'c5:w');
    final bass = Score.simple(notes: 'c3:h d3:h').copyWith(
      pedals: const [Pedal('e0', 'e1')],
    );
    final midi = multiPartScoreToMidi(MultiPartScore([lead, bass]));
    final [upper, lower] = multiPartScoreFromMidi(midi).parts;
    expect(upper.pedals, isEmpty);
    final notes = lower.measures.single.elements.whereType<NoteElement>();
    expect(lower.pedals, [Pedal(notes.first.id!, notes.last.id!)]);
    expect(scoreFromMidi(midi, trackIndex: 1).pedals, hasLength(1));
  });

  test('multipart MIDI uses one conductor and independent instrument channels',
      () {
    final lead = Score.simple(notes: 'c4:w ; e4:w', tempo: const Tempo(60))
        .copyWith(metadata: const ScoreMetadata(midiProgram: 71));
    final bass = Score.simple(notes: 'c3:w', tempo: const Tempo(180))
        .copyWith(metadata: const ScoreMetadata(midiProgram: 32));
    final drum = Score.simple(notes: 'c2:w')
        .copyWith(metadata: const ScoreMetadata(isPercussion: true));
    final midi = multiPartScoreToMidi(MultiPartScore([lead, bass, drum]));
    expect(_u16(midi, 8), 1);
    expect(_u16(midi, 10), 4);
    final bytes = ByteData.sublistView(midi);
    final tracks = <List<int>>[];
    var offset = 14;
    while (offset < midi.length) {
      expect(String.fromCharCodes(midi.sublist(offset, offset + 4)), 'MTrk');
      final end = offset + 8 + bytes.getUint32(offset + 4);
      tracks.add(midi.sublist(offset + 8, end));
      offset = end;
    }
    expect(
        _contains(tracks.first, [0xFF, 0x51, 0x03, 0x0F, 0x42, 0x40]), isTrue);
    for (final track in tracks.skip(1)) {
      expect(_contains(track, [0xFF, 0x51, 0x03]), isFalse);
    }
    expect(_contains(tracks[1], [0xC0, 71]), isTrue);
    expect(_contains(tracks[1], [0xC1, 71]), isTrue);
    expect(_contains(tracks[1], [0x91, 64, 80]), isTrue);
    expect(_contains(tracks[2], [0xC2, 32]), isTrue);
    expect(_contains(tracks[2], [0x92, 48, 80]), isTrue);
    expect(_contains(tracks[3], [0x99, 36, 80]), isTrue);
  });

  test('multipart MIDI import rebuilds named staves on the conductor grid', () {
    final lead = Score.simple(
        notes: 'c5:w | d5:w | e5:w',
        timeSignature: TimeSignature.fourFour,
        tempo: const Tempo(120));
    final flute = lead.copyWith(
      metadata: const ScoreMetadata(instrument: 'Flute', midiProgram: 73),
      measures: [
        lead.measures[0],
        lead.measures[1].copyWith(tempoChange: const Tempo(60)),
        lead.measures[2],
      ],
    );
    final bass = Score.simple(
            notes: 'r:w | c3:h r:h | r:w',
            timeSignature: TimeSignature.fourFour)
        .copyWith(
            metadata: const ScoreMetadata(instrument: 'Bass', midiProgram: 32));
    final drums = Score.simple(
            notes: 'c2:q r:q r:h | r:w | r:w',
            timeSignature: TimeSignature.fourFour)
        .copyWith(
            metadata:
                const ScoreMetadata(instrument: 'Drums', isPercussion: true));
    final midi = multiPartScoreToMidi(MultiPartScore([flute, bass, drums]));
    final doc = multiPartScoreFromMidi(midi);
    expect(midiTrackNames(midi), ['Flute', 'Bass', 'Drums']);
    expect(doc.parts.map((part) => part.metadata.instrument),
        midiTrackNames(midi));
    expect(doc.parts.map((part) => part.measures.length), [3, 3, 3]);
    expect(doc.parts.map((part) => part.metadata.midiProgram), [73, 32, null]);
    expect(doc.parts.last.metadata.isPercussion, isTrue);
    expect(doc.parts.last.clef, Clef.percussion);
    final schedule = ensemblePlaybackSchedule(doc.parts);
    final bassNote = schedule.tracks[1].singleWhere((note) => !note.isRest);
    expect(schedule.tempoMap.secondsAt(bassNote.start), 2);
    expect(schedule.tempoMap.secondsAt(bassNote.end), 4);
    expect(
        schedule.tracks[0]
            .where((note) => !note.isRest)
            .map((note) => schedule.tempoMap.secondsAt(note.start)),
        [0, 2, 6]);
    final ids = [
      for (final part in doc.parts)
        for (final bar in part.measures)
          for (final element in bar.elements) element.id!
    ];
    expect(ids.toSet(), hasLength(ids.length));
    final selected = scoreFromMidi(midi, trackIndex: 1);
    expect(selected.metadata.instrument, 'Bass');
    expect(selected.measures.first.elements.single, isA<RestElement>());
    expect(() => scoreFromMidi(midi, trackIndex: 3), throwsFormatException);
    expect(
        () => multiPartScoreFromMidi(
            Uint8List.sublistView(midi, 0, midi.length - 1)),
        throwsFormatException);
  });

  test('single-staff percussion MIDI stays on the drum channel', () {
    final score = Score.simple(notes: 'c2:q').copyWith(
      metadata: const ScoreMetadata(isPercussion: true),
    );
    final midi = scoreToMidi(score);
    expect(_contains(midi, [0x99, 36, 80]), isTrue);
    expect(scoreFromMidi(midi).metadata.isPercussion, isTrue);
  });

  test('multipart MIDI repeats the accompaniment with the conductor', () {
    final lead = Score.simple(
        notes: '!repeat c4:w | d4:w !endrepeat',
        timeSignature: TimeSignature.fourFour,
        tempo: const Tempo(120));
    final bass = Score.simple(
        notes: 'c3:w | d3:w', timeSignature: TimeSignature.fourFour);
    final schedule = ensemblePlaybackSchedule([lead, bass]);
    expect(schedule.tracks[0].map((note) => note.measureIndex), [0, 1, 0, 1]);
    expect(schedule.tracks[1].map((note) => note.measureIndex), [0, 1, 0, 1]);
    expect(schedule.tracks[1].map((note) => note.start),
        schedule.tracks[0].map((note) => note.start));
    final midi = multiPartScoreToMidi(MultiPartScore([lead, bass]));
    final back = scoreFromMidi(midi);
    expect(back.measures, hasLength(4));
    for (final bar in back.measures) {
      expect(bar.elements.single, isA<NoteElement>());
      expect((bar.elements.single as NoteElement).pitches, hasLength(2));
    }
  });

  test('multipart MIDI rejects channel exhaustion without merging voices', () {
    final score = Score.simple(notes: 'c4:q');
    final document = MultiPartScore(List.filled(16, score));
    expect(() => multiPartScoreToMidi(document), throwsFormatException);
  });

  group('MIDI export', () {
    test('emits a well-formed format-0 header', () {
      final midi = scoreToMidi(
        Score.simple(timeSignature: TimeSignature.fourFour, notes: 'c4:q'),
        ticksPerQuarter: 480,
      );
      // "MThd" + length 6.
      expect(midi.sublist(0, 4), [0x4D, 0x54, 0x68, 0x64]);
      expect(midi.sublist(4, 8), [0, 0, 0, 6]);
      expect(_u16(midi, 8), 0); // format 0
      expect(_u16(midi, 10), 1); // one track
      expect(_u16(midi, 12), 480); // division
      // A track chunk follows the 14-byte header.
      expect(midi.sublist(14, 18), [0x4D, 0x54, 0x72, 0x6B]);
    });

    test('writes a note on/off pair for each pitch', () {
      final midi = scoreToMidi(Score.simple(notes: 'c4:q')); // C4 = 60
      expect(_contains(midi, [0x90, 60, 80]), isTrue); // note on
      expect(_contains(midi, [0x80, 60, 0x40]), isTrue); // note off
    });

    test('a chord emits one note-on per pitch', () {
      final midi = scoreToMidi(Score.simple(notes: 'c4+e4+g4:q'));
      for (final key in [60, 64, 67]) {
        expect(_contains(midi, [0x90, key, 80]), isTrue);
      }
    });

    test('all four voices sound, each on its own channel', () {
      // Four simultaneous voices: C4(v1) E4(v2) G4(v3) B4(v4).
      final midi =
          scoreToMidi(Score.simple(notes: 'c4:q ; e4:q ; g4:q ; b4:q'));
      expect(_contains(midi, [0x90, 60, 80]), isTrue, reason: 'voice 1 → ch0');
      expect(_contains(midi, [0x91, 64, 80]), isTrue, reason: 'voice 2 → ch1');
      expect(_contains(midi, [0x92, 67, 80]), isTrue, reason: 'voice 3 → ch2');
      expect(_contains(midi, [0x93, 71, 80]), isTrue, reason: 'voice 4 → ch3');
    });

    test('tempo meta encodes microseconds per quarter', () {
      // 120 bpm → 500000 µs = 0x07A120.
      final midi = scoreToMidi(Score.simple(notes: 'c4:q'), quarterBpm: 120);
      expect(_contains(midi, [0xFF, 0x51, 0x03, 0x07, 0xA1, 0x20]), isTrue);
      // 60 bpm → 1000000 µs = 0x0F4240.
      final slow = scoreToMidi(Score.simple(notes: 'c4:q'), quarterBpm: 60);
      expect(_contains(slow, [0xFF, 0x51, 0x03, 0x0F, 0x42, 0x40]), isTrue);
    });

    test('falls back to the score tempo when no quarterBpm is given', () {
      // ♩ = 60 → 1_000_000 µs = 0x0F4240, without the caller passing a bpm.
      final midi = scoreToMidi(
        Score.simple(notes: 'c4:q', tempo: const Tempo(60)),
      );
      expect(_contains(midi, [0xFF, 0x51, 0x03, 0x0F, 0x42, 0x40]), isTrue);
    });

    test('an explicit quarterBpm overrides the score tempo', () {
      // Score says ♩ = 60 but the caller asks for 120 → 500_000 µs = 0x07A120.
      final midi = scoreToMidi(
        Score.simple(notes: 'c4:q', tempo: const Tempo(60)),
        quarterBpm: 120,
      );
      expect(_contains(midi, [0xFF, 0x51, 0x03, 0x07, 0xA1, 0x20]), isTrue);
    });

    test('a non-quarter beat unit is normalized to quarter-BPM', () {
      // A half note at 60 == ♩ = 120 → 500_000 µs = 0x07A120.
      final midi = scoreToMidi(
        Score.simple(
          notes: 'c4:q',
          tempo: const Tempo(60, beatUnit: DurationBase.half),
        ),
      );
      expect(_contains(midi, [0xFF, 0x51, 0x03, 0x07, 0xA1, 0x20]), isTrue);
    });

    test('no tempo and no quarterBpm defaults to 120', () {
      // 120 bpm → 500_000 µs = 0x07A120 (unchanged default).
      final midi = scoreToMidi(Score.simple(notes: 'c4:q'));
      expect(_contains(midi, [0xFF, 0x51, 0x03, 0x07, 0xA1, 0x20]), isTrue);
    });

    test('a mid-score tempo change (Measure.tempoChange) is exported', () {
      NoteElement whole(String id, Step step) => NoteElement(
            pitches: [Pitch(step, octave: 4)],
            duration: NoteDuration.whole,
            id: id,
          );
      final score = Score(
        clef: Clef.treble,
        timeSignature: TimeSignature.fourFour,
        tempo: const Tempo(120),
        measures: [
          Measure([whole('a', Step.c)]),
          // Second bar slows to ♩ = 60 (a ritardando landing).
          Measure([whole('b', Step.d)], tempoChange: const Tempo(60)),
        ],
      );
      final midi = scoreToMidi(score);
      // Both the initial 120 (0x07A120) and the mid-score 60 (0x0F4240) appear.
      expect(_contains(midi, [0xFF, 0x51, 0x03, 0x07, 0xA1, 0x20]), isTrue);
      expect(_contains(midi, [0xFF, 0x51, 0x03, 0x0F, 0x42, 0x40]), isTrue);
    });

    test('time-signature meta reflects the score meter', () {
      final midi = scoreToMidi(
        Score.simple(timeSignature: const TimeSignature(6, 8), notes: 'c4:q'),
      );
      // nn=6, dd=log2(8)=3, cc=24, bb=8.
      expect(_contains(midi, [0xFF, 0x58, 0x04, 6, 3, 24, 8]), isTrue);
    });

    test('an unmetered score writes no time-signature meta', () {
      final midi = scoreToMidi(Score.simple(notes: 'c4:q'));
      expect(_contains(midi, [0xFF, 0x58]), isFalse);
    });

    test('voice 2 is written on MIDI channel 1', () {
      final midi = scoreToMidi(Score.simple(notes: 'c5:q ; c4:q'));
      expect(_contains(midi, [0x91, 60, 80]), isTrue); // C4 on channel 1
    });

    test('ends with an end-of-track meta event', () {
      final midi = scoreToMidi(Score.simple(notes: 'c4:q'));
      expect(midi.sublist(midi.length - 3), [0xFF, 0x2F, 0x00]);
    });

    test('repeats unfold into the exported notes', () {
      // A repeated single-note bar exports the note twice.
      final midi = scoreToMidi(Score.simple(
        timeSignature: TimeSignature.fourFour,
        notes: '!repeat c4:w !endrepeat',
      ));
      var count = 0;
      for (var i = 0; i + 3 <= midi.length; i++) {
        if (midi[i] == 0x90 && midi[i + 1] == 60 && midi[i + 2] == 80) count++;
      }
      expect(count, 2);
    });

    test('deterministic', () {
      final a = scoreToMidi(Score.simple(notes: 'c4:q d4 e4'));
      final b = scoreToMidi(Score.simple(notes: 'c4:q d4 e4'));
      expect(a, b);
    });

    test('emits a GM program change from metadata.midiProgram', () {
      final midi = scoreToMidi(
        Score.simple(
          notes: 'c4:q',
          metadata: const ScoreMetadata(midiProgram: 24), // nylon guitar
        ),
      );
      expect(_contains(midi, [0xC0, 24]), isTrue, reason: 'program on ch0');
      expect(_contains(midi, [0xC1, 24]), isTrue, reason: 'program on ch1');
      // …and it actually changes the output vs. the default-piano file.
      expect(midi, isNot(equals(scoreToMidi(Score.simple(notes: 'c4:q')))));
    });

    test('no program change without a program (default piano unchanged)', () {
      final midi = scoreToMidi(Score.simple(notes: 'c4:q'));
      expect(_contains(midi, [0xC0, 24]), isFalse);
    });

    test('a percussion part emits no melodic program change', () {
      final midi = scoreToMidi(
        Score.simple(
          notes: 'c4:q',
          metadata: const ScoreMetadata(midiProgram: 24, isPercussion: true),
        ),
      );
      expect(_contains(midi, [0xC0, 24]), isFalse);
    });
  });

  group('MIDI import', () {
    List<Pitch> pitchesOf(Measure m) =>
        m.elements.whereType<NoteElement>().expand((n) => n.pitches).toList();

    test('rejects non-MIDI bytes', () {
      expect(() => scoreFromMidi(Uint8List.fromList([1, 2, 3, 4])),
          throwsFormatException);
    });

    test('round-trips a melody (pitches and durations)', () {
      final source = Score.simple(
        timeSignature: TimeSignature.fourFour,
        notes: 'c4:q d4 e4 f4',
      );
      final back = scoreFromMidi(scoreToMidi(source));
      expect(back.measures, hasLength(1));
      final notes = back.measures.single.elements.whereType<NoteElement>();
      expect(notes.map((n) => n.pitches.single.toString()),
          ['C4', 'D4', 'E4', 'F4']);
      expect(notes.map((n) => n.duration), everyElement(NoteDuration.quarter));
    });

    test('round-trips a chord', () {
      final back = scoreFromMidi(scoreToMidi(Score.simple(
        timeSignature: TimeSignature.fourFour,
        notes: 'c4+e4+g4:w',
      )));
      final chord =
          back.measures.single.elements.whereType<NoteElement>().single;
      expect(chord.pitches.map((p) => p.toString()), ['C4', 'E4', 'G4']);
    });

    test('sharps round-trip exactly; flats come back as sharps', () {
      final back = scoreFromMidi(scoreToMidi(Score.simple(
        timeSignature: TimeSignature.fourFour,
        notes: 'f#4:q g4 a4 bb4',
      )));
      final names = pitchesOf(back.measures.single).map((p) => p.toString());
      // bb4 (MIDI 70) is spelled A#4 on the way back (enharmonic, documented).
      expect(names, ['F#4', 'G4', 'A4', 'A#4']);
    });

    test('splits across measures with ties', () {
      // Eight quarters → two 4/4 measures.
      final back = scoreFromMidi(scoreToMidi(Score.simple(
        timeSignature: TimeSignature.fourFour,
        notes: 'c4:q d4 e4 f4 | g4:q a4 b4 c5',
      )));
      expect(back.measures, hasLength(2));
      expect(pitchesOf(back.measures[1]).map((p) => p.toString()),
          ['G4', 'A4', 'B4', 'C5']);
    });

    test('a single note longer than a measure is split and tied', () {
      // A breve (two whole notes) sounds as one MIDI note spanning two 4/4
      // bars; import splits it into two whole notes bound by a tie.
      final back = scoreFromMidi(scoreToMidi(Score.simple(
        timeSignature: TimeSignature.fourFour,
        notes: 'c4:b',
      )));
      expect(back.measures, hasLength(2));
      final first = back.measures[0].elements.whereType<NoteElement>().last;
      expect(first.tieToNext, isTrue);
      expect(first.duration, NoteDuration.whole);
      final second = back.measures[1].elements.whereType<NoteElement>().single;
      expect(second.tieToNext, isFalse);
    });

    test('recovers the time signature from the file', () {
      final back = scoreFromMidi(scoreToMidi(Score.simple(
        timeSignature: const TimeSignature(3, 4),
        notes: 'c4:q d4 e4',
      )));
      expect(back.timeSignature, const TimeSignature(3, 4));
    });

    test('parses running status (repeated note-on status byte)', () {
      // MThd + one MTrk with two note-ons sharing a 0x90 running status.
      final track = <int>[
        0x00, 0x90, 60, 0x40, // note on C4
        0x60, 62, 0x40, //       running status: note on D4 (no 0x90)
        0x60, 60, 0x00, //       running status: C4 off (vel 0)
        0x00, 62, 0x00, //       running status: D4 off
        0x00, 0xFF, 0x2F, 0x00, // end of track
      ];
      final bytes = <int>[
        0x4D, 0x54, 0x68, 0x64, 0, 0, 0, 6, 0, 0, 0, 1, 0x00,
        0x60, // MThd, tpq 96
        0x4D, 0x54, 0x72, 0x6B, //                                     MTrk
        0, 0, 0, track.length,
        ...track,
      ];
      final score = scoreFromMidi(Uint8List.fromList(bytes));
      final measure = score.measures.single;
      final held = measure.elements.whereType<NoteElement>().single;
      final later = measure.voice2.whereType<NoteElement>().single;
      expect(held.pitches, [Pitch.parse('c4')]);
      expect(held.duration, NoteDuration.half);
      expect(later.pitches, [Pitch.parse('d4')]);
      expect(later.duration, NoteDuration.quarter);
      final spacer = measure.voice2.first as RestElement;
      expect(spacer.duration, NoteDuration.quarter);
      expect(spacer.hidden, isTrue);
    });

    test('an empty MIDI yields one empty (whole-rest) measure', () {
      final back = scoreFromMidi(scoreToMidi(Score(
        clef: Clef.treble,
        timeSignature: TimeSignature.fourFour,
        measures: const [Measure([])],
      )));
      expect(back.measures.single.elements.single, isA<RestElement>());
    });

    test('an out-of-range time-signature meta falls back to 4/4 (no hang)', () {
      // Regression: a corrupt time-signature meta with a beat-unit exponent
      // outside 1…16 (here 2^24) built a meter whose zero measure-capacity
      // spun the note-packing loop forever. The reader now ignores it via
      // TimeSignature.tryParse and defaults to 4/4.
      final track = <int>[
        0x00, 0xFF, 0x58, 0x04, 0x36, 0x18, 0x08, 0x00, // time sig 54/2^24
        0x00, 0x90, 60, 0x40, //                            note on C4
        0x60, 60, 0x00, //                                  note off
        0x00, 0xFF, 0x2F, 0x00, //                          end of track
      ];
      final bytes = <int>[
        0x4D, 0x54, 0x68, 0x64, 0, 0, 0, 6, 0, 0, 0, 1, 0x00, 0x60, // MThd
        0x4D, 0x54, 0x72, 0x6B, 0, 0, 0, track.length, ...track, //   MTrk
      ];
      final score = scoreFromMidi(Uint8List.fromList(bytes));
      expect(score.timeSignature, TimeSignature.fourFour);
    });

    test('a note lasting a max-length delta rejects cleanly (no hang)', () {
      // Regression (covfuzz): a ~40-byte file naming a single note whose
      // note-off is a maximum 4-byte VLQ delta (0x0FFFFFFF = 268,435,455 ticks)
      // away, under the smallest division (tpq = 1), made _buildScore emit one
      // measure per grid unit — ~10^9 allocations, an effectively unbounded
      // hang. The reader now rejects an out-of-range span with a FormatException.
      final track = <int>[
        0x00, 0x90, 60, 0x40, //                       note on C4
        0xFF, 0xFF, 0xFF, 0x7F, 0x80, 60, 0x40, //     +268,435,455 ticks, off
        0x00, 0xFF, 0x2F, 0x00, //                     end of track
      ];
      final bytes = <int>[
        0x4D, 0x54, 0x68, 0x64, 0, 0, 0, 6, 0, 0, 0, 1, 0x00,
        0x01, // MThd tpq=1
        0x4D, 0x54, 0x72, 0x6B, 0, 0, 0, track.length, ...track, //   MTrk
      ];
      final input = Uint8List.fromList(bytes);
      expect(() => scoreFromMidi(input), throwsFormatException);
      // And specifically not a raw RangeError / allocation blow-up.
      expect(() => scoreFromMidi(input), throwsA(isNot(isA<RangeError>())));
    });
  });

  test('mid-bar MIDI meter change closes the preceding bar and keeps its tempo',
      () {
    final track = <int>[
      0, 0xFF, 0x58, 4, 4, 2, 24, 8, // 4/4 at tick zero
      0, 0x90, 60, 80,
      32, 0x80, 60, 64, // C lasts two quarters at 16 ppq
      0, 0xFF, 0x58, 4, 3, 2, 24, 8, // 3/4 starts halfway through 4/4
      0, 0xFF, 0x51, 3, 0x0F, 0x42, 0x40, // 60 bpm
      0, 0x90, 62, 80,
      48, 0x80, 62, 64,
      0, 0xFF, 0x2F, 0,
    ];
    final bytes = Uint8List.fromList([
      ...'MThd'.codeUnits,
      0,
      0,
      0,
      6,
      0,
      0,
      0,
      1,
      0,
      16,
      ...'MTrk'.codeUnits,
      0,
      0,
      0,
      track.length,
      ...track,
    ]);
    final source = scoreFromMidi(bytes);
    for (final score in [source, scoreFromMidi(scoreToMidi(source))]) {
      expect(score.timeSignature, TimeSignature.fourFour);
      expect(score.measures, hasLength(2));
      expect(score.measures.first.actualDuration, Fraction(1, 2));
      expect(score.measures.last.timeChange, const TimeSignature(3, 4));
      final schedule = playbackSchedule(score);
      expect(schedule.timeline.map((event) => event.start),
          [Fraction.zero, Fraction(1, 2)]);
      expect(schedule.tempoMap.secondsAt(schedule.timeline.last.start), 1);
      expect(schedule.tempoMap.secondsAt(schedule.timeline.last.end), 4);
    }
  });

  test('MIDI and MusicXML keep a tempo between quantized note positions', () {
    final track = <int>[
      0, 0xFF, 0x51, 3, 0x07, 0xA1, 0x20, // 120 bpm
      0, 0x90, 60, 80,
      60, 0xFF, 0x51, 3, 0x0F, 0x42, 0x40, // 60 bpm at tick 60
      0x83, 0x24, 0x80, 60, 64, // C ends at tick 480
      0, 0x90, 62, 80,
      0x83, 0x60, 0x80, 62, 64, // D ends at tick 960
      0, 0xFF, 0x2F, 0,
    ];
    final bytes = Uint8List.fromList([
      ...'MThd'.codeUnits,
      0, 0, 0, 6, 0, 0, 0, 1, 0x01, 0xE0, // 480 ticks per quarter
      ...'MTrk'.codeUnits,
      0, 0, 0, track.length,
      ...track,
    ]);
    final source = scoreFromMidi(bytes);
    final xml = scoreFromMusicXml(scoreToMusicXml(source));
    for (final score in [
      source,
      xml,
      scoreFromMidi(scoreToMidi(xml)),
      multiPartScoreFromMidi(bytes).parts.single,
    ]) {
      expect(score.tempo?.quarterBpm, 120);
      final change = score.measures.single.inlineTempos.single;
      expect(change.onset, Fraction(1, 32));
      expect(change.tempo.quarterBpm, 60);
      expect(change.tempo.printed, isFalse);
      final schedule = playbackSchedule(score);
      final notes = schedule.timeline.where((event) => !event.isRest);
      expect(notes.map((note) => schedule.tempoMap.secondsAt(note.start)),
          [0, 0.9375]);
    }
  });

  test('ensemble MIDI restores the opening meter on each repeated pass', () {
    final theme = Score.simple(
        notes: '!repeat r:w | d4:h. !endrepeat',
        timeSignature: TimeSignature.fourFour);
    final lead = theme.copyWith(measures: [
      theme.measures.first,
      theme.measures.last.copyWith(timeChange: const TimeSignature(3, 4)),
    ]);
    final bass = Score.simple(notes: 'c3:w | d3:h.');
    final midi = multiPartScoreToMidi(MultiPartScore([lead, bass]));
    final back = multiPartScoreFromMidi(midi);
    expect(back.parts, hasLength(2));
    for (final part in back.parts) {
      expect(part.measures.map((bar) => bar.timeChange), [
        null,
        const TimeSignature(3, 4),
        TimeSignature.fourFour,
        const TimeSignature(3, 4)
      ]);
    }
    final notes =
        playbackTimeline(back.parts.last).where((note) => !note.isRest);
    expect(notes.map((note) => note.start),
        [Fraction.zero, Fraction(1, 1), Fraction(7, 4), Fraction(11, 4)]);
    expect(notes.last.end, Fraction(7, 2));
  });

  test('simultaneous notes with different releases keep separate durations',
      () {
    final score = Score.simple(
        notes: 'c4:w ; e4:q f4:q g4:h', timeSignature: TimeSignature.fourFour);
    final back = scoreFromMidi(scoreToMidi(score));
    final measure = back.measures.single;
    final bass = measure.elements.whereType<NoteElement>().single;
    expect(bass.pitches, [Pitch.parse('c4')]);
    expect(bass.duration, NoteDuration.whole);
    expect(measure.voice2.whereType<NoteElement>().map((note) => note.duration),
        [NoteDuration.quarter, NoteDuration.quarter, NoteDuration.half]);
  });

  test('ties sustain only matching pitches when chords change', () {
    final score = Score.simple(
        notes: 'c4+e4:q~ c4+g4:q g4:h', timeSignature: TimeSignature.fourFour);
    final back = scoreFromMidi(scoreToMidi(score));
    final measure = back.measures.single;
    final held = measure.elements.whereType<NoteElement>().first;
    expect(held.pitches, [Pitch.parse('c4')]);
    expect(held.duration, NoteDuration.half);
    final changing = measure.voice2.whereType<NoteElement>();
    expect(changing.map((note) => note.pitches.single),
        [Pitch.parse('e4'), Pitch.parse('g4')]);
    expect(changing.map((note) => note.duration),
        everyElement(NoteDuration.quarter));
  });

  test('a selected chord tie in Score.simple only sustains that pitch', () {
    final score = Score.simple(
        notes: 'c4+e4~:h c4+e4:h', timeSignature: TimeSignature.fourFour);
    final measure = scoreFromMidi(scoreToMidi(score)).measures.single;
    final held = measure.elements.whereType<NoteElement>().single;
    expect(held.pitches, [Pitch.parse('e4')]);
    expect(held.duration, NoteDuration.whole);
    final struck = measure.voice2.whereType<NoteElement>();
    expect(struck.map((note) => note.pitches.single),
        [Pitch.parse('c4'), Pitch.parse('c4')]);
    expect(
        struck.map((note) => note.duration), everyElement(NoteDuration.half));
  });

  test('a barline tie stays sustained beside the moving voice', () {
    final score = Score.simple(
        notes: 'c3:w~ ; e4:q f4 g4 a4 | c3:h r:h ; b4:w',
        timeSignature: TimeSignature.fourFour);
    final midi = scoreToMidi(score);
    final back = multiPartScoreFromMidi(midi).parts.single;
    final first = back.measures.first.elements.whereType<NoteElement>().single;
    final second = back.measures.last.voice2.whereType<NoteElement>().single;
    // The longest note at each simultaneous onset takes the first free lane.
    // The tied note retains its original lane while the long B enters beside it.
    final tied = [
      for (final m in back.measures)
        for (final voice in m.voices)
          for (final n in voice.whereType<NoteElement>())
            if (n.pitches.single == Pitch.parse('c3')) n,
    ];
    expect(first, tied.first);
    expect(first.tieToNext, isTrue);
    expect(tied.map((note) => note.duration),
        [NoteDuration.whole, NoteDuration.half]);
    expect(tied.last.tieToNext, isFalse);
    expect(second.pitches, [Pitch.parse('b4')]);
    expect(second.duration, NoteDuration.whole);
  });

  test('a tie follows the written successor after a repeat', () {
    final score = Score.simple(
        notes: '!repeat c4:w | c4:w~ !endrepeat | c4:w',
        timeSignature: TimeSignature.fourFour);
    final midi = scoreToMidi(score);
    final attacks = [
      for (var i = 0; i + 2 < midi.length; i++)
        if (midi[i] == 0x90 && midi[i + 1] == 60) midi[i + 2],
    ];
    expect(attacks, hasLength(4));
    final back = scoreFromMidi(midi);
    expect(back.measures[1].elements.whereType<NoteElement>().single.tieToNext,
        isFalse);
    expect(back.measures[3].elements.whereType<NoteElement>().single.tieToNext,
        isTrue);
  });

  test('more than four releases falls back without dropping chord pitches', () {
    final track = <int>[
      for (var key = 60; key < 65; key++) ...[0, 0x90, key, 64],
      for (var key = 60; key < 65; key++) ...[4, 0x80, key, 64],
      0,
      0xFF,
      0x2F,
      0,
    ];
    final bytes = Uint8List.fromList([
      ...'MThd'.codeUnits,
      0,
      0,
      0,
      6,
      0,
      0,
      0,
      1,
      0,
      16,
      ...'MTrk'.codeUnits,
      0,
      0,
      0,
      track.length,
      ...track,
    ]);
    final back = scoreFromMidi(bytes);
    expect(back.measures.single.voice2, isEmpty);
    expect(
      back.measures.single.elements
          .whereType<NoteElement>()
          .first
          .pitches
          .map((p) => p.midiNumber),
      [60, 61, 62, 63, 64],
    );
  });

  group('dotted durations round-trip (a whole note-value, not a tied split)',
      () {
    List<String> durs(Score s) => s.measures
        .expand((m) => m.elements)
        .map((e) => '${e.duration.base.name}${'.' * e.duration.dots}')
        .toList();
    // A dotted span used to import as a power-of-two note tied to its
    // remainder (dotted quarter → quarter + eighth); the tick→value decoder now
    // recognises dotted (·1.5) and double-dotted (·1.75) values directly.
    for (final notes in const [
      'c4:q. d4:e', // dotted quarter
      'c4:h. d4:q', // dotted half
      'c4:e. d4:s c4:q', // dotted eighth
      'c4:q.. d4:s', // double-dotted quarter
    ]) {
      test('"$notes"', () {
        final src =
            Score.simple(notes: notes, timeSignature: TimeSignature.fourFour);
        final back = scoreFromMidi(scoreToMidi(src));
        expect(durs(back), durs(src),
            reason: 'a dotted value must not split into tied notes');
      });
    }
  });

  group('velocity from dynamics + articulations', () {
    NoteElement note(String id, Step step,
            {Set<Articulation> arts = const {}}) =>
        NoteElement(
          pitches: [Pitch(step, octave: 4)],
          duration: NoteDuration.quarter,
          id: id,
          articulations: arts,
        );
    Score score(List<MusicElement> els,
            {List<DynamicMarking> dyn = const []}) =>
        Score(clef: Clef.treble, measures: [Measure(els)], dynamics: dyn);

    test('no dynamic keeps the mezzo-forte default (80) — byte-compatible', () {
      final midi = scoreToMidi(score([note('n', Step.c)]));
      expect(_contains(midi, [0x90, 60, 80]), isTrue);
    });

    test('forte is louder, pianissimo is softer', () {
      final f = scoreToMidi(
        score([note('n', Step.c)],
            dyn: const [DynamicMarking('n', DynamicLevel.f)]),
      );
      expect(_contains(f, [0x90, 60, 96]), isTrue);
      final pp = scoreToMidi(
        score([note('n', Step.c)],
            dyn: const [DynamicMarking('n', DynamicLevel.pp)]),
      );
      expect(_contains(pp, [0x90, 60, 33]), isTrue);
    });

    test('a graduated mark carries forward; an accent mark does not', () {
      final midi = scoreToMidi(
        score(
          [
            note('n0', Step.c), // f
            note('n1', Step.d), // still f (carried)
            note('n2', Step.e), // sf accent
            note('n3', Step.f), // back to f (accent did not stick)
          ],
          dyn: const [
            DynamicMarking('n0', DynamicLevel.f),
            DynamicMarking('n2', DynamicLevel.sf),
          ],
        ),
      );
      expect(_contains(midi, [0x90, 60, 96]), isTrue); // n0 f
      expect(_contains(midi, [0x90, 62, 96]), isTrue); // n1 carried f
      expect(_contains(midi, [0x90, 64, 112]), isTrue); // n2 sf
      expect(_contains(midi, [0x90, 65, 96]), isTrue); // n3 f again
    });

    test('dynamic levels and accents stay in their own voice', () {
      final score = Score(clef: Clef.treble, measures: [
        Measure([
          note('lead0', Step.c),
          note('lead1', Step.d),
          note('lead2', Step.e),
          note('lead3', Step.f),
        ], voice2: [
          note('bass0', Step.g),
          const RestElement(NoteDuration.quarter, id: 'bassRest'),
          note('bass2', Step.a),
          note('bass3', Step.b),
        ]),
      ], dynamics: const [
        DynamicMarking('lead0', DynamicLevel.p),
        DynamicMarking('bass0', DynamicLevel.f),
        DynamicMarking('bassRest', DynamicLevel.pp),
        DynamicMarking('bass2', DynamicLevel.sf),
      ]);
      final midi = scoreToMidi(score);
      for (final key in [60, 62, 64, 65]) {
        expect(_contains(midi, [0x90, key, 49]), isTrue);
      }
      expect(_contains(midi, [0x91, 67, 96]), isTrue);
      expect(_contains(midi, [0x91, 69, 112]), isTrue);
      expect(_contains(midi, [0x91, 71, 33]), isTrue);
    });

    test('a dynamic and accent on one note both contribute', () {
      final midi = scoreToMidi(score(
        [note('a', Step.c), note('b', Step.d)],
        dyn: const [
          DynamicMarking('a', DynamicLevel.p),
          DynamicMarking('a', DynamicLevel.sfz),
        ],
      ));
      expect(_contains(midi, [0x90, 60, 118]), isTrue);
      expect(_contains(midi, [0x90, 62, 49]), isTrue);
    });

    test('a hairpin interpolates in musical time within its own voice', () {
      final score =
          Score.simple(notes: 'c4:q d4:e e4:e f4:q ; c3:q d3:q e3:q').copyWith(
        dynamics: const [
          DynamicMarking('e0', DynamicLevel.p),
          DynamicMarking('e3', DynamicLevel.f),
        ],
        hairpins: const [Hairpin('e0', 'e3', HairpinType.crescendo)],
      );
      final midi = scoreToMidi(score);
      expect(_contains(midi, [0x90, 60, 49]), isTrue);
      expect(_contains(midi, [0x90, 62, 73]), isTrue);
      expect(_contains(midi, [0x90, 64, 84]), isTrue);
      expect(_contains(midi, [0x90, 65, 96]), isTrue);
      for (final key in [48, 50, 52]) {
        expect(_contains(midi, [0x91, key, 80]), isTrue);
      }
    });

    test('an unmarked hairpin endpoint uses the same ramp on each pass', () {
      final score = Score.simple(notes: '!repeat c4:q d4 e4 !endrepeat')
          .copyWith(hairpins: const [
        Hairpin('e0', 'e2', HairpinType.diminuendo),
      ]);
      final imported = scoreFromMidi(scoreToMidi(score));
      final velocities = imported.measures
          .expand((measure) => measure.elements.whereType<NoteElement>())
          .map((note) => note.velocity);
      expect(velocities, [80, 72, 64, 80, 72, 64]);
    });

    test('accent articulation bumps the attack (+15)', () {
      final midi = scoreToMidi(
        score([
          note('a', Step.c, arts: const {Articulation.accent}),
        ]),
      );
      expect(_contains(midi, [0x90, 60, 95]), isTrue); // 80 + 15
    });

    test('staccato shortens the note without changing its velocity', () {
      final plain = scoreToMidi(score([note('p', Step.c)]));
      final stac = scoreToMidi(
        score([
          note('s', Step.c, arts: const {Articulation.staccato})
        ]),
      );
      // Same attack velocity …
      expect(_contains(stac, [0x90, 60, 80]), isTrue);
      // … but a different (shorter) note, so the byte streams differ.
      expect(stac, isNot(equals(plain)));
    });
  });
}
