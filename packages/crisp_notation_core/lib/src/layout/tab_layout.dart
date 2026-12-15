/// Tablature layout: renders a [Score]'s pitches as fret numbers on an
/// N-line string staff, using a [Tuning]. Produces the same [ScoreLayout]
/// primitives as the notation engine, so the Flutter renderer and the
/// interaction layer work unchanged.
///
/// This is a parallel notation mode: each note's pitch is assigned to a
/// (string, fret) on the tuning — a chord's tones to distinct strings, so two
/// never collide on one line — drawn as a digit centered on its string line
/// (the line is broken behind the digit). Rhythm is shown with
/// separate stems, flags and beams for each voice. Voices share columns at
/// matching onsets. The first voice's rhythm sits below the staff.
library;

import 'dart:math';

import '../model/element.dart';
import '../model/measure.dart';
import '../model/score.dart';
import '../smufl/glyph_names.dart';
import '../smufl/smufl_metadata.dart';
import '../tablature/chord_diagram.dart';
import '../theory/duration.dart';
import '../theory/fraction.dart';
import '../theory/pitch.dart';
import '../theory/time_signature.dart';
import '../theory/tuning.dart';
import 'barline_pen.dart';
import 'layout_settings.dart';
import 'score_layout.dart';

part 'tab_techniques.dart';

/// One voice’s rhythmic event, with its x, duration and measure onset.
class _Col {
  final double x;
  final NoteDuration duration;
  final Fraction onset;
  final bool isRest;
  _Col(this.x, this.duration, this.onset, this.isRest);
}

/// Lays out a [Score] as tablature for a [Tuning].
class TabLayoutEngine {
  /// Creates a tab layout engine.
  const TabLayoutEngine();

  /// Vertical distance between adjacent string lines, in staff spaces.
  static const double lineGap = 1.5;

  /// Em size of a fret digit, in staff spaces.
  static const double fretSize = 1.4;

