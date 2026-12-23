import 'dart:math' as math;

import 'package:crisp_notation_core/crisp_notation_core.dart';
import 'package:flutter/rendering.dart';

import 'theme.dart';

/// Paints a [ScoreLayout]'s primitives onto a canvas — the shared engine
/// behind [StaffView] and [GrandStaffView].
///
/// The painter owns a glyph-painter cache keyed by (glyph, color, scale);
/// call [clearCache] on relayout/theme changes and [dispose] when done.
class LayoutPainter {
  /// Colors and ergonomics.
  CrispNotationTheme theme;

  /// Pixels per staff space.
  double scale;

  /// Ids painted in the theme's highlight color.
  Set<String> highlightedIds;

  /// Per-element ink colors supplied at render time (app-driven note coloring:
  /// out-of-range, right/wrong, hand coloring…). Takes precedence over
  /// [CrispNotationTheme.elementColors]; a highlight still wins over both.
  Map<String, Color> elementColors;

  /// Ids whose primitives are skipped entirely (notehead, stem, flag, beam,
  /// ledger, curve…) — a clean, theme-independent hide for an element the
  /// caller is previewing itself (e.g. a note being dragged). Unlike coloring an
  /// element the background, no ink can bleed through and it works on any font
  /// or staff color.
  Set<String> suppressIds;

  final Map<String, TextPainter> _glyphCache = {};

  /// Creates a painter.
  LayoutPainter({
    required this.theme,
    required this.scale,
    this.highlightedIds = const {},
    this.elementColors = const {},
    this.suppressIds = const {},
  });

  /// The effective color of an element's ink.
  Color colorFor(String? elementId) {
    if (elementId == null) return theme.staffColor;
    if (highlightedIds.contains(elementId)) return theme.highlightColor;
    return elementColors[elementId] ??
        theme.elementColors[elementId] ??
        theme.noteColor;
  }

