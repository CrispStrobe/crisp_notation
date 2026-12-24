/// `crisp_notation` command-line tool.
///
/// ```
/// info      <in>                     parse and summarize a score
/// timeline  <in> [--bpm N | --score-tempo] [--no-expand]
/// convert   <in> <out> [--single]    convert a score or its parts
/// render    <in> <out.svg|png|pdf> [--tab] [--tuning <preset|pitches>]
///                                    [--staff-space N] [--metadata P]
///                                    [--no-embed-font]
/// ```
///
/// Formats are inferred from file extensions (`.xml`/`.musicxml`, `.mid`/
/// `.midi`, `.svg`, `.png`, `.pdf`) and can be overridden with `--from` / `--to`.
/// SVG rendering is pure Dart; PNG rendering delegates to the Flutter SDK
/// (`flutter test tool/render_png.dart` in the `crisp_notation` package), which the
/// tool locates and runs automatically.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crisp_notation_cli/score_files.dart';
import 'package:crisp_notation_cli/src/crispembed_omr.dart';
import 'package:crisp_notation_cli/src/embedded_metadata_decoder.dart';
import 'package:crisp_notation_core/crisp_notation_core.dart';

const _usage = '''
crisp_notation — music notation CLI

Usage: crisp_notation <command> [arguments]

Commands:
  teach     <in> <out.musicxml> --instrument cello|violin|viola|bass
            [--part N] [--voice N] [--fill-rests] [--keep-fingering]
            [--auto-key | --key D | --shift N]
            [--max-position 1|2] [--max-finger 0..4] [--neutral-open] [--stats]
            [--note-names] [--bowings] [--roman-strings] [--replace-string-labels]
  info      <in>                       Summarize a score (clef, meter, sizes)
  timeline  <in> [--bpm N] [--no-expand]
                                       Print the playback timeline
  convert   <in> <out> [--single]      Convert files, keeping parts where supported
  render    <in> <out.(svg|png|pdf)> [options]
                                       Render a score (SVG pure-Dart; PNG via
                                       the Flutter SDK)
  omr       <image> <out.(musicxml|mxl|krn|svg|png)> --model <gguf> [options]
                                       Recognize a staff image via CrispEmbed —
                                       Sheet Music Transformer (grand staff),
                                       Polyphonic-TrOMR (single staff) or Flova
                                       (handwritten), engine auto-detected
                                       (needs libcrispembed)

omr options:
  --model <gguf|name>                  OMR GGUF path, or a name that
                                       auto-downloads from Hugging Face
                                       (smt-grandstaff / tromr / flova); or set
                                       CRISP_NOTATION_OMR_MODEL
  --lib <path>                         libcrispembed shared library (or set
                                       CRISPEMBED_LIB)
  --threads <n>                        Inference threads (default: auto)
  --single                             Import the first spine only (single staff)
  --page                               Full-page scan: split into staff systems
                                       and recognize each, concatenated

Common:
  --from <musicxml|mxl|mei|kern|midi|abc|ly|gabc|asciitab|mscx|mscz|gp|gpx|gp5|gp4|gp3|gpif>
                                       Force the input format (.mxl = zipped
                                       MusicXML; .mei = MEI; .krn = Humdrum
                                       kern; .abc = ABC; .ly = LilyPond;
                                       .gabc = GABC (Gregorio
                                       chant); .tab/.crd/.txt are
                                       plain-text tab; .mscx/.mscz = MuseScore
                                       XML / zip; .gp = v7/8, .gpx = v6,
                                       .gp5/.gp4/.gp3 = binary tab)
  --to   <musicxml|mxl|mei|kern|ly|midi|abc|gabc|brl|mscx|mscz|gp|gpif>
                                       (.ly = LilyPond; .brl = braille music,
                                       export only)
                                       Force the convert output format

render options:
  --tab                                Render as guitar/bass tablature
  --tuning <preset|pitches>           std (default), dropD, bass, or open pitches
                                      (comma-separated, top tab line first)
  --track <n>                          Select a zero-based Guitar Pro or MIDI track
  --infer-rhythm                       Guess note durations from tab spacing
                                       (plain-text tab input)
  --staff-space <px>                   Pixels per staff space (default 12)
  --metadata <path>                    SMuFL font metadata JSON
  --text-font <path.ttf|.otf>          Measure lyrics/markings in this font
                                       and embed it in the SVG or PDF (a PDF
                                       without it prints Times, Latin-1 only)
  --no-embed-font                      Do not embed the engraving font, or
                                       (with --text-font) the text font, in
                                       an SVG (a PDF always embeds both)
  --style <sheet.json>                 House style: settings over a preset
                                       (base: default|engraved|spacious)
  --square                             Engrave a .gabc chant in square
                                       (Gregorian) notation
  --mensural                           Engrave a .mei voice in white
                                       mensural notation
  --paper <a4|letter>                  PDF paper size (default: the file's
                                       own page, else a4)
  --landscape                          PDF in Querformat (swaps paper width
                                       and height)
  --staff-pt <n>                       PDF points per staff space (default:
                                       the file's own staff size, else 5)
  --font <path>                        Music font to use for rendering
                                       (default: Bravura from the CLI bundle)
  --width <spaces>                     Max system width in staff spaces for
                                       multi-part scores (default 120)
  --text-font auto                     Find a local Unicode text font
  --teaching                           Larger print, strict breaks, compact gaps
  --respect-breaks                     Force every imported system break
  --pages                              Single-staff SVG with paper margins
  --system-gap <spaces>                Natural gap between systems
  --justify-last                       Stretch the final system to the right
                                       margin too, so all lines are equal
  --no-system-context                  Omit multi-staff instrument labels and
                                       line-start bar numbers
  --no-title                           Omit imported title/composer page text
  --hide-empty                         Drop empty staves per system (multi-part)
  --single                             Use the first staff or merge MIDI tracks

timeline options:
  --bpm <n>                            Quarter-note tempo for seconds (default 120)
  --no-expand                          Keep document order (no repeats/jumps)
  --score-tempo                        Apply tempo changes throughout the score
''';

Future<void> main(List<String> argv) async {
  exitCode = await _run(argv);
}

