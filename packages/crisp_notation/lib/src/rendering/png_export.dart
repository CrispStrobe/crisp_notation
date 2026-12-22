import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:crisp_notation_core/crisp_notation_core.dart';
import 'package:flutter/rendering.dart';

import 'layout_painter.dart';
import 'theme.dart';

/// Rasterizes a laid-out [layout] to PNG bytes using the Flutter engine.
///
/// This is the raster counterpart to the pure-Dart `scoreToSvg` — it needs
/// `dart:ui`, so it runs inside a Flutter binding (an app, or `flutter test`).
/// The engraving font must already be registered (call [MusicFonts.load] for
/// the theme's [MusicFont], or the
/// test setup) or glyphs render as blank boxes.
///
/// [staffSpace] is the pixel size of one staff space; [theme] colors the ink
/// (highlights via [highlightedIds]); [background] fills the page (pass a
/// transparent color for no fill). Works for both notation
/// ([LayoutEngine]) and tablature ([TabLayoutEngine]) layouts.
Future<Uint8List> renderLayoutToPng(
  ScoreLayout layout, {
  double staffSpace = 12,
  CrispNotationTheme theme = CrispNotationTheme.standard,
  Set<String> highlightedIds = const {},
  Color background = const Color(0xFFFFFFFF),
}) async {
  final width = (layout.width * staffSpace).ceil().clamp(1, 1 << 20);
  final height = (layout.height * staffSpace).ceil().clamp(1, 1 << 20);

  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  if (background.a > 0) {
    canvas.drawRect(
      Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
      Paint()..color = background,
    );
  }

  final painter = LayoutPainter(
    theme: theme,
    scale: staffSpace,
    highlightedIds: highlightedIds,
  );
  painter.paintLayout(canvas, Offset(0, -layout.top * staffSpace), layout);
  painter.dispose();

  final picture = recorder.endRecording();
  try {
    final image = await picture.toImage(width, height);
    try {
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      if (data == null) {
        throw StateError('failed to encode PNG');
      }
      return data.buffer.asUint8List();
    } finally {
      image.dispose();
    }
  } finally {
    picture.dispose();
  }
}

/// Stacks score layouts, such as lines of chant, into one PNG image.
Future<Uint8List> renderScoreLinesToPng(
  List<ScoreLayout> lines, {
  double staffSpace = 12,
  double lineGap = 2,
  CrispNotationTheme theme = CrispNotationTheme.standard,
  Color background = const Color(0xFFFFFFFF),
}) async {
  var width = 0.0;
  var height = 0.0;
  for (final line in lines) {
    if (line.width > width) width = line.width;
    height += line.height + lineGap;
  }
  if (lines.isNotEmpty) height -= lineGap;
  return _rasterize(
      (width * staffSpace).ceil().clamp(1, 1 << 20),
      (height * staffSpace).ceil().clamp(1, 1 << 20),
      background, (canvas, painter) {
    var y = 0.0;
    for (final line in lines) {
      painter.paintLayout(canvas, Offset(0, (y - line.top) * staffSpace), line);
      y += line.height + lineGap;
    }
  }, theme, staffSpace, const {});
}

/// Rasterizes a laid-out [GrandStaffLayout] (two staves) to PNG bytes — the
/// raster counterpart to `grandStaffToSvg`. The upper and lower staves are
/// stacked [GrandStaffLayout.staffGap] spaces apart, sharing the same painter,
/// so a recognized/imported grand staff renders both staves. Parameters match
/// [renderLayoutToPng].
Future<Uint8List> renderGrandStaffLayoutToPng(
  GrandStaffLayout layout, {
  double staffSpace = 12,
  CrispNotationTheme theme = CrispNotationTheme.standard,
  Set<String> highlightedIds = const {},
  Color background = const Color(0xFFFFFFFF),
}) async {
  final width = (layout.width * staffSpace).ceil().clamp(1, 1 << 20);
  final height = (layout.height * staffSpace).ceil().clamp(1, 1 << 20);

  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  if (background.a > 0) {
    canvas.drawRect(
      Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
      Paint()..color = background,
    );
  }

  final painter = LayoutPainter(
    theme: theme,
    scale: staffSpace,
    highlightedIds: highlightedIds,
  );
  // Same stacking as grandStaffToSvg: shift the upper ink top to y = 0, and the
  // lower staff's top line to (upper bottom line = 4) + staffGap below it.
  painter.paintLayout(
      canvas, Offset(0, -layout.upper.top * staffSpace), layout.upper);
  painter.paintLayout(
      canvas,
      Offset(0, (4 - layout.upper.top + layout.staffGap) * staffSpace),
      layout.lower);
  painter.dispose();

  final picture = recorder.endRecording();
  try {
    final image = await picture.toImage(width, height);
    try {
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      if (data == null) {
        throw StateError('failed to encode PNG');
      }
      return data.buffer.asUint8List();
    } finally {
      image.dispose();
    }
  } finally {
    picture.dispose();
  }
}