  /// A laid-out painter for plain text (lyrics, annotations), cached —
  /// [italic] and [bold] as the score states them.
  TextPainter textPainter(String text, Color color, double sizeSpaces,
      {bool italic = false, bool bold = false}) {
    final family = theme.textFontFamily;
    final key = 'txt|$text|${color.toARGB32()}|$sizeSpaces|$family|'
        '$italic|$bold';
    return _glyphCache.putIfAbsent(key, () {
      return TextPainter(
        text: TextSpan(
          text: text,
          style: TextStyle(
            fontFamily: family,
            fontSize: sizeSpaces * scale,
            color: color,
            fontStyle: italic ? FontStyle.italic : FontStyle.normal,
            fontWeight: bold ? FontWeight.bold : FontWeight.normal,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
    });
  }

  /// Paints a page's text [frames], where [origin] is the pixel position of
  /// the content box's top-left: each line hangs from its x by its anchor,
  /// its baseline at its y.
  void paintTextFrames(
      Canvas canvas, Offset origin, List<PositionedTextFrame> frames) {
    for (final frame in frames) {
      for (final line in frame.lines) {
        final painter = textPainter(line.text, theme.staffColor, line.size);
        final baseline =
            painter.computeDistanceToActualBaseline(TextBaseline.alphabetic);
        final dx = switch (line.anchor) {
          TitleAnchor.start => 0.0,
          TitleAnchor.middle => painter.width / 2,
          TitleAnchor.end => painter.width,
        };
        painter.paint(
            canvas,
            origin +
                Offset(line.x * scale - dx,
                    (frame.top + line.y) * scale - baseline));
      }
    }
  }

  static final Set<String> _warnedGlyphs = {};

  static void _warnUnknownGlyph(String name) {
    if (_warnedGlyphs.add(name)) {
      debugPrint('crisp_notation: no SMuFL codepoint for glyph "$name"; '
          'it is not drawn.');
    }
  }

  /// A laid-out text painter for [smuflName] (cached).
  TextPainter glyphPainter(String smuflName, Color color, double glyphScale) {
    final key = '$smuflName|${color.toARGB32()}|$glyphScale';
    return _glyphCache.putIfAbsent(key, () {
      final character = smuflCodepoints[smuflName];
      // A name with no codepoint is drawn as nothing, never thrown: an
      // assert here crashed every debug build that met one glyph the table
      // lacked (staccatissimo, #10). The table now covers all of SMuFL, so
      // this only fires for a misspelt name from an app override.
      if (character == null) _warnUnknownGlyph(smuflName);
      return TextPainter(
        text: TextSpan(
          text: character ?? '',
          style: TextStyle(
            fontFamily: theme.musicFont.family,
            package: theme.musicFont.package,
            // SMuFL convention: font size = 4 x staff space.
            fontSize: 4 * scale * glyphScale,
            color: color,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
    });
  }

  /// Paints one glyph with its origin at the staff-space [position],
  /// where [origin] is the pixel position of staff-space (0, 0).
  void paintGlyph(
    Canvas canvas,
    Offset origin,
    String smuflName,
    math.Point<double> position,
    Color color, {
    double glyphScale = 1.0,
  }) {
    final painter = glyphPainter(smuflName, color, glyphScale);
    final baseline = painter.computeDistanceToActualBaseline(
      TextBaseline.alphabetic,
    );
    canvas.drawText(painter, origin, position, baseline, scale);
  }

  /// Paints every primitive of [layout]. [origin] is the pixel position
  /// of the layout's staff-space (0, 0) — the top staff line's left end.
  void paintLayout(Canvas canvas, Offset origin, ScoreLayout layout) {
    for (final primitive in layout.primitives) {
      if (suppressIds.isNotEmpty &&
          primitive.elementId != null &&
          suppressIds.contains(primitive.elementId)) {
        continue;
      }
      _paintPrimitive(canvas, origin, primitive);
    }
  }

  /// Paints only the primitives owned by [elementId] from [layout], anchored at
  /// [origin] and faded to [opacity] — the live drag preview (C10b). The view
  /// suppresses the element in the main pass and re-draws it here translated to
  /// follow the pointer, so the *real* glyph (stem, accidental, flag, ledgers)
  /// moves, not a stand-in notehead.
  void paintElement(
    Canvas canvas,
    Offset origin,
    ScoreLayout layout,
    String elementId, {
    double opacity = 1.0,
  }) {
    for (final primitive in layout.primitives) {
      if (primitive.elementId != elementId) continue;
      _paintPrimitive(canvas, origin, primitive, opacity: opacity);
    }
  }

  /// Paints one [primitive] anchored at [origin], its ink faded to [opacity]
  /// (1.0 = unchanged). Shared by [paintLayout] and [paintElement].
  void _paintPrimitive(
    Canvas canvas,
    Offset origin,
    LayoutPrimitive primitive, {
    double opacity = 1.0,
  }) {
    Offset at(math.Point<double> p) =>
        origin + Offset(p.x * scale, p.y * scale);
    Color ink(Color c) =>
        opacity >= 1.0 ? c : c.withValues(alpha: c.a * opacity);
    switch (primitive) {
      case GlyphPrimitive():
        paintGlyph(
          canvas,
          origin,
          primitive.smuflName,
          primitive.position,
          ink(colorFor(primitive.elementId)),
          glyphScale: primitive.scale,
        );
      case LinePrimitive():
        final paint = Paint()
          ..color = ink(colorFor(primitive.elementId))
          ..strokeWidth = primitive.thickness * scale;
        if (primitive.round) paint.strokeCap = StrokeCap.round;
        canvas.drawLine(at(primitive.from), at(primitive.to), paint);
      case BeamPrimitive():
        // Beams are note ink even though they are shared across elements.
        final paint = Paint()..color = ink(theme.noteColor);
        final start = at(primitive.start);
        final end = at(primitive.end);
        final half = primitive.thickness / 2 * scale;
        canvas.drawPath(
          Path()
            ..moveTo(start.dx, start.dy - half)
            ..lineTo(end.dx, end.dy - half)
            ..lineTo(end.dx, end.dy + half)
            ..lineTo(start.dx, start.dy + half)
            ..close(),
          paint,
        );
      case TextPrimitive():
        // Anchored by the horizontal center at position.x, alphabetic
        // baseline at position.y (core estimates widths; the real text
        // centers itself here).
        final painter = textPainter(
          primitive.text,
          ink(colorFor(primitive.elementId)),
          primitive.size,
          italic: primitive.italic,
          bold: primitive.bold,
        );
        final baseline = painter.computeDistanceToActualBaseline(
          TextBaseline.alphabetic,
        );
        final anchor = at(primitive.position);
        painter.paint(canvas, anchor - Offset(painter.width / 2, baseline));
      case CurvePrimitive():
        // Ties/slurs are shared note ink, like beams.
        final paint = Paint()
          ..color = ink(theme.noteColor)
          ..style = PaintingStyle.stroke
          ..strokeWidth = primitive.thickness * scale
          ..strokeCap = StrokeCap.round;
        final p0 = at(primitive.start);
        final c1 = at(primitive.control1);
        final c2 = at(primitive.control2);
        final p1 = at(primitive.end);
        canvas.drawPath(
          Path()
            ..moveTo(p0.dx, p0.dy)
            ..cubicTo(c1.dx, c1.dy, c2.dx, c2.dy, p1.dx, p1.dy),
          paint,
        );
    }
  }

  /// Clears the glyph-painter cache (call on relayout or theme change).
  void clearCache() {
    for (final painter in _glyphCache.values) {
      painter.dispose();
    }
    _glyphCache.clear();
  }

  /// Releases resources.
  void dispose() => clearCache();
}

extension on Canvas {
  /// Draws [painter] so the glyph origin lands at [position].
  void drawText(
    TextPainter painter,
    Offset origin,
    math.Point<double> position,
    double baseline,
    double scale,
  ) {
    painter.paint(
      this,
      origin + Offset(position.x * scale, position.y * scale - baseline),
    );
  }
}