Future<int> _run(List<String> argv) async {
  if (argv.isEmpty || argv.first == '-h' || argv.first == '--help') {
    stdout.writeln(_usage);
    return argv.isEmpty ? 64 : 0;
  }
  final command = argv.first;
  final rest = argv.sublist(1);
  try {
    switch (command) {
      case 'teach':
        return _teach(rest);
      case 'info':
        return _info(rest);
      case 'timeline':
        return _timeline(rest);
      case 'convert':
        return _convert(rest);
      case 'render':
        return _render(rest);
      case 'omr':
        return await _omr(rest);
      default:
        stderr.writeln('Unknown command: $command\n');
        stderr.writeln(_usage);
        return 64;
    }
  } on _CliError catch (e) {
    stderr.writeln('error: ${e.message}');
    return 1;
  } on FormatException catch (e) {
    stderr.writeln('error: ${e.message}');
    return 1;
  }
}

/// Flags that never take a value (so they don't swallow a following argument).
const _booleanFlags = {
  'auto-key',
  'neutral-open',
  'stats',
  'fill-rests',
  'keep-fingering',
  'note-names',
  'bowings',
  'roman-strings',
  'replace-string-labels',
  'teaching',
  'pages',
  'respect-breaks',
  'hide-empty',
  'tab',
  'no-embed-font',
  'no-expand',
  'score-tempo',
  'square',
  'mensural',
  'infer-rhythm',
  'single',
  'page',
  'no-system-context',
  'no-title',
  'justify-last',
  'landscape',
};

int _teach(List<String> args) {
  final (files, options) = _parse(args);
  if (files.length != 2 ||
      !['musicxml', 'xml'].contains(files.last.split('.').last.toLowerCase())) {
    throw _CliError('teach needs input and output.musicxml');
  }
  final instruments = BowedTeachingInstrument.values
      .where((v) => v.name == options['instrument']);
  if (instruments.isEmpty) {
    throw _CliError('choose --instrument violin, viola, cello or bass');
  }
  final pos = int.tryParse(options['max-position'] ?? '1');
  if (pos == null || pos < 1 || pos > 2) {
    throw _CliError('--max-position must be 1 or 2');
  }
  final doc = loadScoreDocument(files.first, options);
  int? number(String name) {
    if (!options.containsKey(name)) return null;
    return int.tryParse(options[name]!) ??
        (throw _CliError('--$name requires an integer'));
  }

  final part = number('part'), voice = number('voice');
  if (part != null && (part < 1 || part > (doc?.parts.length ?? 1))) {
    throw _CliError('invalid --part index (one-based)');
  }
  if (voice != null && (voice < 1 || voice > 4)) {
    throw _CliError('--voice must be 1 to 4');
  }
  if (doc != null &&
      doc.parts.length != 1 &&
      part == null &&
      !options.containsKey('single')) {
    throw _CliError('select a staff with --part N');
  }
  final staff =
      doc?.parts[(part ?? 1) - 1] ?? loadScoreFile(files.first, options);
  if (voice == null && options.containsKey('fill-rests')) {
    throw _CliError('--fill-rests requires --voice');
  }
  final input = voice == null
      ? staff
      : teachingVoice(staff, voice,
          fillRests: options.containsKey('fill-rests'));
  const keys = [
    'Cb',
    'Gb',
    'Db',
    'Ab',
    'Eb',
    'Bb',
    'F',
    'C',
    'G',
    'D',
    'A',
    'E',
    'B',
    'F#',
    'C#'
  ];
  final key = options['key'];
  if (key != null && !keys.contains(key)) {
    throw _CliError('--key expects a major signature name such as D, Bb or F#');
  }
  final maxFinger = number('max-finger') ?? 4;
  if (maxFinger < 0 || maxFinger > 4) {
    throw _CliError('--max-finger must be 0 to 4');
  }
  final result = teachingEdition(input, instruments.single,
      transpose: options.containsKey('auto-key'),
      semitones: number('shift'),
      targetKey: key == null ? null : KeySignature(keys.indexOf(key) - 7),
      maxPosition: pos,
      maxFinger: maxFinger,
      preferOpen: !options.containsKey('neutral-open'),
      keepFingering: options.containsKey('keep-fingering'),
      noteNames: options.containsKey('note-names'),
      bowings: options.containsKey('bowings'),
      replaceStringLabels: options.containsKey('replace-string-labels'),
      romanStrings: options.containsKey('roman-strings'));
  if (result == null) {
    throw _CliError('no playable fingering under these constraints');
  }
  final output = MultiPartScore([result.score],
      systemBreaks: doc?.systemBreaks ?? const {},
      pageBreaks: doc?.pageBreaks ?? const {});
  File(files.last).writeAsStringSync(
      multiPartToMusicXml(output, partNames: [instruments.single.name]));
  stdout.writeln('Shift: ${result.shift} semitones, cost: ${result.cost}');
  if (options.containsKey('stats')) {
    final stats = teachingStats(result);
    final signature = result.score.keySignature;
    if (signature.isStandard) {
      stdout.writeln(
          'Key signature: ${keys[signature.fifths + 7]} major equivalent');
    }
    stdout.writeln(
        'Strings used: ${stats.stringsUsed}, crossings: ${stats.crossings}');
    stdout.writeln(
        'Attacks (open, 1, 2, 3, 4): ${stats.attacksByFinger.join(', ')}');
  }
  return 0;
}

double _gap(Map<String, String> options) {
  final value = double.tryParse(options['system-gap'] ?? '8');
  if (value == null || !value.isFinite || value < 0) {
    throw _CliError('--system-gap must be finite and nonnegative');
  }
  return value;
}

