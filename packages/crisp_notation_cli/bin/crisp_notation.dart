/// `crisp_notation` command-line tool.
///
/// ```
/// info      <in>                     parse and summarize a score
/// timeline  <in> [--bpm N] [--no-expand]
/// convert   <in> <out>               MusicXML <-> MIDI (by extension)
/// render    <in> <out.svg|png|pdf> [--tab] [--tuning std|dropD|bass]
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

import 'package:crisp_notation_cli/src/crispembed_omr.dart';
import 'package:crisp_notation_cli/src/embedded_metadata_decoder.dart';
import 'package:crisp_notation_core/crisp_notation_core.dart';

const _usage = '''
crisp_notation — music notation CLI

Usage: crisp_notation <command> [arguments]

Commands:
  info      <in>                       Summarize a score (clef, meter, sizes)
  timeline  <in> [--bpm N] [--no-expand]
                                       Print the playback timeline
  convert   <in> <out>                 Convert between MusicXML and MIDI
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
  --to   <musicxml|mxl|mei|kern|ly|midi|abc|brl|mscx|mscz|gp|gpif>
                                       (.ly = LilyPond; .brl = braille music,
                                       export only)
                                       Force the convert output format

render options:
  --tab                                Render as guitar/bass tablature
  --tuning <std|dropD|bass>            Tab tuning (default std)
  --track <n>                          Which track to import from a .gp/.gpif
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
  --paper <a4|letter>                  PDF paper size (default a4)
  --landscape                          PDF in Querformat (swaps paper width
                                       and height)
  --staff-pt <n>                       PDF points per staff space (default 5)
  --font <path>                        Music font to embed in a PDF
                                       (default: Bravura beside the metadata)
  --width <spaces>                     Max system width in staff spaces for
                                       multi-part scores (default 120)
  --justify-last                       Stretch the final system to the right
                                       margin too, so all lines are equal
  --no-system-context                  Omit multi-staff instrument labels and
                                       line-start bar numbers
  --no-title                           Omit imported title/composer page text
  --hide-empty                         Drop empty staves per system (multi-part)
  --single                             Force the single-part path (import the
                                       first part only)

timeline options:
  --bpm <n>                            Quarter-note tempo for seconds (default 120)
  --no-expand                          Keep document order (no repeats/jumps)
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
  'hide-empty',
  'tab',
  'no-embed-font',
  'no-expand',
  'infer-rhythm',
  'single',
  'page',
  'no-system-context',
  'no-title',
  'justify-last',
  'landscape',
};

int _info(List<String> args) {
  final (positional, options) = _parse(args);
  if (positional.isEmpty) throw _CliError('info needs an input file');
  final score = _loadScore(positional.first, options);
  final timeline = playbackTimeline(score);
  final elements = score.measures.fold<int>(0, (n, m) => n + m.elements.length);
  stdout.writeln('file:       ${positional.first}');
  final format = options['from'] ?? _formatOf(positional.first);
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
  final score = _loadScore(positional.first, options);
  final bpm = double.tryParse(options['bpm'] ?? '120') ?? 120;
  final expand = !options.containsKey('no-expand');
  final timeline = playbackTimeline(score, expandRepeats: expand);
  stdout.writeln('# id\tstart\tdur\tseconds\tmeasure${' rest'}');
  for (final n in timeline) {
    final secs = secondsFor(n.start, quarterBpm: bpm).toStringAsFixed(3);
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
  final outFormat = options['to'] ?? _formatOf(outPath);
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
      final tmp = File('${Directory.systemTemp.createTempSync('omr').path}'
          '/score.musicxml')
        ..writeAsStringSync(musicXml());
      _renderPng(tmp.path, outPath, options, grand: score == null);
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
  String? fontUri;
  if (metadataFile != null && !options.containsKey('no-embed-font')) {
    final font = _siblingFont(metadataFile);
    if (font != null) {
      fontUri = 'data:font/otf;base64,${base64Encode(font.readAsBytesSync())}';
    }
  }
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
  final score = _loadScore(inPath, options);
  final outFormat = options['to'] ?? _formatOf(outPath);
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
    case 'mscx':
      File(outPath).writeAsStringSync(scoreToMscx(score));
    case 'mscz':
      File(outPath).writeAsBytesSync(writeMsczFromMscx(scoreToMscx(score)));
    case 'gpif':
      File(outPath).writeAsStringSync(
          scoreToGpif(score, tuning: _tuningOf(options['tuning'])));
    case 'gp':
      File(outPath).writeAsBytesSync(writeGpFromGpif(
          scoreToGpif(score, tuning: _tuningOf(options['tuning']))));
    default:
      throw _CliError('cannot write format "$outFormat"');
  }
  stdout.writeln('wrote $outPath ($outFormat)');
  return 0;
}

int _render(List<String> args) {
  final (positional, options) = _parse(args);
  if (positional.length < 2) {
    throw _CliError('render needs <in> <out.(svg|png|pdf)>');
  }
  final outPath = positional[1];
  if (options.containsKey('square') &&
      (options['from'] ?? _formatOf(positional[0])) == 'gabc') {
    return _renderChant(positional[0], outPath, options);
  }
  if (options.containsKey('mensural') &&
      (options['from'] ?? _formatOf(positional[0])) == 'mei') {
    return _renderChant(positional[0], outPath, options, mensural: true);
  }
  if (_formatOf(outPath) == 'pdf') {
    return _renderPdf(positional[0], outPath, options);
  }
  if (_formatOf(outPath) == 'png') {
    // A multi-part input (≥2 parts, non-tab) rasterizes every part stacked.
    var multiPart = false;
    if (!options.containsKey('tab')) {
      try {
        final system = _loadStaffSystem(positional[0], options);
        multiPart = system != null && system.staves.length >= 2;
      } on Object {
        // A load failure here just falls back to the single-score PNG path,
        // which reports the error as before.
      }
    }
    return _renderPng(positional[0], outPath, options, multiPart: multiPart);
  }
  final staffSpace = double.tryParse(options['staff-space'] ?? '12') ?? 12;
  final (metadata, metadataFile) = _resolveMetadata(options);
  final textFont = _loadTextFont(options);
  final settings = _settings(options, metadata, textFont: textFont?.metrics);
  final embeddedTextFont = _embeddedTextFont(textFont, options);

  String? fontUri;
  if (metadataFile != null && !options.containsKey('no-embed-font')) {
    final font = _siblingFont(metadataFile);
    if (font != null) {
      fontUri = 'data:font/otf;base64,${base64Encode(font.readAsBytesSync())}';
    }
  }

  // Multi-part input (string quartet, orchestral score, SATB): render *every*
  // part, line-broken into stacked systems, unless the user forced tablature or
  // a single staff (`--single`). Falls through to the single-Score path below
  // for single-part inputs and formats without a multi-part importer.
  if (!options.containsKey('tab') && !options.containsKey('single')) {
    final system = _loadStaffSystem(positional[0], options);
    if (system != null && system.staves.length > 1) {
      final maxWidth = double.tryParse(options['width'] ?? '') ?? 120.0;
      final wrapped = layoutStaffSystemSystems(system, settings,
          maxWidth: maxWidth,
          justifyLast: options.containsKey('justify-last'),
          hideEmptyStaves: options.containsKey('hide-empty'));
      final systemContext = !options.containsKey('no-system-context');
      final showTitle = !options.containsKey('no-title');
      var svg = staffSystemSystemsToSvg(wrapped,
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
  }

  final score = _loadScore(positional[0], options);
  final ScoreLayout layout;
  if (options.containsKey('tab')) {
    layout = const TabLayoutEngine()
        .layout(score, _tuningOf(options['tuning']), settings);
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
  final gabc = _readText(file);
  final (metadata, metadataFile) = _resolveMetadata(options);
  final forPdf = _formatOf(outPath) == 'pdf';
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
  if (_formatOf(outPath) == 'pdf') {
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
  String? fontUri;
  if (metadataFile != null && !options.containsKey('no-embed-font')) {
    final font = _siblingFont(metadataFile);
    if (font != null) {
      fontUri = 'data:font/otf;base64,${base64Encode(font.readAsBytesSync())}';
    }
  }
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
  final path = options['text-font'];
  if (path == null) return null;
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
  final fontFile = options['font'] != null
      ? File(options['font']!)
      : (metadataFile == null ? null : _siblingFont(metadataFile));
  if (fontFile == null || !fontFile.existsSync()) {
    throw _CliError('PDF output embeds the music font: pass --font '
        '<Bravura.otf> (or --metadata next to assets/fonts/Bravura.otf)');
  }
  return fontFile.readAsBytesSync();
}

/// A4 (or `--paper letter`) in staff spaces of [k] points, 15 mm margins.
PageMetrics _pageMetrics(Map<String, String> options, double k,
    {double extraLeft = 0}) {
  final (paperW, paperH) = switch (options['paper'] ?? 'a4') {
    'a4' => (595.28, 841.89),
    'letter' => (612.0, 792.0),
    final other => throw _CliError('unknown paper "$other" (a4 or letter)'),
  };
  final landscape = options.containsKey('landscape');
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
  final k = double.tryParse(options['staff-pt'] ?? '') ?? 5.0;
  final showTitle = !options.containsKey('no-title');
  final Uint8List pdf;
  var pages = 1;

  final system = options.containsKey('tab') || options.containsKey('single')
      ? null
      : _loadStaffSystem(inPath, options);
  if (system != null && system.staves.length > 1) {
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
    final metrics =
        _pageMetrics(options, k, extraLeft: system.brackets.isEmpty ? 0 : 1.8);
    final meta = system.staves.first.metadata;
    final paged = layoutMultiPartPages(
        MultiPartScore(system.staves,
            brackets: system.brackets,
            barlineGroups: system.barlineGroups,
            partialParts: system.partialStaves),
        settings,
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
    final score = _loadScore(inPath, options);
    if (options.containsKey('tab')) {
      final layout = const TabLayoutEngine()
          .layout(score, _tuningOf(options['tuning']), settings);
      pdf = scoreLayoutToPdf(layout,
          musicFont: font, pointsPerSpace: k, textFont: pdfTextFont);
    } else {
      final metrics = _pageMetrics(options, k);
      final paged = layoutPages(score, settings,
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

/// Loads a multi-part [StaffSystem] (all parts / staves) for the formats that
/// have a multi-part importer — MusicXML/`.mxl`, MEI, Humdrum `**kern`, ABC, LilyPond — or
/// null for single-part formats. Lets `render` show every part of a quartet /
/// orchestral score instead of only the first.
StaffSystem? _loadStaffSystem(String path, Map<String, String> options) {
  final file = File(path);
  if (!file.existsSync()) throw _CliError('no such file: $path');
  switch (options['from'] ?? _formatOf(path)) {
    case 'musicxml':
      return staffSystemFromMusicXml(_readText(file));
    case 'mxl':
      return staffSystemFromMusicXml(
          readMusicXmlFromMxl(file.readAsBytesSync()));
    case 'mei':
      return staffSystemFromMei(_readText(file));
    case 'kern':
      return staffSystemFromKern(_readText(file));
    case 'abc':
      return staffSystemFromAbc(_readText(file));
    case 'ly':
      return multiPartFromLilyPond(_readText(file)).toStaffSystem();
    default:
      return null; // single-part formats (MIDI, MuseScore, GP, …)
  }
}

/// Loads a [Score] from [path], detecting the format from the extension or
/// the explicit `--from` override (`musicxml` / `midi` / `asciitab`).
/// ASCII tab uses `--tuning` (default standard guitar).
Score _loadScore(String path, Map<String, String> options) {
  final file = File(path);
  if (!file.existsSync()) throw _CliError('no such file: $path');
  switch (options['from'] ?? _formatOf(path)) {
    case 'musicxml':
      return scoreFromMusicXml(_readText(file));
    case 'mxl':
      return scoreFromMusicXml(readMusicXmlFromMxl(file.readAsBytesSync()));
    case 'mei':
      return scoreFromMei(_readText(file));
    case 'kern':
      return scoreFromKern(_readText(file));
    case 'midi':
      return scoreFromMidi(file.readAsBytesSync());
    case 'abc':
      return scoreFromAbc(_readText(file));
    case 'ly':
      return scoreFromLilyPond(_readText(file));
    case 'gabc':
      return scoreFromGabc(_readText(file));
    case 'mscx':
      return scoreFromMscx(_readText(file));
    case 'mscz':
      return scoreFromMscx(readMscxFromMscz(file.readAsBytesSync()));
    case 'asciitab':
      return asciiTabToScore(
        _readText(file),
        tuning: _tuningOf(options['tuning']),
        inferRhythm: options.containsKey('infer-rhythm'),
      );
    case 'gpif':
      return scoreFromGpif(_readText(file),
          trackIndex: int.tryParse(options['track'] ?? '0') ?? 0);
    case 'gp':
      return scoreFromGpif(readGpifFromGp(file.readAsBytesSync()),
          trackIndex: int.tryParse(options['track'] ?? '0') ?? 0);
    case 'gpx':
      return scoreFromGpif(readGpifFromGpx(file.readAsBytesSync()),
          trackIndex: int.tryParse(options['track'] ?? '0') ?? 0);
    case 'gp5':
      return gp5ToScore(file.readAsBytesSync(),
          trackIndex: int.tryParse(options['track'] ?? '0') ?? 0);
    case 'gp4':
      return gp4ToScore(file.readAsBytesSync(),
          trackIndex: int.tryParse(options['track'] ?? '0') ?? 0);
    case 'gp3':
      return gp3ToScore(file.readAsBytesSync(),
          trackIndex: int.tryParse(options['track'] ?? '0') ?? 0);
    default:
      throw _CliError('unknown input format for $path (use --from)');
  }
}

/// Reads a text score file, honouring a Unicode BOM. `File.readAsStringSync`
/// assumes UTF-8 and throws on a UTF-16 file (real MusicXML is often exported
/// UTF-16 LE with a BOM, and its XML prolog may declare `encoding="UTF-16"`).
/// `dart:convert` ships no UTF-16 codec, so decode it by hand from the BOM.
String _readText(File file) {
  final bytes = file.readAsBytesSync();
  if (bytes.length >= 2 && bytes[0] == 0xFF && bytes[1] == 0xFE) {
    // UTF-16 little-endian.
    final units = <int>[];
    for (var i = 2; i + 1 < bytes.length; i += 2) {
      units.add(bytes[i] | (bytes[i + 1] << 8));
    }
    return String.fromCharCodes(units);
  }
  if (bytes.length >= 2 && bytes[0] == 0xFE && bytes[1] == 0xFF) {
    // UTF-16 big-endian.
    final units = <int>[];
    for (var i = 2; i + 1 < bytes.length; i += 2) {
      units.add((bytes[i] << 8) | bytes[i + 1]);
    }
    return String.fromCharCodes(units);
  }
  if (bytes.length >= 3 &&
      bytes[0] == 0xEF &&
      bytes[1] == 0xBB &&
      bytes[2] == 0xBF) {
    return utf8.decode(bytes.sublist(3)); // UTF-8 BOM
  }
  return utf8.decode(bytes, allowMalformed: true);
}

Tuning _tuningOf(String? name) => switch (name) {
      'dropD' => Tuning.dropDGuitar,
      'bass' => Tuning.standardBass,
      _ => Tuning.standardGuitar,
    };

String _formatOf(String path) {
  final lower = path.toLowerCase();
  if (lower.endsWith('.mid') || lower.endsWith('.midi')) return 'midi';
  if (lower.endsWith('.mxl')) return 'mxl';
  if (lower.endsWith('.mei')) return 'mei';
  if (lower.endsWith('.krn') || lower.endsWith('.kern')) return 'kern';
  if (lower.endsWith('.ly')) return 'ly';
  if (lower.endsWith('.xml') || lower.endsWith('.musicxml')) return 'musicxml';
  if (lower.endsWith('.svg')) return 'svg';
  if (lower.endsWith('.png')) return 'png';
  if (lower.endsWith('.pdf')) return 'pdf';
  if (lower.endsWith('.abc')) return 'abc';
  if (lower.endsWith('.gabc')) return 'gabc';
  if (lower.endsWith('.brl')) return 'brl';
  if (lower.endsWith('.mscz')) return 'mscz';
  if (lower.endsWith('.mscx')) return 'mscx';
  if (lower.endsWith('.tab') ||
      lower.endsWith('.crd') ||
      lower.endsWith('.txt')) {
    return 'asciitab';
  }
  if (lower.endsWith('.gpif')) return 'gpif';
  if (lower.endsWith('.gpx')) return 'gpx';
  if (lower.endsWith('.gp5')) return 'gp5';
  if (lower.endsWith('.gp4')) return 'gp4';
  if (lower.endsWith('.gp3')) return 'gp3';
  if (lower.endsWith('.gp')) return 'gp';
  return 'unknown';
}

/// Renders to PNG by delegating to the Flutter engine: runs the
/// `render_png.dart` harness in the `crisp_notation` package via `flutter test`
/// (the only way to reach `dart:ui` from the command line).
int _renderPng(String inPath, String outPath, Map<String, String> options,
    {bool grand = false, bool multiPart = false}) {
  final pkg = _findCrispNotationDir();
  if (pkg == null) {
    throw _CliError('cannot locate the crisp_notation Flutter package for PNG');
  }
  final env = {
    'CRISP_NOTATION_IN': File(inPath).absolute.path,
    'CRISP_NOTATION_OUT': File(outPath).absolute.path,
    'CRISP_NOTATION_TAB': options.containsKey('tab') ? '1' : '0',
    if (grand) 'CRISP_NOTATION_GRAND': '1',
    if (multiPart) 'CRISP_NOTATION_MULTIPART': '1',
    if (multiPart && options['width'] != null)
      'CRISP_NOTATION_WIDTH': options['width']!,
    if (multiPart && options.containsKey('hide-empty'))
      'CRISP_NOTATION_HIDE_EMPTY': '1',
    if (multiPart && !options.containsKey('no-system-context'))
      'CRISP_NOTATION_SYSTEM_CONTEXT': '1',
    if (multiPart && !options.containsKey('no-title'))
      'CRISP_NOTATION_TITLE': '1',
    if (options['tuning'] != null) 'CRISP_NOTATION_TUNING': options['tuning']!,
    if (options['staff-space'] != null)
      'CRISP_NOTATION_STAFF_SPACE': options['staff-space']!,
  };
  final ProcessResult result;
  try {
    result = Process.runSync(
      'flutter',
      ['test', '--reporter', 'compact', 'tool/render_png.dart'],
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
  final textWidth = textFont?.widthOf ?? (forPdf ? timesTextWidth : null);
  final path = options['style'];
  if (path == null) {
    return LayoutSettings(metadata: metadata, textWidth: textWidth);
  }
  final file = File(path);
  if (!file.existsSync()) throw _CliError('no style sheet at $path');
  final Object? json;
  try {
    json = jsonDecode(file.readAsStringSync());
  } on FormatException catch (e) {
    throw _CliError('style sheet $path is not JSON: ${e.message}');
  }
  if (json is! Map<String, Object?>) {
    throw _CliError('style sheet $path: a JSON object of settings');
  }
  try {
    return LayoutSettings.fromStyle(json,
        metadata: metadata, textWidth: textWidth);
  } on FormatException catch (e) {
    throw _CliError('style sheet $path: ${e.message}');
  }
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

/// The Bravura font next to a metadata file, if present (for embedding).
File? _siblingFont(File metadata) {
  final root = metadata.parent.parent.parent; // assets/smufl -> package root
  final font = File('${root.path}/assets/fonts/Bravura.otf');
  return font.existsSync() ? font : null;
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
