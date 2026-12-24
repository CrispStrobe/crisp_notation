@Timeout(Duration(minutes: 5))
library;

import 'dart:convert';
import 'dart:io';

import 'package:crisp_notation_core/crisp_notation_core.dart';
import 'package:test/test.dart';

/// Live tests: they invoke the real `bin/crisp_notation.dart` as a subprocess and
/// assert on the files and output it produces.
///
/// The CLI is compiled to a native executable **once** in `setUpAll`, and every
/// case then execs that binary. Running `dart run bin/crisp_notation.dart` per
/// case instead re-JITs the whole workspace each time — ~30s a case, which blew
/// the default 30s timeout and made the suite unrunnable in CI.

/// Whether the Flutter SDK is available (PNG rendering delegates to it).
bool _hasFlutter() {
  try {
    return Process.runSync('flutter', ['--version']).exitCode == 0;
  } on ProcessException {
    return false;
  }
}

void main() {
  late Directory tmp;
  late String samplePath;
  late String metadataPath;
  late String exe;

  // Resolve the SMuFL metadata (a sibling package asset) once, absolutely.
  metadataPath = File('../crisp_notation/assets/smufl/bravura_metadata.json')
      .absolute
      .path;

  Future<ProcessResult> run(List<String> args) => Process.run(
        exe,
        args,
        workingDirectory: Directory.current.path,
        // The compiled binary lives in a temp dir, so it cannot walk up to the
        // checkout to find the Flutter package the PNG path needs — point it
        // there explicitly.
        environment: {
          'CRISP_NOTATION_PACKAGE': File('../crisp_notation').absolute.path,
        },
      );

  setUpAll(() {
    tmp = Directory.systemTemp.createTempSync('crisp_notation_cli_test');

    // Compile once; every case below execs this binary.
    exe = '${tmp.path}/crisp_notation${Platform.isWindows ? '.exe' : ''}';
    final built = Process.runSync(
      Platform.resolvedExecutable,
      ['compile', 'exe', 'bin/crisp_notation.dart', '-o', exe],
      workingDirectory: Directory.current.path,
    );
    if (built.exitCode != 0) {
      throw StateError('could not compile the CLI under test:\n'
          '${built.stdout}\n${built.stderr}');
    }

    samplePath = '${tmp.path}/sample.musicxml';
    File(samplePath).writeAsStringSync(scoreToMusicXml(Score.simple(
      timeSignature: TimeSignature.fourFour,
      notes: 'c4:q d4 e4 f4 | g4:h a4',
    )));
  });

  tearDownAll(() => tmp.deleteSync(recursive: true));

  test('teach can choose register and writes technical string numbers',
      () async {
    final path = '${tmp.path}/lesson.musicxml';
    final r = await run([
      'teach',
      samplePath,
      path,
      '--instrument',
      'cello',
      '--auto-key',
      '--roman-strings',
      '--note-names',
      '--bowings'
    ]);
    expect(r.exitCode, 0, reason: '${r.stderr}');
    final xml = File(path).readAsStringSync();
    expect(xml, contains('<string>'));
    expect(xml, contains('<fingering>'));
    expect(xml, contains('<down-bow'));
    expect(scoreFromMusicXml(xml).clef, Clef.bass);
  });

  test('teach accepts a named signature and rejects conflicting requests',
      () async {
    final path = '${tmp.path}/named.musicxml';
    final args = ['teach', samplePath, path, '--instrument', 'cello', '--key'];
    final r = await run([...args, 'D']);
    expect(r.exitCode, 0, reason: '${r.stderr}');
    final xml = File(path).readAsStringSync();
    expect(scoreFromMusicXml(xml).keySignature.fifths, 2);
    expect((await run([...args, 'Z'])).exitCode, isNot(0));
    expect((await run([...args, 'D', '--shift', '1'])).exitCode, isNot(0));
    expect(File(path).readAsStringSync(), xml);
  });

  test('teach prints attack counts and protects output on impossible limits',
      () async {
    final path = '${tmp.path}/limited.musicxml';
    final args = [
      'teach',
      samplePath,
      path,
      '--instrument',
      'cello',
      '--stats',
      '--max-finger'
    ];
    final r = await run([...args, '4', '--auto-key']);
    expect(r.exitCode, 0, reason: '${r.stderr}');
    expect(r.stdout, contains('Strings used:'));
    expect(r.stdout, contains('Attacks (open, 1, 2, 3, 4):'));
    final xml = File(path).readAsStringSync();
    for (final value in ['0', '5', 'x']) {
      expect((await run([...args, value, '--auto-key'])).exitCode, isNot(0));
      expect(File(path).readAsStringSync(), xml);
    }
  });
  test('one staff wraps to width and paged SVG embeds the explicit music font',
      () async {
    final input = '${tmp.path}/lines.musicxml';
    final song = Score.simple(
        timeSignature: TimeSignature.fourFour,
        notes: List.filled(6, 'd3:q e3 f3 g3').join(' | '));
    File(input).writeAsStringSync(scoreToMusicXml(song));
    final path = '${tmp.path}/wrapped.svg';
    final font =
        File('../crisp_notation/assets/fonts/Bravura.otf').absolute.path;
    final r =
        await run(['render', input, path, '--width', '28', '--font', font]);
    expect(r.exitCode, 0, reason: '${r.stderr}');
    final wrapped = File(path).readAsStringSync();
    expect(wrapped, contains('data:font/otf;base64,'));
    expect('<g transform='.allMatches(wrapped).length, greaterThan(1));
    File(input).writeAsStringSync(multiPartToMusicXml(
        MultiPartScore([song], systemBreaks: {2}, pageBreaks: {4})));
    final paged = await run([
      'render',
      input,
      path,
      '--pages',
      '--font',
      font,
      '--system-gap',
      '3'
    ]);
    expect(paged.exitCode, 0, reason: '${paged.stderr}');
    final svg = File(path).readAsStringSync();
    expect(svg, contains('id="page-2"'));
    expect(svg, contains('data:font/otf;base64,'));
    expect('scale(12.0)'.allMatches(svg).length, 3);
  });
  test('teach reads a staff and voice directly and honors a fixed shift',
      () async {
    final source = '${tmp.path}/voices.musicxml',
        dest = '${tmp.path}/solo.musicxml';
    final score = Score.simple(
        timeSignature: TimeSignature.fourFour, notes: 'd4:w ; a4:w');
    File(source)
        .writeAsStringSync(multiPartToMusicXml(MultiPartScore([score, score])));
    final result = await run([
      'teach',
      source,
      dest,
      '--instrument',
      'cello',
      '--part',
      '2',
      '--voice',
      '2',
      '--shift',
      '-12'
    ]);
    expect(result.exitCode, 0, reason: '${result.stderr}');
    final solo = scoreFromMusicXml(File(dest).readAsStringSync());
    expect(
        (solo.measures.single.elements.single as NoteElement)
            .pitches
            .single
            .midiNumber,
        57);
    expect(solo.measures.single.voice2, isEmpty);
  });
  test(
      'teach enforces finger and string constraints without overwriting on failure',
      () async {
    final input = '${tmp.path}/locked.musicxml',
        out = '${tmp.path}/checked.musicxml';
    final score =
        Score.simple(timeSignature: TimeSignature.fourFour, notes: 'a4:w=4');
    final args = [
      'teach',
      input,
      out,
      '--instrument',
      'violin',
      '--keep-fingering',
      '--voice',
      '1',
      '--fill-rests'
    ];
    File(input).writeAsStringSync(scoreToMusicXml(score));
    final result = await run(args);
    expect(result.exitCode, 0, reason: '${result.stderr}');
    final before = File(out).readAsStringSync();
    expect(before, contains('<string>3</string>'));
    File(input)
        .writeAsStringSync(scoreToMusicXml(score.copyWith(tabVoicings: const [
      TabVoicing('e0', [1])
    ])));
    expect((await run(args)).exitCode, 1);
    expect(File(out).readAsStringSync(), before);
  });
  test('info summarizes the score', () async {
    final r = await run(['info', samplePath]);
    expect(r.exitCode, 0);
    expect(r.stdout, contains('meter:      4/4'));
    expect(r.stdout, contains('measures:   2'));
    expect(r.stdout, contains('elements:   6'));
  });

  const references = '../crisp_notation_core/test/data/reference';

  test('convert writes GABC chant', () async {
    final source = '${tmp.path}/kyrie_in.gabc';
    File(source).writeAsStringSync('name:Kyrie;\n%%\n'
        '(c4) KY(f)ri(gh)e(g.) (:) e(h)lé(ji)i(h)son.(g.) (::)');
    final out = '${tmp.path}/kyrie_out.gabc';
    final r = await run(['convert', source, out]);
    expect(r.exitCode, 0, reason: '${r.stderr}');
    expect(scoreFromGabc(File(out).readAsStringSync()),
        scoreFromGabc(File(source).readAsStringSync()));
  });

  test('quartet retains parts through MEI, MuseScore and MusicXML conversion',
      () async {
    final input = File('$references/quartet.musicxml').absolute.path;
    final original = multiPartScoreFromMusicXml(File(input).readAsStringSync());
    var source = input;
    for (final extension in ['mei', 'mscz', 'mxl']) {
      final destination = '${tmp.path}/quartet.$extension';
      final result = await run(['convert', source, destination]);
      expect(result.exitCode, 0, reason: '${result.stderr}');
      source = destination;
    }
    final back = multiPartScoreFromMusicXml(
        readMusicXmlFromMxl(File(source).readAsBytesSync()));
    expect(back.parts.map((part) => part.metadata.instrument),
        original.parts.map((part) => part.metadata.instrument));
    for (var index = 0; index < original.parts.length; index++) {
      final expected = original.parts[index].atConcertPitch();
      final actual = back.parts[index].atConcertPitch();
      expect(
        actual.measures
            .expand((bar) => bar.elements)
            .whereType<NoteElement>()
            .expand((note) => note.pitches),
        expected.measures
            .expand((bar) => bar.elements)
            .whereType<NoteElement>()
            .expand((note) => note.pitches),
      );
    }
    final abc = '${tmp.path}/quartet.abc';
    final abcResult = await run(['convert', input, abc]);
    expect(abcResult.exitCode, 0, reason: '${abcResult.stderr}');
    final abcScore = multiPartScoreFromAbc(File(abc).readAsStringSync());
    expect(abcScore.parts.map((part) => part.metadata.instrument),
        original.parts.map((part) => part.metadata.instrument));
    final midi = '${tmp.path}/quartet.mid';
    final midiResult = await run(['convert', input, midi]);
    expect(midiResult.exitCode, 0, reason: '${midiResult.stderr}');
    expect(File(midi).readAsBytesSync().sublist(8, 12), [0, 1, 0, 5]);
    final midiXml = '${tmp.path}/from_midi.musicxml';
    final midiImport = await run(['convert', midi, midiXml]);
    expect(midiImport.exitCode, 0, reason: '${midiImport.stderr}');
    final midiScore =
        multiPartScoreFromMusicXml(File(midiXml).readAsStringSync());
    expect(midiScore.parts.map((part) => part.metadata.instrument),
        original.parts.map((part) => part.metadata.instrument));
    for (var index = 0; index < original.parts.length; index++) {
      Iterable<int> pitches(Score part) => part.measures
          .expand((bar) => bar.elements)
          .whereType<NoteElement>()
          .expand((note) => note.pitches)
          .map((pitch) => pitch.midiNumber);
      expect(pitches(midiScore.parts[index]),
          pitches(original.parts[index].atConcertPitch()));
    }
    final viola = '${tmp.path}/viola.musicxml';
    final track = await run(['convert', midi, viola, '--track', '2']);
    expect(track.exitCode, 0, reason: '${track.stderr}');
    final selected =
        multiPartScoreFromMusicXml(File(viola).readAsStringSync()).parts.single;
    expect(selected.metadata.instrument, 'Viola');
    expect((await run(['convert', input, midi, '--single'])).exitCode, 0);
    expect(File(midi).readAsBytesSync().sublist(8, 12), [0, 0, 0, 1]);
  });

  test('single-track MIDI conversion retains overlapping note durations',
      () async {
    final midi = '${tmp.path}/overlap.mid';
    final input = Score.simple(
        notes: 'c4:w ; e4:q f4:q g4:h', timeSignature: TimeSignature.fourFour);
    File(midi).writeAsBytesSync(scoreToMidi(input));
    final xml = '${tmp.path}/overlap.musicxml';
    final result = await run(['convert', midi, xml]);
    expect(result.exitCode, 0, reason: '${result.stderr}');
    final back = scoreFromMusicXml(File(xml).readAsStringSync());
    final measure = back.measures.single;
    expect(measure.elements.whereType<NoteElement>().single.duration,
        NoteDuration.whole);
    expect(measure.voice2.whereType<NoteElement>().map((note) => note.duration),
        [NoteDuration.quarter, NoteDuration.quarter, NoteDuration.half]);
  });

  test('MIDI conversion writes meter changes on the right MusicXML bars',
      () async {
    final source = Score.simple(
        notes: 'c4:w | d4:h. | e4:w', timeSignature: TimeSignature.fourFour);
    final score = source.copyWith(measures: [
      source.measures[0],
      source.measures[1].copyWith(timeChange: const TimeSignature(3, 4)),
      source.measures[2].copyWith(timeChange: TimeSignature.fourFour),
    ]);
    final midi = '${tmp.path}/meter.mid';
    File(midi).writeAsBytesSync(scoreToMidi(score));
    final xml = '${tmp.path}/meter.musicxml';
    final result = await run(['convert', midi, xml]);
    expect(result.exitCode, 0, reason: '${result.stderr}');
    final back = scoreFromMusicXml(File(xml).readAsStringSync());
    expect(back.measures.map((bar) => bar.timeChange),
        [null, const TimeSignature(3, 4), TimeSignature.fourFour]);
    expect(playbackTimeline(back).map((event) => event.start),
        [Fraction.zero, Fraction(1, 1), Fraction(7, 4)]);
  });

  test('timeline --score-tempo follows tempo changes on the second pass',
      () async {
    final result = await run([
      'timeline',
      File('$references/repeat_tempo.musicxml').absolute.path,
      '--score-tempo',
    ]);
    expect(result.exitCode, 0, reason: '${result.stderr}');
    final rows = (result.stdout as String).trim().split('\n').skip(1);
    expect(rows.map((row) => row.split('\t')[3]),
        ['0.000', '2.000', '6.000', '8.000']);
  });

  test('standalone CLI finds Bravura beside its executable', () async {
    final font = File('../crisp_notation/assets/fonts/Bravura.otf')
        .copySync('${tmp.path}/Bravura.otf');
    try {
      final pdf = '${tmp.path}/standalone.pdf';
      final svg = '${tmp.path}/standalone.svg';
      final pdfResult = await run(['render', samplePath, pdf]);
      expect(pdfResult.exitCode, 0, reason: '${pdfResult.stderr}');
      expect(
          latin1.decode(File(pdf).readAsBytesSync()), contains('/FontFile3'));
      final svgResult = await run(['render', samplePath, svg]);
      expect(svgResult.exitCode, 0, reason: '${svgResult.stderr}');
      expect(File(svg).readAsStringSync(), contains('@font-face'));
    } finally {
      font.deleteSync();
    }
  });

  test('PNG and SVG select the same staves for an overridden input format',
      () async {
    if (!_hasFlutter()) {
      markTestSkipped('flutter not on PATH');
      return;
    }
    final score =
        File('$references/quartet.musicxml').copySync('${tmp.path}/score.dat');
    final png = '${tmp.path}/selected.png';
    final svg = '${tmp.path}/selected.svg';
    final options = ['--from', 'musicxml', '--single'];
    final raster = await run(['render', score.path, png, ...options]);
    expect(raster.exitCode, 0, reason: '${raster.stderr}');
    final bytes = File(png).readAsBytesSync();
    expect(bytes.take(8), [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]);
    final height =
        (bytes[20] << 24) | (bytes[21] << 16) | (bytes[22] << 8) | bytes[23];
    // One staff and its ledger lines fit the same scale that the existing
    // multipart PNG test uses to show two taller staves.
    expect(height, lessThan(130));
    final vector = await run(['render', score.path, svg, ...options]);
    expect(vector.exitCode, 0, reason: '${vector.stderr}');
    expect(vector.stdout, isNot(contains('4 staves')));
  }, timeout: const Timeout(Duration(minutes: 5)));

  test('LilyPond reads as input: info, convert and a multi-staff render',
      () async {
    final ly = '${tmp.path}/duo.ly';
    File(ly).writeAsStringSync(r'''
\version "2.24.0"
\score { <<
  \new Staff \relative c'' { \time 3/4 c4 d e | f2. }
  \new Staff \relative c { \clef bass c2. | g2. }
>> }''');
    final info = await run(['info', ly]);
    expect(info.exitCode, 0, reason: '${info.stderr}');
    expect(info.stdout, contains('meter:      3/4'));
    expect(info.stdout, contains('measures:   2'));
    final xml = '${tmp.path}/duo.musicxml';
    expect((await run(['convert', ly, xml])).exitCode, 0);
    final back = scoreFromMusicXml(File(xml).readAsStringSync());
    expect(back.measures.first.elements.whereType<NoteElement>().first.pitches,
        [const Pitch(Step.c, octave: 5)]);
    final svg = '${tmp.path}/duo.svg';
    final r = await run(['render', ly, svg, '--metadata', metadataPath]);
    expect(r.exitCode, 0, reason: '${r.stderr}');
    expect(File(svg).readAsStringSync(), contains('<svg'));
  });

  test(
      'issues #10–#12: render draws staccatissimo and the tempo mark, '
      'and a multi-rest part converts with its text', () async {
    final xml = '${tmp.path}/dvorak.musicxml';
    File(xml).writeAsStringSync('''
<score-partwise version="3.1">
<part-list><score-part id="P1"><part-name>Vl</part-name></score-part></part-list>
<part id="P1">
<measure number="1"><attributes><divisions>24</divisions><key><fifths>1</fifths></key>
<time><beats>4</beats><beat-type>8</beat-type></time><clef><sign>G</sign><line>2</line></clef>
<measure-style><multiple-rest>2</multiple-rest></measure-style></attributes>
<direction placement="above"><direction-type><words>Adagio</words></direction-type>
<direction-type><metronome><beat-unit>eighth</beat-unit><per-minute>63</per-minute></metronome></direction-type>
<sound tempo="31.5"/></direction>
<note><rest measure="yes"/><duration>48</duration><voice>1</voice></note></measure>
<measure number="2"><note><rest measure="yes"/><duration>48</duration><voice>1</voice></note></measure>
<measure number="3"><note><pitch><step>D</step><octave>5</octave></pitch><duration>48</duration>
<voice>1</voice><type>half</type><notations><articulations><staccatissimo/></articulations></notations></note></measure>
</part></score-partwise>''');
    final svg = '${tmp.path}/dvorak.svg';
    final r = await run(['render', xml, svg, '--metadata', metadataPath]);
    expect(r.exitCode, 0, reason: '${r.stderr}');
    final out = File(svg).readAsStringSync();
    expect(out, contains(''), reason: 'staccatissimo glyph (#10)');
    expect(out, contains(''), reason: 'eighth-note metronome mark (#12)');
    expect(out, contains('Adagio'), reason: 'text on the multi-rest (#11)');
    final back = '${tmp.path}/dvorak_back.musicxml';
    expect((await run(['convert', xml, back])).exitCode, 0);
    final round = File(back).readAsStringSync();
    expect(RegExp('<measure ').allMatches(round).length, 3,
        reason: 'the covered bar is written back, not lost or doubled');
    expect(round, contains('Adagio'));
  });

  test('timeline prints element onsets', () async {
    final r = await run(['timeline', samplePath]);
    expect(r.exitCode, 0);
    expect(r.stdout, contains('e0\t0/1\t1/4'));
    expect((r.stdout as String).trim().split('\n'), hasLength(7)); // header + 6
  });

  test('convert MusicXML → MIDI writes an SMF', () async {
    final out = '${tmp.path}/out.mid';
    final r = await run(['convert', samplePath, out]);
    expect(r.exitCode, 0);
    final bytes = File(out).readAsBytesSync();
    expect(bytes.sublist(0, 4), [0x4D, 0x54, 0x68, 0x64]); // "MThd"
  });

  test('MIDI round-trips back to a parseable MusicXML', () async {
    final mid = '${tmp.path}/rt.mid';
    final xml = '${tmp.path}/rt.musicxml';
    expect((await run(['convert', samplePath, mid])).exitCode, 0);
    expect((await run(['convert', mid, xml])).exitCode, 0);
    final score = scoreFromMusicXml(File(xml).readAsStringSync());
    final pitches = score.measures
        .expand((m) => m.elements)
        .whereType<NoteElement>()
        .expand((n) => n.pitches)
        .map((p) => p.toString());
    expect(pitches, containsAll(['C4', 'D4', 'E4', 'F4']));
  });

  test('convert MusicXML → .mscz writes a zip, and back preserves pitches',
      () async {
    final mscz = '${tmp.path}/out.mscz';
    final xml = '${tmp.path}/rt.musicxml';
    expect((await run(['convert', samplePath, mscz])).exitCode, 0);
    expect(File(mscz).readAsBytesSync().sublist(0, 2), [0x50, 0x4B]); // "PK"
    expect((await run(['convert', mscz, xml])).exitCode, 0);
    final pitches = scoreFromMusicXml(File(xml).readAsStringSync())
        .measures
        .expand((m) => m.elements)
        .whereType<NoteElement>()
        .expand((n) => n.pitches)
        .map((p) => p.toString());
    expect(pitches, containsAll(['C4', 'D4', 'E4', 'F4', 'G4', 'A4']));
  });

  test('convert MusicXML → .mxl (compressed) round-trips the pitches',
      () async {
    final mxl = '${tmp.path}/out.mxl';
    final xml = '${tmp.path}/rt2.musicxml';
    expect((await run(['convert', samplePath, mxl])).exitCode, 0);
    expect(File(mxl).readAsBytesSync().sublist(0, 2), [0x50, 0x4B]); // "PK"
    expect((await run(['convert', mxl, xml])).exitCode, 0);
    final pitches = scoreFromMusicXml(File(xml).readAsStringSync())
        .measures
        .expand((m) => m.elements)
        .whereType<NoteElement>()
        .expand((n) => n.pitches)
        .map((p) => p.toString());
    expect(pitches, containsAll(['C4', 'D4', 'E4', 'F4', 'G4', 'A4']));
  });

  test('convert MusicXML → .mei → MusicXML round-trips the pitches', () async {
    final mei = '${tmp.path}/out.mei';
    final xml = '${tmp.path}/rt3.musicxml';
    expect((await run(['convert', samplePath, mei])).exitCode, 0);
    expect(File(mei).readAsStringSync(), contains('<mei'));
    expect((await run(['convert', mei, xml])).exitCode, 0);
    final pitches = scoreFromMusicXml(File(xml).readAsStringSync())
        .measures
        .expand((m) => m.elements)
        .whereType<NoteElement>()
        .expand((n) => n.pitches)
        .map((p) => p.toString());
    expect(pitches, containsAll(['C4', 'D4', 'E4', 'F4', 'G4', 'A4']));
  });

  test('convert MusicXML → .krn → MusicXML round-trips the pitches', () async {
    final krn = '${tmp.path}/out.krn';
    final xml = '${tmp.path}/rt4.musicxml';
    expect((await run(['convert', samplePath, krn])).exitCode, 0);
    expect(File(krn).readAsStringSync(), startsWith('**kern'));
    expect((await run(['convert', krn, xml])).exitCode, 0);
    final pitches = scoreFromMusicXml(File(xml).readAsStringSync())
        .measures
        .expand((m) => m.elements)
        .whereType<NoteElement>()
        .expand((n) => n.pitches)
        .map((p) => p.toString());
    expect(pitches, containsAll(['C4', 'D4', 'E4', 'F4', 'G4', 'A4']));
  });

  test('convert MusicXML → .ly writes a LilyPond source (export only)',
      () async {
    final ly = '${tmp.path}/out.ly';
    expect((await run(['convert', samplePath, ly])).exitCode, 0);
    final text = File(ly).readAsStringSync();
    expect(text, contains('\\version'));
    expect(text, contains('\\new Staff'));
  });

  test('render writes an SVG with the clef glyph', () async {
    final out = '${tmp.path}/out.svg';
    final r =
        await run(['render', samplePath, out, '--metadata', metadataPath]);
    expect(r.exitCode, 0);
    final svg = File(out).readAsStringSync();
    expect(svg, contains('<svg'));
    expect(svg, contains(smuflCodepoints['gClef']!));
    expect(svg, contains('@font-face')); // font embedded by default
  });

  test('render writes a paged vector PDF', () async {
    final out = '${tmp.path}/out.pdf';
    final r =
        await run(['render', samplePath, out, '--metadata', metadataPath]);
    expect(r.exitCode, 0, reason: '${r.stderr}');
    expect(r.stdout, contains('1 page'));
    final pdf = latin1.decode(File(out).readAsBytesSync());
    expect(pdf, startsWith('%PDF-'));
    expect(pdf, contains('/MediaBox [0 0 595.28 841.89]')); // A4
    expect(pdf, contains('/FontFile3')); // the music font, embedded

    final letter = '${tmp.path}/letter.pdf';
    final l = await run([
      'render', samplePath, letter, '--metadata', metadataPath, //
      '--paper', 'letter',
    ]);
    expect(l.exitCode, 0);
    expect(latin1.decode(File(letter).readAsBytesSync()),
        contains('/MediaBox [0 0 612.00 792.00]'));
  });

  test('render sets a PDF on the page the MusicXML file states', () async {
    // US Letter at a 1.75 mm staff space: a tenth is 0.175 mm.
    final paged = '${tmp.path}/letter_defaults.musicxml';
    File(paged)
        .writeAsStringSync(File(samplePath).readAsStringSync().replaceFirst(
            '<part-list>',
            '<defaults><scaling><millimeters>7</millimeters>'
                '<tenths>40</tenths></scaling><page-layout>'
                '<page-height>1596.5714</page-height>'
                '<page-width>1233.7143</page-width></page-layout>'
                '</defaults><part-list>'));
    final out = '${tmp.path}/from_file.pdf';
    final r = await run(['render', paged, out, '--metadata', metadataPath]);
    expect(r.exitCode, 0, reason: '${r.stderr}');
    expect(latin1.decode(File(out).readAsBytesSync()),
        contains('/MediaBox [0 0 612.00 792.00]'));

    // --paper still wins.
    final a4 = '${tmp.path}/forced_a4.pdf';
    final f = await run([
      'render', paged, a4, '--metadata', metadataPath, '--paper', 'a4', //
    ]);
    expect(f.exitCode, 0, reason: '${f.stderr}');
    expect(latin1.decode(File(a4).readAsBytesSync()),
        contains('/MediaBox [0 0 595.28 841.89]'));
  });

  test('render --square engraves GABC chant in square notation', () async {
    final gabc = '${tmp.path}/kyrie.gabc';
    File(gabc).writeAsStringSync(
        'name:Kyrie;\n%%\n(c4) KY(f)ri(gh)e(g.) *() e(h)lé(ji)i(h)son.(g.) (::)');
    final svg = '${tmp.path}/kyrie.svg';
    final r = await run(
        ['render', gabc, svg, '--square', '--metadata', metadataPath]);
    expect(r.exitCode, 0, reason: '${r.stderr}');
    final text = File(svg).readAsStringSync();
    expect(text, contains(smuflCodepoints['chantPunctum']!));
    expect(text, contains(smuflCodepoints['chantCclef']!));
    final pdf = '${tmp.path}/kyrie.pdf';
    final p = await run(
        ['render', gabc, pdf, '--square', '--metadata', metadataPath]);
    expect(p.exitCode, 0, reason: '${p.stderr}');
    final bytes = latin1.decode(File(pdf).readAsBytesSync());
    expect(bytes, startsWith('%PDF-'));
    expect(bytes, contains('/FontFile3'));
  });

  test('render --style applies a house style sheet', () async {
    final plain = '${tmp.path}/plain.svg';
    final styled = '${tmp.path}/styled.svg';
    final sheet = '${tmp.path}/wide.json';
    File(sheet).writeAsStringSync('{"base": "spacious", "spacingBase": 3.5}');
    await run(['render', samplePath, plain, '--metadata', metadataPath]);
    final r = await run([
      'render', samplePath, styled, '--metadata', metadataPath, //
      '--style', sheet,
    ]);
    expect(r.exitCode, 0, reason: '${r.stderr}');
    double width(String path) => double.parse(RegExp(r'width="([\d.]+)')
        .firstMatch(File(path).readAsStringSync())![1]!);
    expect(width(styled), greaterThan(width(plain)));

    File(sheet).writeAsStringSync('{"spacingbase": 3}');
    final bad = await run([
      'render', samplePath, styled, '--metadata', metadataPath, //
      '--style', sheet,
    ]);
    expect(bad.exitCode, isNot(0));
    expect(bad.stderr, contains('spacingbase'));
  });

  test('render --mensural engraves MEI in white mensural notation', () async {
    final out = '${tmp.path}/mensural.svg';
    final r = await run([
      'render', '../crisp_notation_core/test/data/mensural_excerpt.mei', out,
      '--mensural', '--metadata', metadataPath, //
    ]);
    expect(r.exitCode, 0, reason: '${r.stderr}');
    expect(File(out).readAsStringSync(),
        contains(smuflCodepoints['mensuralWhiteSemibrevis']!));
  });

  test('render lays out a multi-part MusicXML with every part', () async {
    // A two-part score-partwise document (treble + bass).
    final multiPath = '${tmp.path}/duet.musicxml';
    File(multiPath).writeAsStringSync('''
<?xml version="1.0" encoding="UTF-8"?>
<score-partwise version="4.0">
  <part-list><score-part id="P1"/><score-part id="P2"/></part-list>
  <part id="P1"><measure number="1">
    <attributes><divisions>2</divisions><key><fifths>0</fifths></key>
      <time><beats>4</beats><beat-type>4</beat-type></time>
      <clef><sign>G</sign><line>2</line></clef></attributes>
    <note><pitch><step>C</step><octave>5</octave></pitch><duration>8</duration><type>whole</type></note>
  </measure></part>
  <part id="P2"><measure number="1">
    <attributes><divisions>2</divisions><key><fifths>0</fifths></key>
      <time><beats>4</beats><beat-type>4</beat-type></time>
      <clef><sign>F</sign><line>4</line></clef></attributes>
    <note><pitch><step>C</step><octave>3</octave></pitch><duration>8</duration><type>whole</type></note>
  </measure></part>
</score-partwise>''');
    final out = '${tmp.path}/duet.svg';
    final r = await run(['render', multiPath, out, '--metadata', metadataPath]);
    expect(r.exitCode, 0);
    expect(r.stdout, contains('2 staves'));
    final svg = File(out).readAsStringSync();
    // Both clefs are present — proof it rendered both staves, not just the top.
    expect(svg, contains(smuflCodepoints['gClef']!));
    expect(svg, contains(smuflCodepoints['fClef']!));
    // Two staff groups stacked into one system.
    expect('<g transform'.allMatches(svg).length, greaterThanOrEqualTo(2));
  });

  test('render decodes a UTF-16 LE (BOM) MusicXML instead of crashing',
      () async {
    // Real MusicXML is often exported UTF-16; File.readAsStringSync assumes
    // UTF-8 and would throw. Encode the sample as UTF-16 LE with a BOM.
    final text = File(samplePath).readAsStringSync();
    final bytes = <int>[0xFF, 0xFE];
    for (final unit in text.codeUnits) {
      bytes.add(unit & 0xFF);
      bytes.add((unit >> 8) & 0xFF);
    }
    final u16Path = '${tmp.path}/utf16.musicxml';
    File(u16Path).writeAsBytesSync(bytes);
    final out = '${tmp.path}/utf16.svg';
    final r = await run(['render', u16Path, out, '--metadata', metadataPath]);
    expect(r.exitCode, 0, reason: '${r.stdout}\n${r.stderr}');
    expect(File(out).readAsStringSync(), contains(smuflCodepoints['gClef']!));
  });

  test('render --tab writes a tab SVG', () async {
    final out = '${tmp.path}/tab.svg';
    final r = await run(
        ['render', samplePath, out, '--tab', '--metadata', metadataPath]);
    expect(r.exitCode, 0);
    final svg = File(out).readAsStringSync();
    expect(svg, contains(smuflCodepoints['6stringTabClef']!));
  });

  test('custom tuning survives ASCII tab conversion and SVG rendering',
      () async {
    final tab = '${tmp.path}/custom.tab';
    final xml = '${tmp.path}/custom.musicxml';
    final svg = '${tmp.path}/custom.svg';
    const tuning = 'A4, E4, C#4, G4';
    File(tab).writeAsStringSync('''
A|-----|
E|-----|
C|--0--|
G|4----|
''');
    final converted = await run(['convert', tab, xml, '--tuning', tuning]);
    expect(converted.exitCode, 0, reason: '${converted.stderr}');
    final score = scoreFromMusicXml(File(xml).readAsStringSync());
    final notes =
        score.measures.expand((bar) => bar.elements).whereType<NoteElement>();
    expect(notes.map((note) => note.pitches.single),
        [Pitch.parse('b4'), Pitch.parse('c#4')]);
    expect(score.tabVoicings.map((voicing) => voicing.strings), [
      [3],
      [2],
    ]);

    final rendered = await run([
      'render',
      xml,
      svg,
      '--tab',
      '--tuning',
      tuning,
      '--metadata',
      metadataPath,
    ]);
    expect(rendered.exitCode, 0, reason: '${rendered.stderr}');
    expect(File(svg).readAsStringSync(), contains('>4</text>'));

    final invalid = await run(['render', xml, svg, '--tab', '--tuning', 'A4,']);
    expect(invalid.exitCode, 1);
    expect(invalid.stderr, contains('invalid --tuning'));
  });

  test('render to PNG via the Flutter SDK', () async {
    if (!_hasFlutter()) {
      markTestSkipped('flutter not on PATH');
      return;
    }
    final out = '${tmp.path}/out.png';
    final r = await run(['render', samplePath, out]);
    expect(r.exitCode, 0, reason: '${r.stdout}\n${r.stderr}');
    final bytes = File(out).readAsBytesSync();
    // PNG signature.
    expect(
        bytes.sublist(0, 8), [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]);
  }, timeout: const Timeout(Duration(minutes: 3)));

  test('render to PNG lays out a multi-part input with every part', () async {
    if (!_hasFlutter()) {
      markTestSkipped('flutter not on PATH');
      return;
    }
    final multiPath = '${tmp.path}/duet_png.musicxml';
    File(multiPath).writeAsStringSync('''
<?xml version="1.0" encoding="UTF-8"?>
<score-partwise version="4.0">
  <part-list><score-part id="P1"/><score-part id="P2"/></part-list>
  <part id="P1"><measure number="1">
    <attributes><divisions>2</divisions><key><fifths>0</fifths></key>
      <time><beats>4</beats><beat-type>4</beat-type></time>
      <clef><sign>G</sign><line>2</line></clef></attributes>
    <note><pitch><step>C</step><octave>5</octave></pitch><duration>8</duration><type>whole</type></note>
  </measure></part>
  <part id="P2"><measure number="1">
    <attributes><divisions>2</divisions><key><fifths>0</fifths></key>
      <time><beats>4</beats><beat-type>4</beat-type></time>
      <clef><sign>F</sign><line>4</line></clef></attributes>
    <note><pitch><step>C</step><octave>3</octave></pitch><duration>8</duration><type>whole</type></note>
  </measure></part>
</score-partwise>''');
    final out = '${tmp.path}/duet.png';
    final r = await run(['render', multiPath, out]);
    expect(r.exitCode, 0, reason: '${r.stdout}\n${r.stderr}');
    final bytes = File(out).readAsBytesSync();
    expect(
        bytes.sublist(0, 8), [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]);
    // The PNG IHDR height (bytes 20..24, big-endian) spans two stacked staves —
    // much taller than a single staff would be.
    final height =
        (bytes[20] << 24) | (bytes[21] << 16) | (bytes[22] << 8) | bytes[23];
    expect(height, greaterThan(130));
  }, timeout: const Timeout(Duration(minutes: 3)));

  test('render --no-embed-font omits the font data', () async {
    final out = '${tmp.path}/light.svg';
    final r = await run([
      'render', samplePath, out, //
      '--no-embed-font', '--metadata', metadataPath,
    ]);
    expect(r.exitCode, 0);
    expect(File(out).readAsStringSync(), isNot(contains('@font-face')));
  });

  test('render --text-font embeds a second @font-face and its family',
      () async {
    const fontPath = '/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf';
    if (!File(fontPath).existsSync()) {
      markTestSkipped('no $fontPath on this system');
      return;
    }
    // A lyric syllable, so a <text> element in the text font family is
    // actually emitted (the plain sample score has no text at all).
    final base = Score.simple(notes: 'c4:q d4 e4 f4');
    final lyricXml = '${tmp.path}/lyric.musicxml';
    File(lyricXml).writeAsStringSync(scoreToMusicXml(Score(
      clef: base.clef,
      measures: base.measures,
      lyrics: const [Lyric('e0', 'la')],
    )));

    final out = '${tmp.path}/text_font.svg';
    final r = await run([
      'render', lyricXml, out, //
      '--text-font', fontPath, '--metadata', metadataPath,
    ]);
    expect(r.exitCode, 0, reason: '${r.stdout}\n${r.stderr}');
    final svg = File(out).readAsStringSync();
    // The music font's @font-face (Bravura, embedded by default) plus a
    // second one for the text font, naming DejaVu Sans's own family.
    expect('@font-face'.allMatches(svg).length, 2);
    expect(svg, contains('font-family:"DejaVu Sans"'));
    // The lyric's <text> element uses the embedded family ahead of the
    // default stack.
    expect(svg, contains("font-family=\"'DejaVu Sans',"));
    expect(r.stdout, contains('text font embedded'));

    // --no-embed-font also suppresses the text font's @font-face.
    final noEmbed = '${tmp.path}/text_font_no_embed.svg';
    final r2 = await run([
      'render', lyricXml, noEmbed, //
      '--text-font', fontPath, '--no-embed-font', '--metadata', metadataPath,
    ]);
    expect(r2.exitCode, 0);
    expect(File(noEmbed).readAsStringSync(), isNot(contains('@font-face')));
  });

  test('render --text-font embeds the font in a PDF, text beyond Latin-1',
      () async {
    const fontPath = '/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf';
    if (!File(fontPath).existsSync()) {
      markTestSkipped('no $fontPath on this system');
      return;
    }
    const title = 'Dvořák – Życzenie';
    final base = Score.simple(notes: 'c4:q d4 e4 f4');
    final xml = '${tmp.path}/zyczenie.musicxml';
    File(xml).writeAsStringSync(scoreToMusicXml(Score(
      clef: base.clef,
      measures: base.measures,
      lyrics: const [Lyric('e0', 'Żół'), Lyric('e1', 'ty')],
      metadata: const ScoreMetadata(title: title),
    )));

    final out = '${tmp.path}/zyczenie.pdf';
    final r = await run([
      'render', xml, out, //
      '--text-font', fontPath, '--metadata', metadataPath,
    ]);
    expect(r.exitCode, 0, reason: '${r.stdout}\n${r.stderr}');
    expect(r.stdout, contains('text font embedded'));
    final bytes = File(out).readAsBytesSync();
    final pdf = latin1.decode(bytes);
    expect(
        pdf,
        matches(
            RegExp(r'/Subtype /CIDFontType2 /BaseFont /[A-Z]{6}\+DejaVuSans')));
    expect(pdf, contains('/FontFile2 '));
    expect(pdf, contains('/ToUnicode '));
    expect(pdf, isNot(contains('/Times-Roman')));

    // The title and lyrics as glyph ids of the embedded font, no `?`.
    final metrics = FontMetrics.parse(File(fontPath).readAsBytesSync());
    String gids(String s) => [
          for (final c in s.runes)
            metrics.glyphIdOf(c).toRadixString(16).padLeft(4, '0')
        ].join();
    final page = RegExp(r'<<  /Length (\d+) /Filter /FlateDecode >>\nstream\n')
        .allMatches(pdf)
        .map((m) => latin1.decode(
            zlib.decode(bytes.sublist(m.end, m.end + int.parse(m[1]!)))))
        .singleWhere((s) => s.contains(' Tf '));
    expect(page, contains('<${gids(title)}> Tj'));
    expect(page, contains('<${gids('Żół')}> Tj'));
    expect(page, isNot(contains('?')));

    // Without --text-font the PDF still prints Times, as before.
    final times = '${tmp.path}/zyczenie_times.pdf';
    expect(
        (await run(['render', xml, times, '--metadata', metadataPath]))
            .exitCode,
        0);
    expect(
        latin1.decode(File(times).readAsBytesSync()), contains('/Times-Roman'));
  });

  test('reads an ABC tune and converts it (and round-trips to ABC)', () async {
    final abc = '${tmp.path}/tune.abc';
    File(abc).writeAsStringSync(
        'X:1\nT:Test\nM:4/4\nL:1/8\nK:G\nGABc d2e2|f2 ^f2 g4|\n');
    final info = await run(['info', abc]);
    expect(info.exitCode, 0, reason: '${info.stdout}\n${info.stderr}');
    expect(info.stdout, contains('meter:      4/4'));

    // ABC -> MusicXML.
    final xml = '${tmp.path}/tune.musicxml';
    expect((await run(['convert', abc, xml])).exitCode, 0);
    expect(File(xml).readAsStringSync(), contains('<note>'));

    // ABC -> ABC keeps the pitches (via the score model).
    final out = '${tmp.path}/out.abc';
    expect((await run(['convert', abc, out])).exitCode, 0);
    final text = File(out).readAsStringSync();
    expect(text, contains('K:G'));
    expect(text, contains('G A B c'));
  });

  test('reads a plain-text (.tab) file and converts it', () async {
    final tab = '${tmp.path}/riff.tab';
    File(tab).writeAsStringSync('''
e|-------------|
B|-------------|
G|-0-2-2h4-----|
D|---------3-2-|
A|-------------|
E|-------------|
''');
    final info = await run(['info', tab]);
    expect(info.exitCode, 0, reason: '${info.stdout}\n${info.stderr}');
    expect(info.stdout, contains('meter:      unmetered'));
    // Convert the imported tab to MIDI.
    final mid = '${tmp.path}/riff.mid';
    final r = await run(['convert', tab, mid]);
    expect(r.exitCode, 0);
    expect(File(mid).readAsBytesSync().sublist(0, 4), [0x4D, 0x54, 0x68, 0x64]);
  });

  test('round-trips MusicXML -> .gp -> MusicXML with real files', () async {
    // A guitar-range melody so every note frets on standard tuning.
    final src = '${tmp.path}/song.musicxml';
    File(src).writeAsStringSync(scoreToMusicXml(Score.simple(
      timeSignature: TimeSignature.fourFour,
      notes: 'e3:q g3 b3 e4 | c4:q e4 g4 c5',
    )));
    final gp = '${tmp.path}/song.gp';
    final back = '${tmp.path}/from_gp.musicxml';
    expect((await run(['convert', src, gp])).exitCode, 0);
    // The .gp is a real ZIP archive.
    expect(File(gp).readAsBytesSync().sublist(0, 2), [0x50, 0x4B]); // "PK"
    expect((await run(['convert', gp, back])).exitCode, 0);

    List<String> pitches(String path) =>
        scoreFromMusicXml(File(path).readAsStringSync())
            .measures
            .expand((m) => m.elements)
            .whereType<NoteElement>()
            .expand((n) => n.pitches)
            .map((p) => p.toString())
            .toList();
    expect(pitches(back), pitches(src)); // transparent for pitches
  });

  test('reads a raw .gpif and reports it', () async {
    final gpif = '${tmp.path}/x.gpif';
    File(gpif).writeAsStringSync(scoreToGpif(Score.simple(
      timeSignature: TimeSignature.fourFour,
      notes: 'e3:q g3 b3 e4',
    )));
    final r = await run(['info', gpif]);
    expect(r.exitCode, 0, reason: '${r.stdout}\n${r.stderr}');
    expect(r.stdout, contains('elements:   4'));
  });

  // Live regressions for the GitHub issues / PR fixed in core — each runs
  // the real binary over a hand-written, third-party-shaped MusicXML file
  // (not our own writer's output), the way CometBeat users feed it files.
  group('issue regressions (live)', () {
    String partwise(String measures, {String attrs = ''}) =>
        '<?xml version="1.0" encoding="UTF-8"?>\n'
        '<score-partwise version="4.0"><part-list><score-part id="P1">'
        '<part-name>Music</part-name></score-part></part-list><part id="P1">'
        '$measures</part></score-partwise>';
    const attributes = '<attributes><divisions>2</divisions><key><fifths>-3'
        '</fifths></key><time><beats>3</beats><beat-type>4</beat-type></time>'
        '<clef><sign>G</sign><line>2</line></clef></attributes>';
    String note(String step, int octave, int dur, String type,
            {int alter = 0,
            bool dot = false,
            int voice = 1,
            String stem = 'up',
            String notations = '',
            bool chord = false}) =>
        '<note>${chord ? '<chord/>' : ''}<pitch><step>$step</step>'
        '${alter != 0 ? '<alter>$alter</alter>' : ''}<octave>$octave</octave>'
        '</pitch><duration>$dur</duration>'
        '${notations.contains('tied type="start"') ? '<tie type="start"/>' : ''}'
        '${notations.contains('tied type="stop"') ? '<tie type="stop"/>' : ''}'
        '<voice>$voice</voice><type>$type</type>${dot ? '<dot/>' : ''}'
        '<stem>$stem</stem>'
        '${notations.isEmpty ? '' : '<notations>$notations</notations>'}'
        '</note>';

    /// Every `<path d="M x y C …">` curve as its four (x, y) points.
    List<List<(double, double)>> curvesIn(String svg) => [
          for (final m in RegExp(r'<path d="M ([^"]+)"').allMatches(svg))
            () {
              final n = m
                  .group(1)!
                  .replaceAll('C', ' ')
                  .split(RegExp(r'\s+'))
                  .where((t) => t.isNotEmpty)
                  .map(double.parse)
                  .toList();
              return [
                for (var i = 0; i + 1 < n.length; i += 2) (n[i], n[i + 1])
              ];
            }(),
        ];

    /// The y of the staff lines (long horizontal `<line>`s), top to bottom.
    List<double> staffLinesIn(String svg) {
      final ys = <double>{};
      for (final m in RegExp(r'<line x1="([-\d.]+)" y1="([-\d.]+)" '
              r'x2="([-\d.]+)" y2="([-\d.]+)"')
          .allMatches(svg)) {
        final x1 = double.parse(m.group(1)!), x2 = double.parse(m.group(3)!);
        final y1 = double.parse(m.group(2)!), y2 = double.parse(m.group(4)!);
        if (y1 == y2 && (x2 - x1).abs() > 8) ys.add(y1);
      }
      return ys.toList()..sort();
    }

    Future<String> renderSvg(String name, String xml) async {
      final input = '${tmp.path}/$name.musicxml';
      final out = '${tmp.path}/$name.svg';
      File(input).writeAsStringSync(xml);
      final r = await run(['render', input, out, '--metadata', metadataPath]);
      expect(r.exitCode, 0, reason: '${r.stdout}\n${r.stderr}');
      return File(out).readAsStringSync();
    }

    test('#1 timeline repeats a section closed by a lone backward repeat',
        () async {
      final input = '${tmp.path}/lone_repeat.musicxml';
      File(input).writeAsStringSync(partwise(
          '<measure number="1">$attributes${note('C', 5, 6, 'half', dot: true)}'
          '</measure>'
          '<measure number="2">${note('D', 5, 6, 'half', dot: true)}'
          '<barline location="right"><bar-style>light-heavy</bar-style>'
          '<repeat direction="backward"/></barline></measure>'
          '<measure number="3">${note('E', 5, 6, 'half', dot: true, alter: -1)}'
          '</measure>'));
      final r = await run(['timeline', input]);
      expect(r.exitCode, 0, reason: '${r.stderr}');
      final measures = (r.stdout as String)
          .trim()
          .split('\n')
          .skip(1)
          .map((line) => line.split('\t')[4])
          .toList();
      expect(measures, ['m0', 'm1', 'm0', 'm1', 'm2']);
      // --no-expand keeps document order.
      final flat = await run(['timeline', input, '--no-expand']);
      expect((flat.stdout as String).trim().split('\n'), hasLength(4));
    });

    test('#4 split <direction-type>s keep both the tempo text and metronome',
        () async {
      // Order B from the issue: metronome block first, words second.
      final input = '${tmp.path}/split_direction.musicxml';
      final out = '${tmp.path}/split_direction_out.musicxml';
      File(input).writeAsStringSync(partwise('<measure number="1">'
          '$attributes<direction placement="above">'
          '<direction-type><metronome><beat-unit>eighth</beat-unit>'
          '<per-minute>63</per-minute></metronome></direction-type>'
          '<direction-type><words font-weight="bold">Adagio</words>'
          '</direction-type><sound tempo="31.5"/></direction>'
          '${note('C', 5, 6, 'half', dot: true)}</measure>'));
      final r = await run(['convert', input, out]);
      expect(r.exitCode, 0, reason: '${r.stdout}\n${r.stderr}');
      final back = scoreFromMusicXml(File(out).readAsStringSync());
      expect(back.annotations.map((a) => a.text), ['Adagio']);
      expect(back.tempo, const Tempo(63, beatUnit: DurationBase.eighth));
    });

    test(
        '#2 the reported bar: the upper-voice slur renders above the staff '
        'side of its voice, not under the lower voice', () async {
      // Voice 1: B♭4 half (slur start) → A♭4 quarter (slur stop), stems up;
      // voice 2: F4 dotted half, stem down — the bar from the screenshot.
      final svg = await renderSvg(
          'issue2_slur',
          partwise('<measure number="1">$attributes'
              '${note('B', 4, 4, 'half', alter: -1, notations: '<slur type="start" number="1"/>')}'
              '${note('A', 4, 2, 'quarter', alter: -1, notations: '<slur type="stop" number="1"/>')}'
              '<backup><duration>6</duration></backup>'
              '${note('F', 4, 6, 'half', dot: true, voice: 2, stem: 'down')}'
              '</measure>'));
      final lines = staffLinesIn(svg);
      expect(lines, hasLength(5));
      final slur = curvesIn(svg).single;
      // Every point of the slur sits above the middle line; the bug drew it
      // ~4 staff spaces BELOW the bottom line.
      for (final (_, y) in slur) {
        expect(y, lessThan(lines[2]), reason: 'slur point at y=$y');
      }
    });

    test('#2 a tied double stop: the upper tie curves up, the lower down',
        () async {
      final tieStart = '<tied type="start"/>', tieStop = '<tied type="stop"/>';
      final svg = await renderSvg(
          'issue2_double_stop',
          partwise('<measure number="1">$attributes'
              '${note('F', 4, 4, 'half', notations: tieStart)}'
              '${note('B', 4, 4, 'half', alter: -1, chord: true, notations: tieStart)}'
              '${note('F', 4, 2, 'quarter', notations: tieStop)}'
              '${note('B', 4, 2, 'quarter', alter: -1, chord: true, notations: tieStop)}'
              '</measure>'));
      final ties = curvesIn(svg)..sort((a, b) => a[0].$2.compareTo(b[0].$2));
      expect(ties, hasLength(2));
      bool bulgesUp(List<(double, double)> c) => c[1].$2 < c[0].$2;
      expect(bulgesUp(ties.first), isTrue, reason: 'B♭4 tie above');
      expect(bulgesUp(ties.last), isFalse, reason: 'F4 tie below');
    });

    test('#3 a rendered beam covers the outer edges of its outer stems',
        () async {
      // Two beamed eighths, then a half rest.
      String beamed(String note, String kind) =>
          note.replaceFirst('<stem>', '<beam number="1">$kind</beam><stem>');
      final svg = await renderSvg(
          'pr3_beams',
          partwise('<measure number="1">$attributes'
              '${beamed(note('C', 5, 1, 'eighth'), 'begin')}'
              '${beamed(note('D', 5, 1, 'eighth'), 'end')}'
              '<note><rest/><duration>4</duration><voice>1</voice>'
              '<type>half</type></note></measure>'));
      final beam = RegExp(r'<polygon points="([-\d.]+),[-\d.]+ ([-\d.]+),')
          .firstMatch(svg)!;
      final beamLeft = double.parse(beam.group(1)!);
      final beamRight = double.parse(beam.group(2)!);
      final stems = [
        for (final m in RegExp(r'<line x1="([-\d.]+)" y1="([-\d.]+)" '
                r'x2="([-\d.]+)" y2="([-\d.]+)" stroke-width="([-\d.]+)"')
            .allMatches(svg))
          // Vertical lines under the beam: its stems (not barlines).
          if (m.group(1) == m.group(3) &&
              (double.parse(m.group(1)!) - (beamLeft + beamRight) / 2).abs() <
                  (beamRight - beamLeft) / 2 + 0.5)
            (double.parse(m.group(1)!), double.parse(m.group(5)!)),
      ]..sort((a, b) => a.$1.compareTo(b.$1));
      expect(stems, hasLength(2));
      final (firstX, width) = stems.first;
      final (lastX, _) = stems.last;
      expect(beamLeft, closeTo(firstX - width / 2, 1e-3));
      expect(beamRight, closeTo(lastX + width / 2, 1e-3));
    });
  });

  test('a missing input file fails with a clear error', () async {
    final r = await run(['info', '${tmp.path}/nope.musicxml']);
    expect(r.exitCode, 1);
    expect(r.stderr, contains('no such file'));
  });

  test('an unknown command shows usage and exits 64', () async {
    final r = await run(['frobnicate']);
    expect(r.exitCode, 64);
    expect(r.stderr, contains('Usage:'));
  });

  test('no arguments prints usage', () async {
    final r = await run([]);
    expect(r.exitCode, 64);
    expect(r.stdout, contains('music notation CLI'));
  });
}