/// Rasterizes a laid-out [StaffSystemLayout] (N staves) to PNG bytes — the
/// raster counterpart to `staffSystemToSvg`. The staves are stacked
/// [StaffSystemLayout.staffGap] spaces apart and the systemic barlines are
/// connected through each [BarlineGroup] (breaking between groups), so an
/// imported multi-part score renders every part. Parameters match
/// [renderLayoutToPng].
Future<Uint8List> renderStaffSystemLayoutToPng(
  StaffSystemLayout layout, {
  double staffSpace = 12,
  CrispNotationTheme theme = CrispNotationTheme.standard,
  Set<String> highlightedIds = const {},
  Color background = const Color(0xFFFFFFFF),
}) async {
  final width = (layout.width * staffSpace).ceil().clamp(1, 1 << 20);
  final height = (layout.height * staffSpace).ceil().clamp(1, 1 << 20);
  return _rasterize(width, height, background, (canvas, painter) {
    // Shift the whole system so its top-most ink sits at y = 0.
    _paintStaffSystem(canvas, painter, layout, 0, staffSpace, theme.staffColor);
  }, theme, staffSpace, highlightedIds);
}

/// Rasterizes a line-broken [StaffSystemSystems] (a multi-part document) to PNG
/// bytes — the raster counterpart to `staffSystemSystemsToSvg`. Each system is
/// stacked [systemGap] staff-spaces below the previous one. Parameters match
/// [renderLayoutToPng].
Future<Uint8List> renderStaffSystemSystemsToPng(
  StaffSystemSystems wrapped, {
  double staffSpace = 12,
  double systemGap = 8,
  double leftMargin = 0,
  bool showInstrumentLabels = false,
  bool showSystemMeasureNumbers = false,
  bool showTitle = false,
  CrispNotationTheme theme = CrispNotationTheme.standard,
  Set<String> highlightedIds = const {},
  Color background = const Color(0xFFFFFFFF),
}) async {
  final metadata = _firstMetadata(wrapped);
  final titleTop = showTitle ? _titleBlockHeight(metadata) : 0.0;
  final width =
      ((wrapped.maxWidth + leftMargin) * staffSpace).ceil().clamp(1, 1 << 20);
  final height = ((titleTop + wrapped.heightWith(systemGap)) * staffSpace)
      .ceil()
      .clamp(1, 1 << 20);
  return _rasterize(width, height, background, (canvas, painter) {
    if (titleTop > 0) {
      _paintTitleBlock(canvas, metadata, staffSpace, leftMargin,
          wrapped.maxWidth, theme.staffColor, theme.textFontFamily);
    }
    var y = titleTop * staffSpace;
    for (var i = 0; i < wrapped.systems.length; i++) {
      final system = wrapped.systems[i];
      if (showInstrumentLabels && i == 0 && leftMargin > 0) {
        _paintInstrumentLabels(canvas, system.layout, y, staffSpace, leftMargin,
            theme.staffColor, theme.textFontFamily);
      }
      if (showSystemMeasureNumbers && i > 0) {
        _paintSystemMeasureNumber(canvas, system, y, staffSpace, leftMargin,
            theme.staffColor, theme.textFontFamily);
      }
      canvas.save();
      canvas.translate(leftMargin * staffSpace, 0);
      _paintStaffSystem(
          canvas, painter, system.layout, y, staffSpace, theme.staffColor);
      canvas.restore();
      y += (system.layout.height + systemGap) * staffSpace;
    }
  }, theme, staffSpace, highlightedIds);
}

ScoreMetadata _firstMetadata(StaffSystemSystems wrapped) {
  if (wrapped.systems.isEmpty ||
      wrapped.systems.first.layout.source.staves.isEmpty) {
    return const ScoreMetadata();
  }
  return wrapped.systems.first.layout.source.staves.first.metadata;
}

double _titleBlockHeight(ScoreMetadata metadata) {
  final hasTitle = metadata.title?.trim().isNotEmpty ?? false;
  final hasComposer = metadata.composer?.trim().isNotEmpty ?? false;
  if (!hasTitle && !hasComposer) return 0;
  final titleLines = _metadataLines(metadata.title);
  return 3.2 + titleLines.length * 1.25 + (hasComposer ? 1.3 : 0);
}

List<String> _metadataLines(String? text) => (text ?? '')
    .split('\n')
    .map((line) => line.trim())
    .where((line) => line.isNotEmpty)
    .toList();

void _paintTitleBlock(
  Canvas canvas,
  ScoreMetadata metadata,
  double staffSpace,
  double leftMargin,
  double maxWidth,
  Color color,
  String? fontFamily,
) {
  final titleLines = _metadataLines(metadata.title);
  final composerLines = _metadataLines(metadata.composer);
  final pageWidth = (leftMargin + maxWidth) * staffSpace;
  final centerX = pageWidth / 2;
  var y = 1.8 * staffSpace;
  for (var i = 0; i < titleLines.length; i++) {
    _paintText(
      canvas,
      titleLines[i],
      Offset(centerX, y),
      (i == 0 ? 1.55 : 1.05) * staffSpace,
      color,
      fontFamily,
      align: TextAlign.center,
      fontWeight: i == 0 ? FontWeight.w600 : FontWeight.w400,
    );
    y += (i == 0 ? 1.45 : 1.25) * staffSpace;
  }
  if (composerLines.isNotEmpty) {
    y += 0.35 * staffSpace;
    for (final line in composerLines) {
      _paintText(
        canvas,
        line,
        Offset(pageWidth, y),
        0.9 * staffSpace,
        color,
        fontFamily,
        align: TextAlign.right,
      );
      y += 1.05 * staffSpace;
    }
  }
}