int _info(List<String> args) {
  final (positional, options) = _parse(args);
  if (positional.isEmpty) throw _CliError('info needs an input file');
  final score = loadScoreFile(positional.first, options);
  final timeline = playbackTimeline(score);
  final elements = score.measures.fold<int>(0, (n, m) => n + m.elements.length);
  stdout.writeln('file:       ${positional.first}');
  final format = options['from'] ?? scoreFileFormat(positional.first);
  if (format == 'gp' || format == 'gpx' || format == 'gpif') {
    final gpif = switch (format) {
      'gp' => readGpifFromGp(File(positional.first).readAsBytesSync()),
      'gpx' => readGpifFromGpx(File(positional.first).readAsBytesSync()),
      _ => File(positional.first).readAsStringSync(),
    };
    final names = gpifTrackNames(gpif);
    stdout.writeln('tracks:     ${names.length} '
        '(${names.join(', ')})  [--track N to pick]');
  }
  if (format == 'midi') {
    final names = midiTrackNames(File(positional.first).readAsBytesSync());
    stdout.writeln('tracks:     ${names.length} '
        '(${names.join(', ')})  [--track N to pick]');
  }
  stdout.writeln('clef:       ${score.clef.name}');
  stdout.writeln('key:        ${score.keySignature.fifths} fifths');
  stdout.writeln('meter:      ${score.timeSignature ?? 'unmetered'}');
  stdout.writeln('measures:   ${score.measures.length}');
  stdout.writeln('elements:   $elements');
  stdout.writeln('timeline:   ${timeline.length} events (repeats expanded)');
  return 0;
}

int _timeline(List<String> args) {
  final (positional, options) = _parse(args);
  if (positional.isEmpty) throw _CliError('timeline needs an input file');
  final score = loadScoreFile(positional.first, options);
  final bpm = double.tryParse(options['bpm'] ?? '120');
  if (bpm == null || !bpm.isFinite || bpm <= 0) {
    throw _CliError('--bpm must be a positive number');
  }
  final expand = !options.containsKey('no-expand');
  if (options.containsKey('score-tempo') && options.containsKey('bpm')) {
    throw _CliError('use either --score-tempo or --bpm');
  }
  final (:timeline, :tempoMap) = options.containsKey('score-tempo')
      ? playbackSchedule(score, expandRepeats: expand)
      : (
          timeline: playbackTimeline(score, expandRepeats: expand),
          tempoMap: TempoMap.constant(bpm)
        );
  stdout.writeln('# id\tstart\tdur\tseconds\tmeasure rest');
  for (final n in timeline) {
    final secs = tempoMap.secondsAt(n.start).toStringAsFixed(3);
    stdout.writeln('${n.elementId}\t${n.start}\t${n.duration}\t$secs\t'
        'm${n.measureIndex}${n.isRest ? '\trest' : ''}');
  }
  return 0;
}

Future<int> _omr(List<String> args) async {
  final (positional, options) = _parse(args);
  if (positional.length < 2) throw _CliError('omr needs <image> <out>');
  final imagePath = positional[0];
  final outPath = positional[1];
  final model =
      options['model'] ?? Platform.environment['CRISP_NOTATION_OMR_MODEL'];
  if (model == null || model.isEmpty) {
    throw _CliError(
        'omr needs --model <gguf-or-name> (or CRISP_NOTATION_OMR_MODEL); '
        'a known name (${omrModelRegistry.keys.toSet().join('/')}) '
        'auto-downloads');
  }
  final outFormat = options['to'] ?? scoreFileFormat(outPath);
  final threads = int.tryParse(options['threads'] ?? '') ?? 0;

  // Each recognized staff system's token string (one, unless `--page` splits a
  // full-page scan into per-system crops).
  final systems = <String>[];
  try {
    // A path is used as-is; a known name is fetched from Hugging Face + cached.
    final modelPath = await resolveOmrModel(model, onStatus: stderr.writeln);
    final engine = CrispEmbedOmrEngine.load(modelPath,
        libraryPath: options['lib'], threads: threads);
    try {
      if (options.containsKey('page')) {
        final crops = segmentStaffSystems(decodeImageFile(imagePath));
        stderr.writeln('omr: ${crops.length} staff system(s) detected');
        for (final crop in crops) {
          systems.add(engine.recognizeSync(omrImageOf(crop)));
        }
      } else {
        systems.add(engine.recognizeSync(decodeOmrImage(imagePath)));
      }
    } finally {
      engine.dispose();
    }
  } on OmrEngineException catch (e) {
    throw _CliError(e.message);
  }

  // The engine's output dialect is auto-detected (SMT → bekern grand staff,
  // TrOMR → semantic, Flova → LilyPond notes); per-system results concatenate.
  Score? score;
  GrandStaff? grand;
  String kern;
  String summary;
  final n = systems.length;
  final sys = n == 1 ? '' : ', $n systems';
  final dialect = omrDialectOf(systems.first);
  if (dialect == OmrDialect.lilyNotes) {
    score = _concatScores(systems.map(scoreFromLilyNotes));
    kern = scoreToKern(score);
    final notes = score.measures
        .expand((Measure m) => m.elements)
        .whereType<NoteElement>()
        .length;
    summary = 'Flova/handwritten$sys, $notes notes';
  } else if (dialect == OmrDialect.semantic) {
    score = _concatScores(systems.map(scoreFromSemantic));
    kern = scoreToKern(score);
    summary = 'TrOMR$sys, ${score.measures.length} measures';
  } else if (options.containsKey('single')) {
    score = _concatScores(systems.map(bekernToScore));
    kern = scoreToKern(score);
    summary = 'single staff$sys, ${score.measures.length} measures';
  } else {
    grand = _concatGrandStaffs(systems.map(bekernToGrandStaff));
    kern = systems.map(bekernToKern).join('\n');
    summary = 'grand staff$sys, upper ${grand.upper.measures.length} / '
        'lower ${grand.lower.measures.length} measures';
  }
  String musicXml() =>
      score != null ? scoreToMusicXml(score) : grandStaffToMusicXml(grand!);

  switch (outFormat) {
    case 'musicxml':
      File(outPath).writeAsStringSync(musicXml());
    case 'mxl':
      File(outPath).writeAsBytesSync(writeMusicXmlToMxl(musicXml()));
    case 'kern':
      File(outPath).writeAsStringSync(kern);
    case 'svg':
      File(outPath)
          .writeAsStringSync(subsetSvgFonts(_omrSvg(score, grand, options)));
    case 'png':
      // Rasterize via Flutter: write the recognized score to a temp MusicXML
      // and delegate to the PNG harness (a grand staff for SMT).
      final temp = Directory.systemTemp.createTempSync('omr');
      try {
        final tmp = File('${temp.path}/score.musicxml')
          ..writeAsStringSync(musicXml());
        _renderPng(tmp.path, outPath, {...options, 'from': 'musicxml'},
            grand: score == null);
      } finally {
        temp.deleteSync(recursive: true);
      }
    default:
      throw _CliError(
          'omr can write musicxml, mxl, kern, svg or png (got "$outFormat")');
  }
  stderr.writeln('omr: $summary -> $outPath');
  return 0;
}