  /// Lays [score] out as tablature for [tuning].
  ///
  /// [capo] (default 0) clamps the nut up that many frets: the shown numbers
  /// become relative to the capo and a "capo N" label is drawn. [showTuning]
  /// draws each open string's note letter in a gutter on the left.
  ///
  /// [leadingWidth] sets the x of the first measure (a minimum). [barlineXs],
  /// if given, pins each measure's barline to that **absolute** x — so a tab
  /// staff can be aligned barline-for-barline with a paired notation staff even
  /// though the two engines use different inter-measure gaps (see
  /// `layoutNotationTab`).
  ScoreLayout layout(
    Score score,
    Tuning tuning,
    LayoutSettings settings, {
    int capo = 0,
    bool showTuning = false,
    double? leadingWidth,
    List<double>? barlineXs,
    bool finalBarline = true,
  }) {
    final n = tuning.stringCount;
    final s = settings;
    final meta = s.metadata;
    final primitives = <LayoutPrimitive>[];
    final regions = <ElementRegion>[];
    final measureRegions = <MeasureRegion>[];
    final breaks = List.generate(n, (_) => <(double, double)>[]);
    final measureCols = <(TimeSignature?, List<List<_Col>>)>[];
    // note id -> (x, y) of its (first) fret digit, for slide/legato spans.
    final anchor = <String, (double, double)>{};
    // Per-note fret-digit overrides: dead notes show "x", ghost notes "(n)".
    final noteStyle = {for (final m in score.tabNoteMarks) m.noteId: m.style};
    // Per-note string pinning (overrides lowest-fret placement).
    final voicing = {for (final v in score.tabVoicings) v.noteId: v.strings};
    // A capo shifts every open string up, so frets read relative to it.
    final effTuning = capo <= 0
        ? tuning
        : Tuning([
            for (final p in tuning.strings) _shiftPitch(p, capo),
          ], name: tuning.name);

    double yOfString(int i) => i * lineGap;
    final bottomY = (n - 1) * lineGap;

    // A left gutter for the per-string note letters, when requested.
    final gutter = showTuning ? 1.3 : 0.0;
    if (showTuning) {
      for (var i = 0; i < n; i++) {
        primitives.add(TextPrimitive(
          _noteLetter(tuning.strings[i]),
          Point(gutter * 0.45, yOfString(i) + 0.32 * fretSize),
          size: fretSize,
        ));
      }
    }
    if (capo > 0) {
      primitives.add(TextPrimitive(
        'capo $capo',
        Point(gutter + 1.0, -1.2),
        size: 1.1,
      ));
    }

    final clefGlyph =
        n <= 4 ? SmuflGlyph.fourStringTabClef : SmuflGlyph.sixStringTabClef;
    final clefBox = meta.bBoxOf(clefGlyph);
    var x = 0.5 + gutter;
    final clefBaseline = bottomY / 2 + (clefBox.neY + clefBox.swY) / 2;
    primitives.add(GlyphPrimitive(clefGlyph, Point(x, clefBaseline)));
    x += clefBox.width + 1.2;
    // Align the first measure with a paired staff's leading, when asked.
    if (leadingWidth != null) x = max(x, leadingWidth);

    // Barlines and repeat signs as the notation staff draws them, at the
    // tab staff's height; repeat dots sit a string space either side of the
    // middle.
    final dotBox = meta.bBoxOf(SmuflGlyph.repeatDot);
    final pen = BarlinePen(
      s,
      top: 0,
      bottom: bottomY,
      line: (x, y0, y1, thickness, {round = false}) => primitives.add(
          LinePrimitive(Point(x, y0), Point(x, y1),
              thickness: thickness, round: round)),
      dots: (x) {
        for (final y in [bottomY / 2 - lineGap, bottomY / 2 + lineGap]) {
          primitives.add(GlyphPrimitive(SmuflGlyph.repeatDot,
              Point(x - dotBox.swX, y + (dotBox.neY + dotBox.swY) / 2)));
        }
        return dotBox.width;
      },
    );

    var meter = score.timeSignature;
    for (var m = 0; m < score.measures.length; m++) {
      final measure = score.measures[m];
      meter = measure.timeChange ?? meter;
      if (measure.startRepeat) x = pen.startRepeat(x);
      final startX = x;
      final cols = List.generate(4, (_) => <_Col>[]);
      final events = <Fraction, List<(int, MusicElement)>>{};
      var voiceCount = 0;
      var barEnd = Fraction.zero;
      for (var voice = 0; voice < cols.length; voice++) {
        final lane = measure.voiceAt(voice);
        if (lane.isEmpty) continue;
        voiceCount++;
        var onset = Fraction.zero;
        for (final (index, element) in lane.indexed) {
          (events[onset] ??= []).add((voice, element));
          onset += measure.effectiveDurationAt(index, voice: voice);
        }
        if (onset > barEnd) barEnd = onset;
      }
      final severalVoices = voiceCount > 1;
      final onsets = events.keys.toList()..sort();
      for (final (index, onset) in onsets.indexed) {
        final column = events[onset]!;
        final stringRightEdges = <int, double>{};
        var columnRight = x;
        for (final (voice, element) in column) {
          if (element is! NoteElement) {
            cols[voice].add(_Col(x, element.duration, onset, true));
            continue;
          }
          final placement =
              _placeChord(element.pitches, effTuning, voicing[element.id]);
          final digits = [
            for (final (string, fret) in placement.nonNulls)
              (
                string: string,
                text: switch (noteStyle[element.id]) {
                  TabNoteStyle.dead => 'x',
                  TabNoteStyle.ghost => '($fret)',
                  final style? when isHarmonicStyle(style) => '<$fret>',
                  _ => '$fret',
                }
              ),
          ];
          var noteX = x;
          for (final digit in digits) {
            if (stringRightEdges[digit.string] case final right?) {
              noteX = max(noteX, right + 0.3 + _digitHalfWidth(digit.text));
            }
          }
          cols[voice].add(_Col(noteX, element.duration, onset, false));
          var left = double.infinity;
          var right = -double.infinity;
          var top = double.infinity;
          var bottom = -double.infinity;
          // Grace notes: small fret digits crammed into the gap just left of the
          // principal note, each connected to it by a legato arc (a slash marks
          // an acciaccatura). Drawn before the principal so its arc can reach the
          // principal's string once placed.
          final grace = _layoutGrace(
              primitives, breaks, element, effTuning, noteX, yOfString, s);
          if (grace != null) left = min(left, grace.$1);
          double? mainY;
          for (final (:string, :text) in digits) {
            final halfW = _digitHalfWidth(text);
            final y = yOfString(string);
            mainY ??= y;
            primitives.add(TextPrimitive(
              text,
              Point(noteX, y + 0.32 * fretSize),
              size: fretSize,
              elementId: element.id,
            ));
            breaks[string].add((noteX - halfW - 0.1, noteX + halfW + 0.1));
            stringRightEdges[string] = noteX + halfW;
            left = min(left, noteX - halfW);
            right = max(right, noteX + halfW);
            top = min(top, y - 0.65);
            bottom = max(bottom, y + 0.65);
            if (element.id != null) {
              anchor.putIfAbsent(element.id!, () => (noteX, y));
            }
          }
          // A legato arc from the nearest grace up to the principal note.
          if (grace != null && mainY != null) {
            final (gx, gy) = (grace.$2, grace.$3);
            final topY = min(gy, mainY) - 1.0;
            primitives.add(CurvePrimitive(
              Point(gx + 0.15, gy - 0.5),
              Point(gx + 0.15, topY),
              Point(noteX - 0.3, topY),
              Point(noteX - 0.3, mainY - 0.5),
              thickness: 0.1,
            ));
          }
          // Artificial / pinch / tapped / semi / feedback harmonics keep the
          // angle-bracketed fret but add a small label above the column.
          final hLabel = harmonicLabel(noteStyle[element.id]);
          if (hLabel != null && left.isFinite) {
            primitives.add(TextPrimitive(
              hLabel,
              Point(noteX, -0.6),
              size: 1.0,
              elementId: element.id,
            ));
          }
          columnRight = max(columnRight, right);
          if (element.id != null && left.isFinite) {
            regions.add(ElementRegion(
              element.id!,
              severalVoices && top.isFinite
                  ? Rectangle(left, top, right - left, bottom - top)
                  : Rectangle(left, -0.3, right - left, bottomY + 3.6),
            ));
          }
        }
        if (severalVoices) {
          final end = index + 1 < onsets.length ? onsets[index + 1] : barEnd;
          x = max(x + _advance((end - onset).toDouble(), s), columnRight + 1);
        } else {
          x += _advance(column.single.$2.duration.toFraction().toDouble(), s);
        }
      }
      measureCols.add((meter, cols));
      x = max(x, startX + 2.0);
      // Pin the barline to the paired staff's absolute position, when asked.
      if (barlineXs != null && m < barlineXs.length) {
        x = max(x, barlineXs[m]);
      }
      measureRegions.add(MeasureRegion(m, startX: startX, endX: x));
      final last = m == score.measures.length - 1;
      if (measure.endRepeat) {
        x = pen.endRepeat(x);
      } else if (!last && !score.measures[m + 1].startRepeat) {
        x = pen.barline(measure.barline, x);
      }
    }

    // The closing barline, as the notation staff closes (see its
    // `_addFinalBarline`): an end repeat closes on its own, an explicit
    // style is drawn as asked, otherwise thin + thick (or thin, mid-piece).
    final lastMeasure = score.measures.lastOrNull;
    final double width;
    if (lastMeasure == null) {
      width = x;
    } else if (lastMeasure.endRepeat) {
      width = x - s.barlineGap;
    } else {
      final style = lastMeasure.barline != BarlineStyle.normal
          ? lastMeasure.barline
          : finalBarline
              ? BarlineStyle.finalBar
              : BarlineStyle.normal;
      final (lead, inkWidth) = pen.ink(style);
      pen.barline(style, x);
      width = style == BarlineStyle.none ? x : x + lead + inkWidth;
    }

    // Slides (reuse `Score.glissandos`): a diagonal line between the two frets.
    for (final gliss in score.glissandos) {
      final a = anchor[gliss.startId];
      final b = anchor[gliss.endId];
      if (a == null || b == null) continue;
      primitives.add(LinePrimitive(
        Point(a.$1 + 0.5, a.$2 + 0.1),
        Point(b.$1 - 0.5, b.$2 - 0.1),
        thickness: 0.16,
      ));
    }

    // String bends: an upward arrow from the fret with the amount label, or a
    // multi-segment contour (bend-release / prebend) when points are given.
    for (final bend in score.bends) {
      final at = anchor[bend.noteId];
      if (at == null) continue;
      if (bend.points.isNotEmpty) {
        _layoutContour(primitives, at.$1, at.$2, bend.points);
        continue;
      }
      final (bx, by) = at;
      final rise = 1.4 + bend.steps.clamp(0.25, 3.0) * 0.7;
      final tipX = bx + 1.3;
      final tipY = by - 0.5 - rise;
      // Curved rise from the fret up to the arrow tip.
      primitives.add(CurvePrimitive(
        Point(bx + 0.45, by - 0.4),
        Point(tipX, by - 0.4),
        Point(tipX, by - 0.4),
        Point(tipX, tipY + 0.35),
        thickness: 0.13,
      ));
      // Arrowhead.
      primitives.add(LinePrimitive(
          Point(tipX, tipY), Point(tipX - 0.28, tipY + 0.5),
          thickness: 0.13));
      primitives.add(LinePrimitive(
          Point(tipX, tipY), Point(tipX + 0.28, tipY + 0.5),
          thickness: 0.13));
      // Amount label above the tip.
      primitives.add(TextPrimitive(
        _bendLabel(bend.steps),
        Point(tipX, tipY - 0.25),
        size: 1.1,
      ));
    }

    // Vibrato: a horizontal wavy line above the fret.
    for (final vibrato in score.vibratos) {
      final at = anchor[vibrato.noteId];
      if (at == null) continue;
      _layoutVibrato(primitives, at.$1, at.$2, vibrato.wide);
    }

    // Tapping: a "T" above the fret.
    for (final tap in score.taps) {
      final at = anchor[tap.noteId];
      if (at == null) continue;
      primitives.add(TextPrimitive('T', Point(at.$1, at.$2 - 1.0), size: 1.1));
    }

    // Tremolo bar (whammy): a V above the fret with the dip amount, or a
    // dip/dive/return contour when points are given.
    for (final tb in score.tremoloBars) {
      final at = anchor[tb.noteId];
      if (at == null) continue;
      if (tb.points.isNotEmpty) {
        _layoutContour(primitives, at.$1, at.$2, tb.points);
        continue;
      }
      _layoutTremoloBar(primitives, at.$1, at.$2, tb.steps);
    }

    // Right-hand fingering (p-i-m-a): the letter below the fret.
    for (final f in score.tabFingerings) {
      final at = anchor[f.noteId];
      if (at == null) continue;
      primitives.add(
          TextPrimitive(f.finger.label, Point(at.$1, at.$2 + 1.2), size: 1.0));
    }

    // Slap / pop (bass): "S" (slap) or "P" (pop) above the fret.
    for (final sp in score.slapPops) {
      final at = anchor[sp.noteId];
      if (at == null) continue;
      primitives.add(TextPrimitive(
          sp.pop ? 'P' : 'S', Point(at.$1, at.$2 - 1.0),
          size: 1.1));
    }

    // Tremolo picking: short slashes stacked above the fret.
    for (final tp in score.tremoloPickings) {
      final at = anchor[tp.noteId];
      if (at == null) continue;
      var slashY = at.$2 - 0.9;
      for (var i = 0; i < tp.strokes; i++) {
        primitives.add(LinePrimitive(
          Point(at.$1 - 0.35, slashY + 0.3),
          Point(at.$1 + 0.35, slashY - 0.3),
          thickness: s.beamThickness,
        ));
        slashY -= 0.55;
      }
    }

    // Ornaments and articulations reuse the notation model, drawn above the
    // fret (trill/mordent/turn, staccato/accent/marcato/tenuto/fermata).
    const tabArticulations = {
      Articulation.staccato,
      Articulation.accent,
      Articulation.marcato,
      Articulation.tenuto,
      Articulation.fermata,
    };
    for (final measure in score.measures) {
      for (final el in measure.voices.expand((voice) => voice)) {
        if (el is! NoteElement || el.id == null) continue;
        final at = anchor[el.id];
        if (at == null) continue;
        var markY = at.$2 - 1.4;
        if (el.ornament != null) {
          _glyphAbove(primitives, SmuflGlyph.ornamentGlyph(el.ornament!), at.$1,
              markY, meta);
          markY -= 1.2;
        }
        for (final art in el.articulations) {
          if (!tabArticulations.contains(art)) continue;
          _glyphAbove(
              primitives,
              SmuflGlyph.articulationGlyph(art, above: true),
              at.$1,
              markY,
              meta);
          markY -= 0.9;
        }
      }
    }

    // Rasgueado: a downward strum arrow just left of the note, with an optional
    // finger-pattern label above.
    for (final r in score.rasgueados) {
      final at = anchor[r.noteId];
      if (at == null) continue;
      final ax = at.$1 - 0.5;
      primitives.add(LinePrimitive(Point(ax, -0.3), Point(ax, bottomY + 0.4),
          thickness: s.stemThickness));
      primitives.add(LinePrimitive(
          Point(ax, bottomY + 0.4), Point(ax - 0.25, bottomY - 0.05),
          thickness: s.stemThickness));
      primitives.add(LinePrimitive(
          Point(ax, bottomY + 0.4), Point(ax + 0.25, bottomY - 0.05),
          thickness: s.stemThickness));
      if (r.pattern != null) {
        primitives.add(TextPrimitive(
          r.pattern!,
          Point(at.$1, -0.9),
          size: 1.0,
          elementId: r.noteId,
        ));
      }
    }

    // Golpe: a small cross ("×") above the fret — a tap on the body.
    for (final g in score.golpes) {
      final at = anchor[g.noteId];
      if (at == null) continue;
      final (gx, gy) = at;
      final cy = gy - 1.1;
      primitives.add(LinePrimitive(
          Point(gx - 0.26, cy - 0.26), Point(gx + 0.26, cy + 0.26),
          thickness: 0.14));
      primitives.add(LinePrimitive(
          Point(gx - 0.26, cy + 0.26), Point(gx + 0.26, cy - 0.26),
          thickness: 0.14));
    }

    // Wah pedal: "o" (open) or "+" (closed) above the fret.
    for (final w in score.wahs) {
      final at = anchor[w.noteId];
      if (at == null) continue;
      primitives.add(TextPrimitive(
        w.open ? 'o' : '+',
        Point(at.$1, at.$2 - 1.0),
        size: 1.1,
        elementId: w.noteId,
      ));
    }

    // Volume fade (swell): a growing (fade-in) or shrinking (fade-out) wedge
    // above the staff, from the first note to the last.
    for (final f in score.fades) {
      final a = anchor[f.startId];
      final b = anchor[f.endId];
      if (a == null || b == null) continue;
      final x1 = a.$1 - 0.4;
      final x2 = b.$1 + 0.4;
      const midY = -1.3;
      const spread = 0.5;
      // Fade-in opens toward the right (apex at the left); fade-out reverses.
      final (double apexX, double openX) = f.out ? (x2, x1) : (x1, x2);
      primitives.add(LinePrimitive(
          Point(apexX, midY), Point(openX, midY - spread),
          thickness: 0.12));
      primitives.add(LinePrimitive(
          Point(apexX, midY), Point(openX, midY + spread),
          thickness: 0.12));
    }

    // Slide into / out of a single note: a short diagonal at the fret digit.
    // "In" slides approach from the left; "out" slides leave to the right.
    for (final sl in score.slideInOuts) {
      final at = anchor[sl.noteId];
      if (at == null) continue;
      final (nx, ny) = at;
      final cy = ny + 0.15; // roughly the digit centre
      final (Point<double> from, Point<double> to) = switch (sl.direction) {
        SlideInOut.inFromBelow => (
            Point(nx - 0.95, cy + 0.55),
            Point(nx - 0.35, cy - 0.35)
          ),
        SlideInOut.inFromAbove => (
            Point(nx - 0.95, cy - 0.85),
            Point(nx - 0.35, cy - 0.05)
          ),
        SlideInOut.outUpward => (
            Point(nx + 0.35, cy - 0.05),
            Point(nx + 0.95, cy - 0.85)
          ),
        SlideInOut.outDownward => (
            Point(nx + 0.35, cy - 0.35),
            Point(nx + 0.95, cy + 0.55)
          ),
      };
      primitives.add(LinePrimitive(from, to, thickness: 0.14));
    }

    // Pick-stroke direction: a downstroke (⊓) or upstroke (∨) above the fret.
    for (final ps in score.pickStrokes) {
      final at = anchor[ps.noteId];
      if (at == null) continue;
      final (nx, ny) = at;
      final topY = ny - 1.15;
      if (ps.up) {
        // ∨ — open-bottom vee.
        primitives.add(LinePrimitive(
            Point(nx - 0.28, topY), Point(nx, topY + 0.55),
            thickness: 0.13));
        primitives.add(LinePrimitive(
            Point(nx, topY + 0.55), Point(nx + 0.28, topY),
            thickness: 0.13));
      } else {
        // ⊓ — two legs joined by a top bar.
        primitives.add(LinePrimitive(
            Point(nx - 0.28, topY + 0.55), Point(nx - 0.28, topY),
            thickness: 0.13));
        primitives.add(LinePrimitive(
            Point(nx - 0.28, topY), Point(nx + 0.28, topY),
            thickness: 0.13));
        primitives.add(LinePrimitive(
            Point(nx + 0.28, topY), Point(nx + 0.28, topY + 0.55),
            thickness: 0.13));
      }
    }

    // Arpeggio / brush: a wavy vertical line through the strings at the chord,
    // with an arrowhead giving the roll direction (up = low→high).
    for (final measure in score.measures) {
      for (final el in measure.voices.expand((voice) => voice)) {
        if (el is! NoteElement || el.arpeggio == null || el.id == null) {
          continue;
        }
        final at = anchor[el.id];
        if (at == null) continue;
        _layoutArpeggio(
            primitives, at.$1 - 0.6, -0.2, bottomY + 0.2, el.arpeggio!);
      }
    }

    // Chord diagrams placed above the staff over their note.
    for (final placed in score.chordDiagrams) {
      final at = anchor[placed.elementId];
      if (at == null) continue;
      final (prims, _, _, _, _) = placeChordDiagram(placed.diagram, s,
          centerX: at.$1, bottomY: -1.6, scale: placed.scale);
      primitives.addAll(prims);
    }

    // Palm mute / let ring: a labelled dashed bracket above the staff.
    for (final pm in score.palmMutes) {
      final a = anchor[pm.startId];
      final b = anchor[pm.endId];
      if (a == null || b == null) continue;
      _layoutTextBracket(primitives, 'P.M.', a.$1, b.$1, s);
    }
    for (final lr in score.letRings) {
      final a = anchor[lr.startId];
      final b = anchor[lr.endId];
      if (a == null || b == null) continue;
      _layoutTextBracket(primitives, 'let ring', a.$1, b.$1, s);
    }

    // Hammer-on / pull-off (reuse `Score.slurs`): a small arc above the frets.
    for (final slur in score.slurs) {
      final a = anchor[slur.startId];
      final b = anchor[slur.endId];
      if (a == null || b == null) continue;
      final topY = min(a.$2, b.$2) - 1.1;
      primitives.add(CurvePrimitive(
        Point(a.$1 + 0.3, a.$2 - 0.6),
        Point(a.$1 + 0.3, topY),
        Point(b.$1 - 0.3, topY),
        Point(b.$1 - 0.3, b.$2 - 0.6),
        thickness: 0.12,
      ));
    }

    // String lines, broken behind any digits (starting after the gutter).
    for (var i = 0; i < n; i++) {
      final y = yOfString(i);
      final ranges = [...breaks[i]]..sort((a, b) => a.$1.compareTo(b.$1));
      var cursor = gutter;
      for (final (bl, br) in ranges) {
        if (bl > cursor) {
          primitives.insert(
              0,
              LinePrimitive(Point(cursor, y), Point(bl, y),
                  thickness: s.staffLineThickness));
        }
        cursor = max(cursor, br);
      }
      if (cursor < width) {
        primitives.insert(
            0,
            LinePrimitive(Point(cursor, y), Point(width, y),
                thickness: s.staffLineThickness));
      }
    }

    // Vertical ink bounds. Technique marks (bends, vibrato, palm-mute / let-
    // ring labels) extend above the staff and rhythm below it, so derive
    // top/height from the actual primitives — a fixed constant would clip
    // them and break the ScoreLayout `top`/`bounds` contract.
    var minY = 0.0; // the top string line
    var maxY = bottomY;
    void span(double a, double b) {
      minY = min(minY, min(a, b));
      maxY = max(maxY, max(a, b));
    }

    void include(LayoutPrimitive p) {
      switch (p) {
        case GlyphPrimitive(:final smuflName, :final position, :final scale):
          final box = meta.bBoxOf(smuflName);
          span(position.y - box.neY * scale, position.y - box.swY * scale);
        case LinePrimitive(:final from, :final to):
          span(from.y, to.y);
        case CurvePrimitive(
            :final start,
            :final control1,
            :final control2,
            :final end
          ):
          span(min(min(start.y, control1.y), min(control2.y, end.y)),
              max(max(start.y, control1.y), max(control2.y, end.y)));
        case BeamPrimitive(:final start, :final end, :final thickness):
          span(min(start.y, end.y) - thickness / 2,
              max(start.y, end.y) + thickness / 2);
        case TextPrimitive(:final position, :final size):
          // Center-baseline text: ascenders rise ~0.8 em, descenders ~0.25.
          span(position.y - 0.8 * size, position.y + 0.25 * size);
      }
    }

    primitives.forEach(include);

    // Each voice has its own stems and beams. Alternate sides, using
    // a second row on each side when a third or fourth voice is present.
    final rhythm = <LayoutPrimitive>[];
    final upperEdge = minY;
    for (final (meter, cols) in measureCols) {
      final beatFrac = 1 / (meter?.beatUnit ?? 4);
      for (final (voice, lane) in cols.indexed) {
        final direction = voice.isOdd ? -1.0 : 1.0;
        final edge = voice.isOdd ? upperEdge : bottomY;
        final stemStart = edge + direction * (0.4 + (voice ~/ 2) * 3.2);
        _layoutRhythm(
            rhythm, lane, stemStart, stemStart + direction * 2.4, beatFrac, s);
      }
    }

    primitives.addAll(rhythm);
    rhythm.forEach(include);
    const pad = 0.3;

    return ScoreLayout(
      width: width,
      height: maxY - minY + 2 * pad,
      top: minY - pad,
      primitives: List.unmodifiable(primitives),
      regions: List.unmodifiable(regions),
      measureRegions: List.unmodifiable(measureRegions),
    );
  }