void _paintText(Canvas canvas, String text, Offset position, double fontSize,
    Color color, String? fontFamily,
    {TextAlign align = TextAlign.left,
    FontWeight fontWeight = FontWeight.w400}) {
  final painter = TextPainter(
    text: TextSpan(
      text: text,
      style: TextStyle(
        color: color,
        fontSize: fontSize,
        fontFamily: fontFamily,
        fontWeight: fontWeight,
      ),
    ),
    textAlign: align,
    textDirection: TextDirection.ltr,
  )..layout();
  final dx = switch (align) {
    TextAlign.right || TextAlign.end => position.dx - painter.width,
    TextAlign.center => position.dx - painter.width / 2,
    _ => position.dx,
  };
  canvas.save();
  canvas.translate(dx, position.dy - painter.height / 2);
  painter.paint(canvas, Offset.zero);
  canvas.restore();
}

void _paintInstrumentLabels(
  Canvas canvas,
  StaffSystemLayout layout,
  double baseY,
  double staffSpace,
  double leftMargin,
  Color color,
  String? fontFamily,
) {
  var start = 0;
  while (start < layout.source.staves.length) {
    final label = layout.source.staves[start].metadata.instrument;
    if (label == null || label.trim().isEmpty) {
      start++;
      continue;
    }
    var end = start;
    while (end + 1 < layout.source.staves.length &&
        layout.source.staves[end + 1].metadata.instrument == label) {
      end++;
    }
    final top = layout.staffTop(start);
    final bottom = layout.staffTop(end) + 4;
    _paintText(
      canvas,
      label,
      Offset((leftMargin - 1.0) * staffSpace,
          baseY + ((top + bottom) / 2 - layout.top) * staffSpace),
      1.1 * staffSpace,
      color,
      fontFamily,
      align: TextAlign.right,
    );
    start = end + 1;
  }
}

void _paintSystemMeasureNumber(
  Canvas canvas,
  StaffSystemSystem system,
  double baseY,
  double staffSpace,
  double leftMargin,
  Color color,
  String? fontFamily,
) {
  final layout = system.layout;
  // A system that opens on a pickup has no number.
  final number = system.firstBarNumber;
  if (number == null) return;
  _paintText(
    canvas,
    '$number',
    Offset((leftMargin + 0.5) * staffSpace,
        baseY + (layout.staffTop(0) - layout.top - 1.0) * staffSpace),
    0.9 * staffSpace,
    color,
    fontFamily,
  );
}

/// Paints one [layout]'s staves at [baseY] px (its top-most ink lands there),
/// then the systemic barlines connected through each group — the raster twin of
/// the SVG `_emitStaffSystem`.
void _paintStaffSystem(Canvas canvas, LayoutPainter painter,
    StaffSystemLayout layout, double baseY, double staffSpace, Color color) {
  for (var i = 0; i < layout.staves.length; i++) {
    final offsetY = baseY + (layout.staffTop(i) - layout.top) * staffSpace;
    painter.paintLayout(canvas, Offset(0, offsetY), layout.staves[i]);
  }
  final spans = layout.barlineSpans;
  final xs = layout.barlineXs;
  if (spans.isEmpty || xs.isEmpty) return;
  final paint = Paint()
    ..color = color
    ..strokeWidth = 0.16 * staffSpace;
  for (final x in xs) {
    for (final span in spans) {
      canvas.drawLine(
        Offset(x * staffSpace, baseY + (span.top - layout.top) * staffSpace),
        Offset(x * staffSpace, baseY + (span.bottom - layout.top) * staffSpace),
        paint,
      );
    }
  }
}

/// Records [paint] onto a [width]×[height] canvas (filled with [background])
/// and encodes it to PNG bytes.
Future<Uint8List> _rasterize(
  int width,
  int height,
  Color background,
  void Function(Canvas canvas, LayoutPainter painter) paint,
  CrispNotationTheme theme,
  double staffSpace,
  Set<String> highlightedIds,
) async {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  if (background.a > 0) {
    canvas.drawRect(
      Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
      Paint()..color = background,
    );
  }
  final painter = LayoutPainter(
    theme: theme,
    scale: staffSpace,
    highlightedIds: highlightedIds,
  );
  paint(canvas, painter);
  painter.dispose();

  final picture = recorder.endRecording();
  try {
    final image = await picture.toImage(width, height);
    try {
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      if (data == null) {
        throw StateError('failed to encode PNG');
      }
      return data.buffer.asUint8List();
    } finally {
      image.dispose();
    }
  } finally {
    picture.dispose();
  }
}