/// Concatenates per-system OMR [scores] into one — the first system's clef,
/// key and meter, then every system's measures in order. A single score is
/// returned unchanged (keeping its slurs/tempo/etc.).
Score _concatScores(Iterable<Score> scores) {
  final list = scores.toList();
  if (list.length == 1) return list.first;
  final first = list.first;
  return Score(
    clef: first.clef,
    keySignature: first.keySignature,
    timeSignature: first.timeSignature,
    measures: [for (final s in list) ...s.measures],
  );
}

/// Concatenates per-system grand [staves] into one (upper/lower measures
/// appended in order, keeping equal counts). A single grand staff is unchanged.
GrandStaff _concatGrandStaffs(Iterable<GrandStaff> staves) {
  final list = staves.toList();
  if (list.length == 1) return list.first;
  Score joined(Score first, List<Score> all) => Score(
        clef: first.clef,
        keySignature: first.keySignature,
        timeSignature: first.timeSignature,
        measures: [for (final s in all) ...s.measures],
      );
  return GrandStaff(
    upper: joined(list.first.upper, [for (final g in list) g.upper]),
    lower: joined(list.first.lower, [for (final g in list) g.lower]),
  );
}

/// Lays out and renders an OMR result to SVG — a [Score] (TrOMR / `--single`)
/// or a [GrandStaff] (SMT). If the recognized grand staff's staves disagree on
/// measure count (a recognition slip), falls back to rendering the upper staff.
String _omrSvg(Score? score, GrandStaff? grand, Map<String, String> options) {
  final staffSpace = double.tryParse(options['staff-space'] ?? '12') ?? 12;
  final (metadata, metadataFile) = _resolveMetadata(options);
  final settings = _settings(options, metadata);
  final fontUri = _musicFontUri(options, metadataFile);
  if (score != null) {
    final layout = const LayoutEngine().layout(score, settings);
    return scoreToSvg(layout, staffSpace: staffSpace, fontFaceDataUri: fontUri);
  }
  try {
    final layout = layoutGrandStaff(grand!, settings);
    return grandStaffToSvg(layout,
        staffSpace: staffSpace, fontFaceDataUri: fontUri);
  } on ArgumentError {
    stderr.writeln('omr: staves disagree on measure count; '
        'rendering the upper staff only');
    final layout = const LayoutEngine().layout(grand!.upper, settings);
    return scoreToSvg(layout, staffSpace: staffSpace, fontFaceDataUri: fontUri);
  }
}

int _convert(List<String> args) {
  final (positional, options) = _parse(args);
  if (positional.length < 2) {
    throw _CliError('convert needs <in> <out>');
  }
  final inPath = positional[0];
  final outPath = positional[1];
  final outFormat = options['to'] ?? scoreFileFormat(outPath);
  final useConcertPitch = switch (outFormat) {
    'mei' ||
    'mscx' ||
    'mscz' ||
    'kern' ||
    'midi' ||
    'abc' ||
    'gp' ||
    'gpif' =>
      true,
    _ => false,
  };
  final imported = options.containsKey('single') || options.containsKey('track')
      ? null
      : loadScoreDocument(inPath, options);
  // These writers cannot preserve a written-to-sounding pitch offset.
  final document = useConcertPitch ? imported?.atConcertPitch() : imported;
  final keepPrintBreaks = (outFormat == 'musicxml' || outFormat == 'mxl') &&
      document != null &&
      (document.systemBreaks.isNotEmpty || document.pageBreaks.isNotEmpty);
  if (document != null && (document.parts.length > 1 || keepPrintBreaks)) {
    switch (outFormat) {
      case 'musicxml':
        File(outPath).writeAsStringSync(multiPartToMusicXml(document));
      case 'mxl':
        File(outPath).writeAsBytesSync(
            writeMusicXmlToMxl(multiPartToMusicXml(document)));
      case 'mei':
        File(outPath).writeAsStringSync(multiPartToMei(document));
      case 'kern':
        File(outPath).writeAsStringSync(multiPartToKern(document));
      case 'ly':
        File(outPath).writeAsStringSync(multiPartToLilyPond(document));
      case 'abc':
        File(outPath).writeAsStringSync(multiPartScoreToAbc(document));
      case 'midi':
        File(outPath).writeAsBytesSync(multiPartScoreToMidi(document));
      case 'brl':
        File(outPath).writeAsStringSync(multiPartToBraille(document));
      case 'gabc':
        // Chant is one melody: the first part.
        File(outPath).writeAsStringSync(scoreToGabc(document.parts.first));
      case 'mscx':
        File(outPath).writeAsStringSync(multiPartToMscx(document));
      case 'mscz':
        File(outPath)
            .writeAsBytesSync(writeMsczFromMscx(multiPartToMscx(document)));
      case 'gp':
      case 'gpif':
        final gpif = multiPartToGpif(document,
            tunings: List.filled(
                document.parts.length, scoreFileTuning(options['tuning'])));
        if (outFormat == 'gp') {
          File(outPath).writeAsBytesSync(writeGpFromGpif(gpif));
        } else {
          File(outPath).writeAsStringSync(gpif);
        }
      default:
        throw _CliError('cannot write all parts as "$outFormat". Use --single '
            'to export one score or choose a multipart output format');
    }
    stdout.writeln(
        'wrote $outPath ($outFormat, ${document.parts.length} staves)');
    return 0;
  }
  final staff = loadScoreFile(inPath, options);
  final score = useConcertPitch ? staff.atConcertPitch() : staff;
  switch (outFormat) {
    case 'musicxml':
      File(outPath).writeAsStringSync(scoreToMusicXml(score));
    case 'mxl':
      File(outPath)
          .writeAsBytesSync(writeMusicXmlToMxl(scoreToMusicXml(score)));
    case 'mei':
      File(outPath).writeAsStringSync(scoreToMei(score));
    case 'kern':
      File(outPath).writeAsStringSync(scoreToKern(score));
    case 'ly':
      File(outPath).writeAsStringSync(scoreToLilyPond(score));
    case 'midi':
      File(outPath).writeAsBytesSync(scoreToMidi(score));
    case 'abc':
      File(outPath).writeAsStringSync(scoreToAbc(score));
    case 'brl':
      File(outPath).writeAsStringSync(scoreToBraille(score));
    case 'gabc':
      File(outPath).writeAsStringSync(scoreToGabc(score));
    case 'mscx':
      File(outPath).writeAsStringSync(scoreToMscx(score));
    case 'mscz':
      File(outPath).writeAsBytesSync(writeMsczFromMscx(scoreToMscx(score)));
    case 'gpif':
      File(outPath).writeAsStringSync(
          scoreToGpif(score, tuning: scoreFileTuning(options['tuning'])));
    case 'gp':
      File(outPath).writeAsBytesSync(writeGpFromGpif(
          scoreToGpif(score, tuning: scoreFileTuning(options['tuning']))));
    default:
      throw _CliError('cannot write format "$outFormat"');
  }
  stdout.writeln('wrote $outPath ($outFormat)');
  return 0;
}