  /// Places [element]'s grace notes as small fret digits in the gap just left
  /// of the principal note at [principalX], each on its tuning string, with an
  /// acciaccatura slash through the digit. Returns `(leftEdge, lastX, lastY)`
  /// — the leftmost ink and the nearest grace's centre, for the legato arc —
  /// or `null` if there are no placeable grace notes.
  (double, double, double)? _layoutGrace(
    List<LayoutPrimitive> primitives,
    List<List<(double, double)>> breaks,
    NoteElement element,
    Tuning tuning,
    double principalX,
    double Function(int) yOfString,
    LayoutSettings s,
  ) {
    if (element.graceNotes.isEmpty) return null;
    const graceScale = 0.62;
    final graceSize = fretSize * graceScale;
    const step = 0.62;
    // The nearest grace sits a little left of the principal; earlier graces
    // stack further left in reading order.
    final k = element.graceNotes.length;
    double? lastX, lastY, leftEdge;
    for (var i = 0; i < k; i++) {
      final place = tuning.fretFor(element.graceNotes[i]);
      if (place == null) continue;
      final (stringIndex, fret) = place;
      final gx = principalX - 0.9 - (k - 1 - i) * step;
      final gy = yOfString(stringIndex);
      final halfW = 0.28 * graceSize * '$fret'.length;
      primitives.add(TextPrimitive(
        '$fret',
        Point(gx, gy + 0.32 * graceSize),
        size: graceSize,
        elementId: element.id,
      ));
      breaks[stringIndex].add((gx - halfW - 0.05, gx + halfW + 0.05));
      if (element.graceStyle == GraceStyle.acciaccatura) {
        // A slash through the digit marks the crushed (acciaccatura) grace.
        primitives.add(LinePrimitive(
          Point(gx - 0.3, gy + 0.45),
          Point(gx + 0.3, gy - 0.45),
          thickness: s.stemThickness,
        ));
      }
      leftEdge = min(leftEdge ?? gx, gx - halfW);
      lastX = gx;
      lastY = gy;
    }
    if (lastX == null) return null;
    return (leftEdge!, lastX, lastY!);
  }

