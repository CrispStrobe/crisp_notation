/// File decoding shared by the command line and its Flutter raster backend.
library;

import 'dart:convert';
import 'dart:io';

import 'package:crisp_notation_core/crisp_notation_core.dart';

/// Loads the full document for file formats with multipart readers.
/// Track selection and single-staff rendering use [loadScoreFile] instead.
MultiPartScore? loadScoreDocument(String path, Map<String, String> options) {
  final file = File(path);
  if (!file.existsSync()) throw FormatException('no such file: $path');
  return switch (options['from'] ?? scoreFileFormat(path)) {
    'musicxml' => multiPartScoreFromMusicXml(readScoreText(file)),
    'mxl' =>
      multiPartScoreFromMusicXml(readMusicXmlFromMxl(file.readAsBytesSync())),
    'midi' => multiPartScoreFromMidi(file.readAsBytesSync()),
    'mei' => multiPartScoreFromMei(readScoreText(file)),
    'kern' => multiPartScoreFromKern(readScoreText(file)),
    'abc' => multiPartScoreFromAbc(readScoreText(file)),
    'ly' => multiPartFromLilyPond(readScoreText(file)),
    'mscx' => multiPartScoreFromMscx(readScoreText(file)),
    'mscz' => multiPartScoreFromMscx(readMscxFromMscz(file.readAsBytesSync())),
    'gp3' || 'gp4' || 'gp5' => gpToMultiPart(file.readAsBytesSync()),
    'gpif' => multiPartScoreFromGpif(readScoreText(file)),
    'gp' => multiPartScoreFromGpif(readGpifFromGp(file.readAsBytesSync())),
    'gpx' => multiPartScoreFromGpif(readGpifFromGpx(file.readAsBytesSync())),
    _ => null,
  };
}

/// Returns a document when rendering multiple staves or source breaks.
MultiPartScore? loadRenderDocument(String path, Map<String, String> options) {
  if (options.containsKey('single') ||
      options.containsKey('track') ||
      options.containsKey('tab')) {
    return null;
  }
  final document = loadScoreDocument(path, options);
  return document != null &&
          (document.parts.length > 1 ||
              document.systemBreaks.isNotEmpty ||
              document.pageBreaks.isNotEmpty)
      ? document
      : null;
}

/// Loads a [Score] from [path], detecting the format from the extension or
/// the explicit `--from` override (`musicxml` / `midi` / `asciitab`).
/// ASCII tab uses `--tuning` (default standard guitar).
Score loadScoreFile(String path, Map<String, String> options) {
  final file = File(path);
  if (!file.existsSync()) throw FormatException('no such file: $path');
  switch (options['from'] ?? scoreFileFormat(path)) {
    case 'musicxml':
      return scoreFromMusicXml(readScoreText(file));
    case 'mxl':
      return scoreFromMusicXml(readMusicXmlFromMxl(file.readAsBytesSync()));
    case 'mei':
      return scoreFromMei(readScoreText(file));
    case 'kern':
      return scoreFromKern(readScoreText(file));
    case 'midi':
      final track = options['track'];
      final index = track == null ? null : int.tryParse(track);
      if (track != null && (index == null || index < 0)) {
        throw const FormatException(
            'MIDI --track needs a zero-based track index');
      }
      return scoreFromMidi(file.readAsBytesSync(), trackIndex: index);
    case 'abc':
      return scoreFromAbc(readScoreText(file));
    case 'ly':
      return scoreFromLilyPond(readScoreText(file));
    case 'gabc':
      return scoreFromGabc(readScoreText(file));
    case 'mscx':
      return scoreFromMscx(readScoreText(file));
    case 'mscz':
      return scoreFromMscx(readMscxFromMscz(file.readAsBytesSync()));
    case 'asciitab':
      return asciiTabToScore(
        readScoreText(file),
        tuning: scoreFileTuning(options['tuning']),
        inferRhythm: options.containsKey('infer-rhythm'),
      );
    case 'gpif':
      return scoreFromGpif(readScoreText(file),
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
      throw FormatException('unknown input format for $path (use --from)');
  }
}

/// Reads a text score file, honouring a Unicode BOM. `File.readAsStringSync`
/// assumes UTF-8 and throws on a UTF-16 file (real MusicXML is often exported
/// UTF-16 LE with a BOM, and its XML prolog may declare `encoding="UTF-16"`).
/// `dart:convert` ships no UTF-16 codec, so decode it by hand from the BOM.
String readScoreText(File file) {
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

/// Selects a preset or parses comma-separated open pitches in tab line order.
Tuning scoreFileTuning(String? value) => switch (value?.trim().toLowerCase()) {
      null || 'std' => Tuning.standardGuitar,
      'dropd' => Tuning.dropDGuitar,
      'bass' => Tuning.standardBass,
      final pitches => _customTuning(pitches),
    };

Tuning _customTuning(String pitches) {
  try {
    return Tuning(List.unmodifiable(pitches.split(',').map(Pitch.parse)));
  } on FormatException catch (error) {
    throw FormatException(
        'invalid --tuning. Use std, dropD, bass, or comma-separated open '
        'pitches from the top tab line to the bottom. ${error.message}');
  }
}

String scoreFileFormat(String path) {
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

/// Loads the requested JSON house style or creates the default settings.
LayoutSettings scoreLayoutSettings(
  Map<String, String> options,
  SmuflMetadata metadata, {
  double Function(String, double)? textWidth,
}) {
  final path = options['style'];
  if (path == null) {
    return LayoutSettings(metadata: metadata, textWidth: textWidth);
  }
  final file = File(path);
  if (!file.existsSync()) throw FormatException('no style sheet at $path');
  final Object? json;
  try {
    json = jsonDecode(file.readAsStringSync());
  } on FormatException catch (e) {
    throw FormatException('style sheet $path is not JSON: ${e.message}');
  }
  if (json is! Map<String, Object?>) {
    throw FormatException('style sheet $path: a JSON object of settings');
  }
  try {
    return LayoutSettings.fromStyle(json,
        metadata: metadata, textWidth: textWidth);
  } on FormatException catch (e) {
    throw FormatException('style sheet $path: ${e.message}');
  }
}