int _render(List<String> args) {
  final (positional, options) = _parse(args);
  if (options.containsKey('teaching')) {
    options['respect-breaks'] = '';
    options['justify-last'] = '';
    options.putIfAbsent('staff-pt', () => '7');
    options.putIfAbsent('staff-space', () => '14');
    options.putIfAbsent('system-gap', () => '3');
  }
  if (positional.length < 2) {
    throw _CliError('render needs <in> <out.(svg|png|pdf)>');
  }
  final outPath = positional[1];
  if (scoreFileFormat(outPath) == 'png') {
    return _renderPng(positional[0], outPath, options);
  }
  if (options.containsKey('square') &&
      (options['from'] ?? scoreFileFormat(positional[0])) == 'gabc') {
    return _renderChant(positional[0], outPath, options);
  }
  if (options.containsKey('mensural') &&
      (options['from'] ?? scoreFileFormat(positional[0])) == 'mei') {
    return _renderChant(positional[0], outPath, options, mensural: true);
  }
  if (scoreFileFormat(outPath) == 'pdf') {
    return _renderPdf(positional[0], outPath, options);
  }
  final staffSpace = double.tryParse(options['staff-space'] ?? '12') ?? 12;
  final (metadata, metadataFile) = _resolveMetadata(options);
  final textFont = _loadTextFont(options);
  final settings = _settings(options, metadata, textFont: textFont?.metrics);
  final embeddedTextFont = _embeddedTextFont(textFont, options);

  final fontUri = _musicFontUri(options, metadataFile);

  if (options.containsKey('pages')) {
    final doc = loadScoreDocument(positional[0], options);
    if (options.containsKey('tab') ||
        doc != null && doc.parts.length > 1 && !options.containsKey('single')) {
      throw _CliError('--pages requires a single notation staff');
    }
    final score = doc?.parts.first ?? loadScoreFile(positional[0], options);
    final setup = score.metadata.pageSetup;
    final metrics =
        _pageMetrics(options, _pointsPerSpace(options, setup), setup: setup);
    final meta = options.containsKey('no-title') ? null : score.metadata;
    final layout = layoutPages(score, settings,
        metrics: metrics,
        systemGap: _gap(options),
        systemBreaks: doc?.systemBreaks ?? const {},
        pageBreaks: doc?.pageBreaks ?? const {},
        spacers: doc?.spacers ?? const {},
        textFrames: doc?.textFrames ?? const {},
        justifyLast: options.containsKey('justify-last'),
        firstPageTop: meta == null ? 0 : titleBlockHeight(meta));
    final svg = pagedLayoutToSvg(layout,
        staffSpace: staffSpace,
        metadata: meta,
        fontFaceDataUri: fontUri,
        embeddedTextFont: embeddedTextFont);
    File(outPath).writeAsStringSync(subsetSvgFonts(svg));
    return 0;
  }

  // Multi-part input (string quartet, orchestral score, SATB): render *every*
  // part, line-broken into stacked systems, unless the user forced tablature or
  // a single staff (`--single`). Falls through to the single-Score path below
  // for single-part inputs and formats without a multi-part importer.
  final system = loadRenderDocument(positional[0], options)?.toStaffSystem();
  if (system != null) {
    final maxWidth = double.tryParse(options['width'] ?? '') ?? 120.0;
    final wrapped = layoutStaffSystemSystems(system, settings,
        systemBreaks: options.containsKey('respect-breaks')
            ? system.systemBreaks
            : const {},
        maxWidth: maxWidth,
        justifyLast: options.containsKey('justify-last'),
        hideEmptyStaves: options.containsKey('hide-empty'));
    final systemContext = !options.containsKey('no-system-context');
    final showTitle = !options.containsKey('no-title');
    var svg = staffSystemSystemsToSvg(wrapped,
        systemGap: _gap(options),
        staffSpace: staffSpace,
        fontFaceDataUri: fontUri,
        embeddedTextFont: embeddedTextFont,
        leftMargin: systemContext ? 10 : 0,
        showInstrumentLabels: systemContext,
        showSystemMeasureNumbers: systemContext,
        showTitle: showTitle);
    // Embedded fonts keep only the glyphs the document uses.
    svg = subsetSvgFonts(svg);
    File(outPath).writeAsStringSync(svg);
    stdout.writeln('wrote $outPath (${svg.length} bytes, '
        '${system.staves.length} staves'
        '${fontUri == null ? '' : ', font embedded'}'
        '${embeddedTextFont == null ? '' : ', text font embedded'})');
    return 0;
  }

  final score = loadScoreFile(positional[0], options);
  if (options.containsKey('width') && !options.containsKey('tab')) {
    final width = double.tryParse(options['width']!);
    if (width == null || !width.isFinite || width <= 0) {
      throw _CliError('--width must be positive');
    }
    final wrapped = layoutSystems(score, settings,
        maxWidth: width, justifyLast: options.containsKey('justify-last'));
    final svg = scoreLinesToSvg(
        [for (final line in wrapped.systems) line.layout],
        staffSpace: staffSpace,
        systemGap: _gap(options),
        fontFaceDataUri: fontUri,
        embeddedTextFont: embeddedTextFont);
    File(outPath).writeAsStringSync(subsetSvgFonts(svg));
    return 0;
  }
  final ScoreLayout layout;
  if (options.containsKey('tab')) {
    layout = const TabLayoutEngine()
        .layout(score, scoreFileTuning(options['tuning']), settings);
  } else {
    layout = const LayoutEngine().layout(score, settings);
  }

  var svg = scoreToSvg(layout,
      staffSpace: staffSpace,
      fontFaceDataUri: fontUri,
      embeddedTextFont: embeddedTextFont);
  // Embedded fonts keep only the glyphs the document uses.
  svg = subsetSvgFonts(svg);
  File(outPath).writeAsStringSync(svg);
  stdout.writeln('wrote $outPath (${svg.length} bytes'
      '${fontUri == null ? '' : ', font embedded'}'
      '${embeddedTextFont == null ? '' : ', text font embedded'})');
  return 0;
}