  /// Draws [glyph] centred horizontally on [x] with its baseline at [y].
  void _glyphAbove(List<LayoutPrimitive> primitives, String glyph, double x,
      double y, SmuflMetadata meta) {
    final box = meta.bBoxOf(glyph);
    primitives
        .add(GlyphPrimitive(glyph, Point(x - box.width / 2 - box.swX, y)));
  }

  void _layoutRhythm(
    List<LayoutPrimitive> primitives,
    List<_Col> cols,
    double stemStart,
    double stemEnd,
    double beatFrac,
    LayoutSettings s,
  ) {
    final up = stemEnd < stemStart;
    // Stems for every stemmed (half-or-shorter) note.
    for (final col in cols) {
      if (col.isRest || !_hasStem(col.duration.base)) continue;
      primitives.add(LinePrimitive(
        Point(col.x, stemStart),
        Point(col.x, stemEnd),
        thickness: s.stemThickness,
      ));
    }

    // Beam runs: consecutive beamable notes within the same beat. Secondary
    // beams inside a run break at the quarter-note metric point (matters when
    // the beat is longer than a quarter, e.g. cut time).
    final subdivFrac = Fraction(1, 4).toDouble();
    var i = 0;
    while (i < cols.length) {
      final col = cols[i];
      if (col.isRest || _beamCount(col.duration.base) < 1) {
        i++;
        continue;
      }
      final beat = (col.onset.toDouble() / beatFrac).floor();
      var j = i;
      while (j + 1 < cols.length &&
          !cols[j + 1].isRest &&
          _beamCount(cols[j + 1].duration.base) >= 1 &&
          (cols[j + 1].onset.toDouble() / beatFrac).floor() == beat) {
        j++;
      }
      if (j > i) {
        _drawBeams(primitives, cols.sublist(i, j + 1), stemEnd, subdivFrac, s,
            up: up);
      } else {
        _drawFlag(primitives, col, stemEnd, s, up: up);
      }
      i = j + 1;
    }
  }

