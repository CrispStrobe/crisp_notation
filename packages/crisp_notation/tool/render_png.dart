/// Flutter-backed PNG render harness, driven by `crisp_notation_cli`.
///
/// Not a real test — it is run via `flutter test tool/render_png.dart` (the
/// only way to reach `dart:ui` from a command line) with the job described by
/// environment variables, and writes a PNG file as its side effect:
///
///   CRISP_NOTATION_IN             input path
///   CRISP_NOTATION_OUT            output PNG path
///   CRISP_NOTATION_RENDER_OPTIONS  JSON object of CLI options
///   CRISP_NOTATION_GRAND          render an OMR grand staff from MusicXML
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crisp_notation/crisp_notation.dart';
import 'package:crisp_notation_cli/score_files.dart';
import 'package:flutter/services.dart' show FontLoader;
import 'package:flutter_test/flutter_test.dart';

void main() {
  final env = Platform.environment;
  final inPath = env['CRISP_NOTATION_IN'];
  final outPath = env['CRISP_NOTATION_OUT'];
  final options = Map<String, String>.from(
      jsonDecode(env['CRISP_NOTATION_RENDER_OPTIONS'] ?? '{}') as Map);
  final staffSpace = double.tryParse(options['staff-space'] ?? '') ?? 12;
  final context = !options.containsKey('no-system-context');

  TestWidgetsFlutterBinding.ensureInitialized();
  test('render png', () async {
    if (inPath == null || outPath == null) {
      fail('CRISP_NOTATION_IN and CRISP_NOTATION_OUT must be set');
    }
    final metadataPath =
        options['metadata'] ?? 'assets/smufl/bravura_metadata.json';
    final metadata = SmuflMetadata.fromJson(
        jsonDecode(File(metadataPath).readAsStringSync())
            as Map<String, Object?>);
    final musicFontPath = options['font'] ?? 'assets/fonts/Bravura.otf';
    await _loadFont('CrispNotationMusic', File(musicFontPath));
    final textFont = switch (options['text-font']) {
      final path? => (family: 'CrispNotationText', file: File(path)),
      null => _textFontCandidate(),
    };
    if (textFont != null) await _loadFont(textFont.family, textFont.file);
    final theme = CrispNotationTheme.standard.copyWith(
      musicFont:
          MusicFont(family: 'CrispNotationMusic', metadataAsset: metadataPath),
      textFontFamily: textFont?.family,
    );
    final textMetrics = options.containsKey('text-font')
        ? FontMetrics.parse(textFont!.file.readAsBytesSync())
        : null;
    final settings =
        scoreLayoutSettings(options, metadata, textWidth: textMetrics?.widthOf);

    Future<Uint8List> render() {
      final format = options['from'] ?? scoreFileFormat(inPath);
      final square = format == 'gabc' && options.containsKey('square');
      final mensural = format == 'mei' && options.containsKey('mensural');
      if (square || mensural) {
        final source = readScoreText(File(inPath));
        final width = double.tryParse(options['width'] ?? '') ?? 100;
        final lines = square
            ? layoutChantLines(source, settings, maxWidth: width)
            : layoutMensuralLines(source, settings, maxWidth: width);
        return renderScoreLinesToPng(lines,
            staffSpace: staffSpace, theme: theme);
      }
      if (env['CRISP_NOTATION_GRAND'] == '1') {
        final grand = grandStaffFromMusicXml(readScoreText(File(inPath)));
        return renderGrandStaffLayoutToPng(layoutGrandStaff(grand, settings),
            staffSpace: staffSpace, theme: theme);
      }
      final document = loadRenderDocument(inPath, options);
      if (document != null) {
        final wrapped = layoutStaffSystemSystems(
            document.toStaffSystem(), settings,
            maxWidth: double.tryParse(options['width'] ?? '') ?? 120,
            justifyLast: options.containsKey('justify-last'),
            hideEmptyStaves: options.containsKey('hide-empty'));
        return renderStaffSystemSystemsToPng(wrapped,
            staffSpace: staffSpace,
            theme: theme,
            leftMargin: context ? 10 : 0,
            showInstrumentLabels: context,
            showSystemMeasureNumbers: context,
            showTitle: !options.containsKey('no-title'));
      }
      final score = loadScoreFile(inPath, options);
      final layout = options.containsKey('tab')
          ? const TabLayoutEngine()
              .layout(score, scoreFileTuning(options['tuning']), settings)
          : const LayoutEngine().layout(score, settings);
      return renderLayoutToPng(layout, staffSpace: staffSpace, theme: theme);
    }

    File(outPath).writeAsBytesSync(await render());
  });
}

({String family, File file})? _textFontCandidate() {
  final flutterRoot = Platform.environment['FLUTTER_ROOT'];
  final candidates = <({String family, String path})>[
    (family: 'CrispNotationText', path: '/System/Library/Fonts/NewYork.ttf'),
    (family: 'CrispNotationText', path: '/System/Library/Fonts/Times.ttc'),
    (family: 'CrispNotationText', path: '/Library/Fonts/Times New Roman.ttf'),
    (family: 'CrispNotationText', path: '/Library/Fonts/Georgia.ttf'),
    if (flutterRoot != null)
      (
        family: 'Roboto',
        path:
            '$flutterRoot/bin/cache/artifacts/material_fonts/Roboto-Regular.ttf'
      ),
  ];
  for (final candidate in candidates) {
    final file = File(candidate.path);
    if (file.existsSync()) return (family: candidate.family, file: file);
  }
  return null;
}

Future<void> _loadFont(String family, File file) {
  final bytes = file.readAsBytesSync();
  return (FontLoader(family)
        ..addFont(Future.value(ByteData.sublistView(bytes))))
      .load();
}