/// Renders a GABC chant in square notation (`--square`), or MEI in white
/// mensural notation (`--mensural`): lines of `--width` staff spaces as SVG,
/// or A4/letter pages as PDF, with a chant header's `name:` as the title.
int _renderChant(String inPath, String outPath, Map<String, String> options,
    {bool mensural = false}) {
  final file = File(inPath);
  if (!file.existsSync()) throw _CliError('no such file: $inPath');
  final gabc = readScoreText(file);
  final (metadata, metadataFile) = _resolveMetadata(options);
  final forPdf = scoreFileFormat(outPath) == 'pdf';
  final textFont = _loadTextFont(options);
  final settings =
      _settings(options, metadata, forPdf: forPdf, textFont: textFont?.metrics);
  final name = mensural ? null : gabcHeader(gabc).name;
  List<ScoreLayout> linesOf(double width) => mensural
      ? layoutMensuralLines(gabc, settings, maxWidth: width)
      : layoutChantLines(gabc, settings, maxWidth: width);
  final heading = options.containsKey('no-title') || name == null
      ? null
      : ScoreMetadata(title: name);
  if (scoreFileFormat(outPath) == 'pdf') {
    final font = _musicFontFor(options, metadataFile);
    final k = double.tryParse(options['staff-pt'] ?? '') ?? 5.0;
    final metrics = _pageMetrics(options, k);
    final lines = linesOf(metrics.contentWidth);
    final pdf = scoreLinesToPdf(lines,
        musicFont: font,
        metrics: metrics,
        pointsPerSpace: k,
        metadata: heading,
        textFont: textFont?.forPdf);
    File(outPath).writeAsBytesSync(pdf);
    stdout.writeln('wrote $outPath (${pdf.length} bytes, '
        '${mensural ? 'mensural' : 'square'} notation'
        '${textFont == null ? '' : ', text font embedded'})');
    return 0;
  }
  final staffSpace = double.tryParse(options['staff-space'] ?? '12') ?? 12;
  final width = double.tryParse(options['width'] ?? '') ?? 100.0;
  final lines = linesOf(width);
  final fontUri = _musicFontUri(options, metadataFile);
  var svg = scoreLinesToSvg(lines,
      staffSpace: staffSpace,
      fontFaceDataUri: fontUri,
      embeddedTextFont: _embeddedTextFont(textFont, options));
  // Embedded fonts keep only the glyphs the document uses.
  svg = subsetSvgFonts(svg);
  File(outPath).writeAsStringSync(svg);
  stdout.writeln('wrote $outPath (${lines.length} lines, '
      '${mensural ? 'mensural' : 'square'} notation)');
  return 0;
}

/// A `--text-font` file's bytes, next to its parsed [FontMetrics] — read
/// once and reused for both [LayoutSettings.textWidth] and the embedded
/// font: the SVG's `@font-face` ([_embeddedTextFont]) or the PDF's
/// [forPdf].
class _TextFont {
  final List<int> bytes;
  final FontMetrics metrics;
  _TextFont(this.bytes, this.metrics);

  /// The font for the PDF writers to embed in place of Times — one file for
  /// every face, since `--text-font` names only one.
  late final PdfTextFont forPdf = PdfTextFont(bytes);
}

/// Loads `--text-font <path.ttf|.otf>`, if given: parses it once via
/// [FontMetrics.parse] so the layout measures lyrics/markings in the real
/// font (rather than the wide generic estimate for SVG, or Times for PDF)
/// that the SVG or PDF then embeds.
_TextFont? _loadTextFont(Map<String, String> options) {
  var path = options['text-font'];
  if (path == null) return null;
  if (path == 'auto') {
    final candidates = [
      '${File(Platform.resolvedExecutable).parent.path}/NotoSans-Regular.ttf',
      '/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf',
      '/usr/share/fonts/truetype/liberation2/LiberationSans-Regular.ttf',
      '/System/Library/Fonts/Supplemental/Arial.ttf',
      if (Platform.isWindows)
        '${Platform.environment['WINDIR'] ?? r'C:\Windows'}/Fonts/arial.ttf',
    ];
    path = candidates.firstWhere((p) => File(p).existsSync(),
        orElse: () => throw _CliError(
            'no automatic text font found, supply --text-font <file>'));
  }
  final file = File(path);
  if (!file.existsSync()) throw _CliError('no font at $path');
  final bytes = file.readAsBytesSync();
  try {
    return _TextFont(bytes, FontMetrics.parse(bytes));
  } on FormatException catch (e) {
    throw _CliError('--text-font $path: ${e.message}');
  }
}

/// [textFont] as an [EmbeddedTextFont] for the SVG writers — its bytes as a
/// `data:` URI and its family name (falling back to a generic name if the
/// font's `name` table carries none) — unless `--no-embed-font` was passed
/// or no `--text-font` was given.
EmbeddedTextFont? _embeddedTextFont(
    _TextFont? textFont, Map<String, String> options) {
  if (textFont == null || options.containsKey('no-embed-font')) return null;
  final path = options['text-font']!;
  final mime = path.toLowerCase().endsWith('.otf') ? 'font/otf' : 'font/ttf';
  final uri = 'data:$mime;base64,${base64Encode(textFont.bytes)}';
  return EmbeddedTextFont(
      dataUri: uri, familyName: textFont.metrics.familyName ?? 'CrispTextFont');
}