  void _drawBeams(List<LayoutPrimitive> primitives, List<_Col> run,
      double stemEnd, double subdivFrac, LayoutSettings s,
      {required bool up}) {
    final maxLevel = run.map((c) => _beamCount(c.duration.base)).reduce(max);
    int subWindow(_Col c) => (c.onset.toDouble() / subdivFrac).floor();
    for (var level = 1; level <= maxLevel; level++) {
      final offset = (s.beamThickness + s.beamSpacing) * (level - 1);
      final y = stemEnd + (up ? offset : -offset);
      var k = 0;
      while (k < run.length) {
        if (_beamCount(run[k].duration.base) < level) {
          k++;
          continue;
        }
        var l = k;
        while (l + 1 < run.length &&
            _beamCount(run[l + 1].duration.base) >= level &&
            // Secondary beams (level ≥ 2) break at the metric subdivision; the
            // primary beam (level 1) always stays continuous over the run.
            (level < 2 || subWindow(run[l]) == subWindow(run[l + 1]))) {
          l++;
        }
        if (l > k) {
          primitives.add(BeamPrimitive(Point(run[k].x, y), Point(run[l].x, y),
              thickness: s.beamThickness));
        } else {
          final stubX = k == 0 ? run[k].x + 0.9 : run[k].x - 0.9;
          primitives.add(BeamPrimitive(
              Point(min(run[k].x, stubX), y), Point(max(run[k].x, stubX), y),
              thickness: s.beamThickness));
        }
        k = l + 1;
      }
    }
  }

  void _drawFlag(List<LayoutPrimitive> primitives, _Col col, double stemEnd,
      LayoutSettings s,
      {required bool up}) {
    final glyph = switch ((col.duration.base, up)) {
      (DurationBase.eighth, false) => SmuflGlyph.flag8thDown,
      (DurationBase.eighth, true) => SmuflGlyph.flag8thUp,
      (DurationBase.sixteenth, false) => SmuflGlyph.flag16thDown,
      (DurationBase.sixteenth, true) => SmuflGlyph.flag16thUp,
      (DurationBase.thirtySecond, false) => SmuflGlyph.flag32ndDown,
      (DurationBase.thirtySecond, true) => SmuflGlyph.flag32ndUp,
      (DurationBase.sixtyFourth, false) => SmuflGlyph.flag64thDown,
      (DurationBase.sixtyFourth, true) => SmuflGlyph.flag64thUp,
      _ => null,
    };
    if (glyph == null) return;
    primitives.add(
        GlyphPrimitive(glyph, Point(col.x - s.stemThickness / 2, stemEnd)));
  }

  /// The conventional label for a bend of [steps] whole steps.
  static String _bendLabel(double steps) => switch (steps) {
        0.25 => '¼',
        0.5 => '½',
        0.75 => '¾',
        1.0 => 'full',
        1.5 => '1½',
        2.0 => '2',
        _ => steps == steps.roundToDouble() ? '${steps.toInt()}' : '$steps',
      };