/// The music font a PDF embeds: `--font`, else Bravura beside the metadata.
List<int> _musicFontFor(Map<String, String> options, File? metadataFile) {
  final fontFile = _resolveMusicFont(options, metadataFile);
  if (fontFile == null || !fontFile.existsSync()) {
    throw _CliError('PDF output embeds the music font: pass --font '
        '<Bravura.otf> (or --metadata next to assets/fonts/Bravura.otf)');
  }
  return fontFile.readAsBytesSync();
}

/// Points per staff space: `--staff-pt`, else the staff size the file's
/// [setup] states (MusicXML `<scaling>`), else 5.
double _pointsPerSpace(Map<String, String> options, PageSetup? setup) =>
    double.tryParse(options['staff-pt'] ?? '') ??
    (setup == null ? 5.0 : setup.staffSpace * 72 / 25.4);

/// The page in staff spaces of [k] points: `--paper` A4 or letter with 15 mm
/// margins, else the file's own [setup] (paper and margins), else A4.
PageMetrics _pageMetrics(Map<String, String> options, double k,
    {double extraLeft = 0, PageSetup? setup}) {
  final landscape = options.containsKey('landscape');
  if (setup != null && options['paper'] == null) {
    double spaces(double mm) => mm * 72 / 25.4 / k;
    final (w, h) =
        landscape ? (setup.height, setup.width) : (setup.width, setup.height);
    return PageMetrics(
        width: spaces(w),
        height: spaces(h),
        marginTop: spaces(setup.marginTop),
        marginBottom: spaces(setup.marginBottom),
        marginLeft: spaces(setup.marginLeft) + extraLeft,
        marginRight: spaces(setup.marginRight));
  }
  final (paperW, paperH) = switch (options['paper'] ?? 'a4') {
    'a4' => (595.28, 841.89),
    'letter' => (612.0, 792.0),
    final other => throw _CliError('unknown paper "$other" (a4 or letter)'),
  };
  final (w, h) = landscape ? (paperH, paperW) : (paperW, paperH);
  final margin = 42.5 / k;
  return PageMetrics(
      width: w / k,
      height: h / k,
      marginTop: margin,
      marginBottom: margin,
      marginLeft: margin + extraLeft,
      marginRight: margin);
}

/// Renders [inPath] to a paged vector PDF: A4 (or `--paper letter`) at
/// `--staff-pt` points per staff space, the title block and copyright on the
/// first page; every part of a multi-part input (as SVG rendering does),
/// tablature on one page sized to it. The music font is the Bravura `.otf`
/// beside the metadata, or `--font`.
int _renderPdf(String inPath, String outPath, Map<String, String> options) {
  final (metadata, metadataFile) = _resolveMetadata(options);
  final textFont = _loadTextFont(options);
  final settings =
      _settings(options, metadata, forPdf: true, textFont: textFont?.metrics);
  final pdfTextFont = textFont?.forPdf;
  final font = _musicFontFor(options, metadataFile);
  final showTitle = !options.containsKey('no-title');
  final Uint8List pdf;
  var pages = 1;

  final document = loadRenderDocument(inPath, options);
  if (document != null) {
    final system = document.toStaffSystem();
    final setup = system.staves.first.metadata.pageSetup;
    final k = _pointsPerSpace(options, setup);
    final context = !options.containsKey('no-system-context');
    // Room left of the staves for the names and the brackets.
    var names = 0.0;
    for (final staff in system.staves) {
      // A line-broken name prints one line under the other: its widest
      // line sets the room.
      for (final line in (staff.metadata.instrument ?? '').split('\n')) {
        final name = line.trim();
        if (context && name.isNotEmpty) {
          final w = 2 * estimateTextHalfWidth(name, 1.1) + 1.0;
          if (w > names) names = w;
        }
      }
    }
    // Brackets hang in the margin on every system; the names stand only in
    // front of the first, which is indented for them (as engravers set it).
    final metrics = _pageMetrics(options, k,
        extraLeft: system.brackets.isEmpty ? 0 : 1.8, setup: setup);
    final meta = system.staves.first.metadata;
    final paged = layoutMultiPartPages(document, settings,
        respectSystemBreaks: options.containsKey('respect-breaks'),
        systemGap: _gap(options),
        metrics: metrics,
        justifyLast: options.containsKey('justify-last'),
        hideEmptyStaves: options.containsKey('hide-empty'),
        firstPageTop: showTitle ? titleBlockHeight(meta) : 0,
        firstSystemIndent: names);
    pdf = multiPartPagesToPdf(paged,
        musicFont: font,
        pointsPerSpace: k,
        metadata: showTitle ? meta : null,
        systemContext: context,
        textFont: pdfTextFont);
    pages = paged.pages.length;
  } else {
    final score = loadScoreFile(inPath, options);
    final setup = score.metadata.pageSetup;
    final k = _pointsPerSpace(options, setup);
    if (options.containsKey('tab')) {
      final layout = const TabLayoutEngine()
          .layout(score, scoreFileTuning(options['tuning']), settings);
      pdf = scoreLayoutToPdf(layout,
          musicFont: font, pointsPerSpace: k, textFont: pdfTextFont);
    } else {
      final metrics = _pageMetrics(options, k, setup: setup);
      final paged = layoutPages(score, settings,
          systemGap: _gap(options),
          metrics: metrics,
          justifyLast: options.containsKey('justify-last'),
          firstPageTop: showTitle ? titleBlockHeight(score.metadata) : 0);
      pdf = pagedLayoutToPdf(paged,
          musicFont: font,
          pointsPerSpace: k,
          metadata: showTitle ? score.metadata : null,
          textFont: pdfTextFont);
      pages = paged.pages.length;
    }
  }
  File(outPath).writeAsBytesSync(pdf);
  stdout.writeln('wrote $outPath (${pdf.length} bytes, $pages '
      '${pages == 1 ? 'page' : 'pages'}'
      '${textFont == null ? '' : ', text font embedded'})');
  return 0;
}

/// Renders to PNG by delegating to the Flutter engine: runs the
/// `render_png.dart` harness in the `crisp_notation` package via `flutter test`
/// (the only way to reach `dart:ui` from the command line).
int _renderPng(String inPath, String outPath, Map<String, String> options,
    {bool grand = false}) {
  final pkg = _findCrispNotationDir();
  if (pkg == null) {
    throw _CliError('cannot locate the crisp_notation Flutter package for PNG');
  }
  final env = {
    'CRISP_NOTATION_IN': File(inPath).absolute.path,
    'CRISP_NOTATION_OUT': File(outPath).absolute.path,
    'CRISP_NOTATION_RENDER_OPTIONS': jsonEncode({
      ...options,
      for (final key in ['metadata', 'style', 'text-font'])
        if (options[key] case final path?) key: File(path).absolute.path,
    }),
    if (grand) 'CRISP_NOTATION_GRAND': '1',
  };
  final ProcessResult result;
  try {
    result = Process.runSync(
      'flutter',
      ['test', '--no-pub', '--reporter', 'compact', 'tool/render_png.dart'],
      workingDirectory: pkg.path,
      environment: env,
    );
  } on ProcessException {
    throw _CliError(
        'PNG rendering needs the Flutter SDK (`flutter` not found)');
  }
  if (result.exitCode != 0) {
    throw _CliError('PNG render failed:\n${result.stdout}\n${result.stderr}');
  }
  stdout.writeln('wrote $outPath (png, via Flutter)');
  return 0;
}

/// Locates the repo's `packages/crisp_notation` (needed for PNG render, which
/// shells out to its `tool/render_png.dart`). Honours `CRISP_NOTATION_PACKAGE`
/// so a relocated or compiled binary — whose `Platform.script` no longer sits
/// in the checkout — can still find it; otherwise walks up from the script.
Directory? _findCrispNotationDir() {
  bool isPackage(String path) =>
      File('$path/tool/render_png.dart').existsSync();

  final override = Platform.environment['CRISP_NOTATION_PACKAGE'];
  if (override != null && override.isNotEmpty) {
    return isPackage(override) ? Directory(override) : null;
  }

  var dir = File.fromUri(Platform.script).parent;
  for (var i = 0; i < 8; i++) {
    if (isPackage('${dir.path}/packages/crisp_notation')) {
      return Directory('${dir.path}/packages/crisp_notation');
    }
    dir = dir.parent;
  }
  return null;
}

/// The layout settings for [metadata]: the house style of the `--style`
/// sheet (see `LayoutSettings.fromStyle`), else the defaults.
///
/// [textFont], from `--text-font`, measures text in the real font that the
/// SVG or PDF will embed. Without it, [forPdf] measures in Times, the face a
/// PDF then prints, and an SVG keeps the wide default estimate.
LayoutSettings _settings(Map<String, String> options, SmuflMetadata metadata,
    {bool forPdf = false, FontMetrics? textFont}) {
  return scoreLayoutSettings(options, metadata,
      textWidth: textFont?.widthOf ?? (forPdf ? timesTextWidth : null));
}

/// Finds the SMuFL metadata JSON: the explicit [override], else by walking up
/// from the running script to the repo's `packages/crisp_notation/assets`.
/// The SMuFL metadata for rendering, plus the sibling metadata file if one was
/// found (for `@font-face` embedding). Resolution order: `--metadata`, the repo
/// checkout, then the **embedded** Bravura metadata — so a standalone binary
/// renders offline. When it falls back to the embedded copy there is no file, so
/// the engraving font is referenced by name rather than inlined.
(SmuflMetadata, File?) _resolveMetadata(Map<String, String> options) {
  final file = _findMetadata(options['metadata']);
  final json =
      file != null ? file.readAsStringSync() : embeddedBravuraMetadataJson();
  final metadata =
      SmuflMetadata.fromJson(jsonDecode(json) as Map<String, Object?>);
  return (metadata, file);
}

File? _findMetadata(String? override) {
  if (override != null) {
    final f = File(override);
    return f.existsSync() ? f : throw _CliError('no metadata at $override');
  }
  var dir = File.fromUri(Platform.script).parent;
  for (var i = 0; i < 8; i++) {
    final candidate = File(
        '${dir.path}/packages/crisp_notation/assets/smufl/bravura_metadata.json');
    if (candidate.existsSync()) return candidate;
    dir = dir.parent;
  }
  return null;
}

File? _resolveMusicFont(Map<String, String> options, File? metadata) {
  if (options['font'] case final path?) {
    final font = File(path);
    if (!font.existsSync()) throw _CliError('no music font at $path');
    return font;
  }
  if (metadata != null) {
    final root = metadata.parent.parent.parent;
    if (metadata.uri.pathSegments.last == 'bravura_metadata.json') {
      final font = File('${root.path}/assets/fonts/Bravura.otf');
      if (font.existsSync()) return font;
    } else if (options.containsKey('metadata')) {
      return null;
    }
  }
  final executable = File(Platform.resolvedExecutable);
  final bundled = File('${executable.parent.path}/Bravura.otf');
  return bundled.existsSync() ? bundled : null;
}

String? _musicFontUri(Map<String, String> options, File? metadata) {
  if (options.containsKey('no-embed-font')) return null;
  final font = _resolveMusicFont(options, metadata);
  if (font == null) return null;
  final kind = font.path.toLowerCase().endsWith('.ttf') ? 'ttf' : 'otf';
  return 'data:font/$kind;base64,${base64Encode(font.readAsBytesSync())}';
}

/// Splits [args] into positional values and `--key[ value]` options.
(List<String>, Map<String, String>) _parse(List<String> args) {
  final positional = <String>[];
  final options = <String, String>{};
  for (var i = 0; i < args.length; i++) {
    final arg = args[i];
    if (arg.startsWith('--')) {
      final key = arg.substring(2);
      if (!_booleanFlags.contains(key) &&
          i + 1 < args.length &&
          !args[i + 1].startsWith('--')) {
        options[key] = args[++i];
      } else {
        options[key] = '';
      }
    } else {
      positional.add(arg);
    }
  }
  return (positional, options);
}

/// A user-facing CLI error (printed without a stack trace).
class _CliError implements Exception {
  final String message;
  _CliError(this.message);
}