  /// Per-pitch (string, fret) for a note/chord. A pinned voicing ([pins]) is
  /// honored where playable; otherwise every tone is assigned a **distinct**
  /// string via [_assignChord] so two notes never land on the same line.
  static List<(int, int)?> _placeChord(
      List<Pitch> pitches, Tuning tuning, List<int>? pins) {
    if (pins == null) return _assignChord(pitches, tuning);
    return [
      for (var pi = 0; pi < pitches.length; pi++)
        () {
          if (pi < pins.length) {
            final s = pins[pi];
            if (s >= 0 && s < tuning.stringCount) {
              final f = pitches[pi].midiNumber - tuning.strings[s].midiNumber;
              if (f >= 0 && f <= 24) return (s, f);
            }
          }
          return tuning.fretFor(pitches[pi]);
        }(),
    ];
  }

  /// Assigns each pitch to a distinct string, greedily placing higher pitches
  /// on higher strings (lowest fret first) — the natural chord voicing. A
  /// pitch that can't be placed on a free string is dropped (null).
  static List<(int, int)?> _assignChord(List<Pitch> pitches, Tuning tuning) {
    final n = tuning.stringCount;
    final used = List<bool>.filled(n, false);
    final result = List<(int, int)?>.filled(pitches.length, null);
    // Strings from highest open pitch to lowest.
    final strings = List.generate(n, (i) => i)
      ..sort((a, b) =>
          tuning.strings[b].midiNumber.compareTo(tuning.strings[a].midiNumber));
    // Pitches high to low, so the top voice claims the top string first.
    final order = List.generate(pitches.length, (i) => i)
      ..sort((a, b) => pitches[b].midiNumber.compareTo(pitches[a].midiNumber));
    for (final pi in order) {
      final midi = pitches[pi].midiNumber;
      for (final si in strings) {
        if (used[si]) continue;
        final fret = midi - tuning.strings[si].midiNumber;
        if (fret < 0 || fret > 24) continue;
        used[si] = true;
        result[pi] = (si, fret);
        break;
      }
    }
    return result;
  }

  /// The open string's note letter (with accidental) for a tuning label.
  static String _noteLetter(Pitch pitch) {
    const acc = {-2: 'bb', -1: 'b', 0: '', 1: '#', 2: '##'};
    return '${pitch.step.name.toUpperCase()}${acc[pitch.alter] ?? ''}';
  }

  /// A pitch [semitones] higher (by MIDI number, sharps spelling) — used to
  /// shift open strings up for a capo.
  static Pitch _shiftPitch(Pitch pitch, int semitones) {
    const table = [
      (Step.c, 0), (Step.c, 1), (Step.d, 0), (Step.d, 1), //
      (Step.e, 0), (Step.f, 0), (Step.f, 1), (Step.g, 0),
      (Step.g, 1), (Step.a, 0), (Step.a, 1), (Step.b, 0),
    ];
    final midi = pitch.midiNumber + semitones;
    final (step, alter) = table[midi % 12];
    return Pitch(step, alter: alter, octave: midi ~/ 12 - 1);
  }

  static bool _hasStem(DurationBase base) =>
      base != DurationBase.whole &&
      base != DurationBase.breve &&
      base != DurationBase.maxima;

  static int _beamCount(DurationBase base) => base.flagCount;

  static double _digitHalfWidth(String text) => 0.28 * fretSize * text.length;

  double _advance(double duration, LayoutSettings s) =>
      max(2.0, s.spacingBase + s.spacingPerLog2 * (4 + log(duration) / ln2));
}
