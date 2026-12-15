part of 'layout_engine.dart';

// Text over/under the staff: lyrics, annotations/chord symbols and figured
// bass, plus the text-width estimate and the bracket helper. Drawing passes
// are an extension; the pure text/glyph helpers are top-level library-private.
// Behaviour unchanged.

/// v0.4.4: lyric syllables on a shared baseline below all other ink,
/// centered under their note; hyphens between connected syllables,
/// extender lines under melismas.
///
/// Core cannot measure text, so syllable widths are estimated at
/// 0.5 em per character (renderers center the real text on the same
/// anchor; see [TextPrimitive]).
/// Half the estimated rendered width of [text] at em [size], in staff
/// spaces. The layout has no text-font metrics, so this is a deliberately
/// generous per-character average (≈0.62 em) chosen so the reserved box
/// covers wide glyphs (uppercase, `m`, `w`) — the space budget that keeps
/// words from overlapping. Text is center-anchored, so callers use ±this.

/// Half the width of [text] set at [size] (staff spaces), as the layout
/// estimates it to keep lyrics and annotations apart — it has no font
/// metrics. Apps placing their own text beside a layout can use the same
/// estimate.
double estimateTextHalfWidth(String text, double size) {
  // Per-character advances in em, as wide as the widest common UI face sets
  // them (DejaVu Sans; Helvetica, Roboto and the SVG's serif are narrower),
  // so text never collides whichever font draws it. A flat 0.62 em per
  // character over-reserved narrow letters (i, l, r, t): lyrics pushed a song
  // to two bars a line where reference engravers set three or four. Sized to
  // Helvetica instead, text ran into the vibrato and off the line's end.
  var em = 0.0;
  for (final rune in text.runes) {
    em += _charEm(rune);
  }
  return 0.5 * size * max(0.5, em);
}

double _charEm(int c) {
  const narrow = 'iljI.,:;\'|!';
  const thin = 'frt-()[] ';
  const wide = 'mwMW';
  final ch = String.fromCharCode(c);
  if (narrow.contains(ch)) return 0.3;
  if (thin.contains(ch)) return 0.4;
  if (wide.contains(ch)) return 0.92;
  if (c >= 0x41 && c <= 0x5A) return 0.72; // other capitals
  if (c >= 0x30 && c <= 0x39) return 0.64; // digits
  return 0.62; // other letters, accented letters, symbols
}

/// Nudges box [centers] rightward (never left) as little as possible so
/// consecutive boxes `center ± halfWidth` keep at least [gap] between them.
/// The lists are parallel and must be in left-to-right order; guarantees no
/// horizontal overlap. The layout has no text-font metrics, so callers pass
/// a per-character width estimate — enough to keep words from colliding.
void _spreadRight(List<double> centers, List<double> halfWidths, double gap) {
  for (var i = 1; i < centers.length; i++) {
    final minCenter = centers[i - 1] + halfWidths[i - 1] + gap + halfWidths[i];
    if (centers[i] < minCenter) centers[i] = minCenter;
  }
}

/// Pulls box [centers] leftward (never right) so the last box ends by
/// [limit] and consecutive boxes keep [gap] — the mirror of [_spreadRight],
/// for a row that ran past the line's end.
void _pullInFromRight(
    List<double> centers, List<double> halfWidths, double gap, double limit) {
  if (centers.isEmpty) return;
  final last = centers.length - 1;
  if (centers[last] + halfWidths[last] <= limit) return;
  centers[last] = limit - halfWidths[last];
  for (var i = last - 1; i >= 0; i--) {
    final maxCenter = centers[i + 1] - halfWidths[i + 1] - gap - halfWidths[i];
    if (centers[i] > maxCenter) centers[i] = maxCenter;
  }
}

/// Parses a figured-bass figure string (e.g. `6`, `#6`, `b7`, `4+`) into the
/// SMuFL figured-bass glyphs to draw left-to-right. Digits map to
/// `figbass0`–`figbass9`; `#`/`♯`, `b`/`♭`, `n`/`♮` and `+` to the
/// alteration glyphs. Unknown characters are skipped.
List<String> _figuredBassGlyphs(String figure) {
  final out = <String>[];
  final chars = figure.split('');
  for (var i = 0; i < chars.length; i++) {
    final ch = chars[i];
    final code = ch.codeUnitAt(0);
    if (code >= 0x30 && code <= 0x39) {
      final digit = code - 0x30;
      // A trailing backslash slashes (raises) the digit — the engraver's
      // alternative to a prefixed sharp (e.g. `6\` = raised sixth).
      if (i + 1 < chars.length && chars[i + 1] == r'\') {
        final raised = SmuflGlyph.figbassRaisedDigit(digit);
        if (raised != null) {
          out.add(raised);
        } else {
          out
            ..add(SmuflGlyph.figbassDigit(digit))
            ..add(SmuflGlyph.figbassCombiningRaising);
        }
        i++; // consume the backslash
      } else {
        out.add(SmuflGlyph.figbassDigit(digit));
      }
    } else {
      switch (ch) {
        case '#':
        case '♯':
          out.add(SmuflGlyph.figbassSharp);
        case 'b':
        case '♭':
          out.add(SmuflGlyph.figbassFlat);
        case 'n':
        case '♮':
          out.add(SmuflGlyph.figbassNatural);
        case '+':
          out.add(SmuflGlyph.figbassPlus);
      }
    }
  }
  return out;
}

extension _Annotations on _LayoutBuilder {
  /// The bars that carry a metronome mark, with it: the score's opening
  /// tempo on bar 0, then every `Measure.tempoChange` (#12).
  List<(int, Tempo)> _tempoBars() {
    if (!drawTempoMarks) return const [];
    return [
      for (var i = 0; i < score.measures.length; i++)
        if (score.measures[i].tempoChange ?? (i == 0 ? score.tempo : null)
            case final t? when t.printed)
          (i, t),
    ];
  }

  /// Tempo words written on the first note of a bar that has a metronome
  /// mark: they print with it, "Adagio ♪ = 63", not as a separate annotation.
  Set<String> _tempoWordIds() => {
        for (final (i, _) in _tempoBars())
          if (score.measures[i].elements.firstOrNull?.id case final id?) id,
      };

  /// Draws metronome marks at the first beat or at their rhythmic column.
  void _layoutTempoMarks() {
    for (final (index, tempo) in _tempoBars()) {
      final firstId = score.measures[index].elements.firstOrNull?.id;
      final x = _tieInfos
              .where((info) => info.id != null && info.id == firstId)
              .firstOrNull
              ?.left ??
          _measureRegions[index].startX;
      final words = [
        for (final a in score.annotations)
          if (a.placement == AnnotationPlacement.above &&
              a.elementId == firstId)
            a.text.trim(),
      ].where((w) => w.isNotEmpty).join(' ');
      _layoutTempoMark(tempo, x, words);
    }

    for (final MapEntry(key: index, value: columns) in _tempoColumns.entries) {
      final changes = score.measures[index].inlineTempos
          .where((change) => change.tempo.printed)
          .toList()
        ..sort((a, b) => a.onset.compareTo(b.onset));
      for (final change in changes) {
        final x = _tempoX(columns, change.onset);
        if (x != null) _layoutTempoMark(change.tempo, x, '');
      }
    }
  }

  /// Finds the column at [onset], or interpolates between the neighboring
  /// columns when a change falls between printed notes.
  double? _tempoX(Map<Fraction, double> columns, Fraction onset) {
    if (columns[onset] case final x?) return x;
    MapEntry<Fraction, double>? before, after;
    for (final column in columns.entries) {
      if (column.key < onset && (before == null || column.key > before.key)) {
        before = column;
      }
      if (column.key > onset && (after == null || column.key < after.key)) {
        after = column;
      }
    }
    if (before == null || after == null) return null;
    final proportion =
        (onset - before.key).toDouble() / (after.key - before.key).toDouble();
    return before.value + (after.value - before.value) * proportion;
  }

  void _layoutTempoMark(Tempo tempo, double x, String words) {
    final size = s.annotationSize;
    const glyphScale = 0.55;
    final note = switch (tempo.beatUnit) {
      DurationBase.breve ||
      DurationBase.long ||
      DurationBase.maxima =>
        'metNoteDoubleWhole',
      DurationBase.whole => 'metNoteWhole',
      DurationBase.half => 'metNoteHalfUp',
      DurationBase.quarter => 'metNoteQuarterUp',
      DurationBase.eighth => 'metNote8thUp',
      DurationBase.sixteenth => 'metNote16thUp',
      DurationBase.thirtySecond => 'metNote32ndUp',
      _ => 'metNote64thUp',
    };
    final bpm = tempo.bpm == tempo.bpm.roundToDouble()
        ? tempo.bpm.round().toString()
        : tempo.bpm.toStringAsFixed(1);
    final value = '= $bpm';
    // Horizontal run: words, gap, note (+ dots), gap, "= bpm".
    final wordsHalf = words.isEmpty ? 0.0 : _textHalf(words, size);
    final noteW = _glyphWidth(note) * glyphScale;
    final dotW = _glyphWidth('metAugmentationDot') * glyphScale;
    final width = (words.isEmpty ? 0.0 : 2 * wordsHalf + 0.5 * size) +
        noteW +
        tempo.dots * (0.3 * glyphScale + dotW) +
        0.35 * size +
        2 * _textHalf(value, size);
    // A mark on a bar at the end of the line is moved left to end inside
    // it, rather than run off the page.
    final lineEnd = _measureRegions.last.endX;
    if (x + width > lineEnd) x = max(0.0, lineEnd - width);
    final noteX = x + (words.isEmpty ? 0.0 : 2 * wordsHalf + 0.5 * size);
    var dotsEnd = noteX + noteW;
    for (var d = 0; d < tempo.dots; d++) {
      dotsEnd += 0.3 * glyphScale + dotW;
    }
    final valueHalf = _textHalf(value, size);
    final valueX = dotsEnd + 0.35 * size + valueHalf;
    final right = valueX + valueHalf;
    // Clear whatever ink is already above this stretch (notes, text).
    // SMuFL boxes grow upward; the note's stem top is neY above its origin.
    final rise = max(0.72 * size, meta.bBoxOf(note).neY * glyphScale);
    final baselineY =
        min(-1.0, (_skylineTop(x, right) ?? 0) - s.annotationGap - rise);
    if (words.isNotEmpty) {
      // Tempo words print bold, as engravers set them ("Andante ♩ = 72").
      _primitives.add(TextPrimitive(words, Point(x + wordsHalf, baselineY),
          size: size, bold: true));
    }
    _addGlyph(note, noteX, baselineY, scale: glyphScale);
    var dx = noteX + noteW;
    for (var d = 0; d < tempo.dots; d++) {
      dx += 0.3 * glyphScale;
      _addGlyph('metAugmentationDot', dx, baselineY - 0.25 * glyphScale,
          scale: glyphScale);
      dx += dotW;
    }
    _primitives.add(TextPrimitive(value, Point(valueX, baselineY), size: size));
    _expand(null, x, baselineY - rise, right, baselineY + 0.25 * size);
  }

  /// Draws a [label] + dashed bracket above the staff spanning the notes
  /// [startId]…[endId], sitting above any ink under the span.
  void _textBracketAbove(
      String label, String startId, String endId, Map<String, _TieInfo> of) {
    final start = of[startId];
    final end = of[endId];
    if (start == null || end == null) {
      throw ArgumentError(
          'palm-mute/let-ring references an unknown note element id');
    }
    final left = start.left;
    final right = end.right;
    const size = 1.1;
    final top = _skylineTop(left, right) ?? 0.0;
    final y = min(-1.4, top - 0.8);
    final labelHalf = _textHalf(label, size);
    _primitives.add(TextPrimitive(
      label,
      Point(left + labelHalf, y + 0.35),
      size: size,
    ));
    // Dashed line from just after the label to the span end.
    final lineStart = left + 2 * labelHalf + 0.3;
    var x = lineStart;
    while (x < right - 0.2) {
      _addLine(Point(x, y), Point(min(x + 0.5, right), y), 0.12);
      x += 0.78;
    }
    // Downward end hook (only when the span reaches past the label).
    if (right > lineStart + 0.2) {
      _addLine(Point(right, y), Point(right, y + 0.6), 0.12);
    }
    _ink.expand(left, y - 0.4, right, y + 0.6);
  }

  void _layoutLyrics() {
    if (score.lyrics.isEmpty) return;
    final size = s.lyricSize;
    final lineHeight = size * 1.5;

    final infoIndexOf = <String, int>{
      for (var i = 0; i < _tieInfos.length; i++)
        if (_tieInfos[i].id != null) _tieInfos[i].id!: i,
    };
    double halfWidthOf(String text) => _textHalf(text, size);

    // First verse's baseline: below the ink over each syllable — the words
    // keep clear of what stands above them, column by column, as LilyPond
    // places a lyric line. Taken over the whole span of the lyrics, a low
    // note anywhere on the line pushed every verse down. Extra verses stack
    // below it.
    var firstBaseline = 6.5;
    for (final lyric in score.lyrics) {
      final index = infoIndexOf[lyric.elementId];
      if (index == null) continue;
      final info = _tieInfos[index];
      final centerX = (info.left + info.right) / 2;
      final half = max(halfWidthOf(lyric.text), (info.right - info.left) / 2);
      final bottom = _skylineBottom(centerX - half, centerX + half) ?? 4;
      firstBaseline = max(firstBaseline, bottom + s.lyricGap + 0.72 * size);
    }

    // Group syllables into verses; each verse is its own stacked row. Two
    // voices on one staff that each sing their own words (MusicXML 42a: both
    // numbered 1) are two lines, as engravers set them — voice 1's first,
    // voice 2's below. A verse splits by voice only where two voices sing it
    // in the same bar, so a melody handed from one voice to another stays on
    // one line.
    final voiceOf = <String, int>{};
    final barOf = <String, int>{};
    for (var b = 0; b < score.measures.length; b++) {
      for (var v = 0; v < 4; v++) {
        for (final e in score.measures[b].voiceAt(v)) {
          if (e.id == null) continue;
          voiceOf[e.id!] = v;
          barOf[e.id!] = b;
        }
      }
    }
    final voicesInBar = <(int, int), Set<int>>{};
    for (final l in score.lyrics) {
      final bar = barOf[l.elementId];
      if (bar == null) continue;
      (voicesInBar[(l.verse, bar)] ??= {}).add(voiceOf[l.elementId]!);
    }
    final splitVerses = {
      for (final e in voicesInBar.entries)
        if (e.value.length >= 2) e.key.$1,
    };
    final byRow = <(int, int), List<Lyric>>{};
    for (final lyric in score.lyrics) {
      final voice =
          splitVerses.contains(lyric.verse) ? voiceOf[lyric.elementId] ?? 0 : 0;
      byRow.putIfAbsent((voice, lyric.verse), () => []).add(lyric);
    }
    final rows = byRow.keys.toList()
      ..sort((a, b) => a.$1 != b.$1 ? a.$1 - b.$1 : a.$2 - b.$2);
    // Verse numbers count verses, not lines: two voices' words are no verses.
    final verseCount = {for (final r in rows) r.$2}.length;

    for (var row = 0; row < rows.length; row++) {
      final lyrics = byRow[rows[row]]!;
      // A syllable is sung on a note laid out here. One naming a rest or no
      // element at all is a malformed score; it used to surface as an index
      // overrun further down, which said nothing about the cause.
      for (final l in lyrics) {
        final i = infoIndexOf[l.elementId];
        if (i == null || _tieInfos[i].note == null) {
          throw ArgumentError.value(l.elementId, 'Lyric.elementId',
              'names no note in this layout (syllable "${l.text}")');
        }
      }
      final baselineY = firstBaseline + row * lineHeight;
      // Notes that carry a syllable *in this verse* — an extender stops here.
      final lyricIds = {for (final l in lyrics) l.elementId};

      // Anchor x per syllable, then keep them from colliding on close notes:
      // push each right of the previous by its width + a word gap. Hyphens and
      // extenders below use the adjusted centers, so they stay aligned.
      final centers = <double>[];
      for (final lyric in lyrics) {
        final index = infoIndexOf[lyric.elementId];
        if (index == null || _tieInfos[index].note == null) {
          continue;
        }
        final info = _tieInfos[index];
        centers.add((info.left + info.right) / 2);
      }
      _spreadRight(
        centers,
        [for (final l in lyrics) halfWidthOf(l.text)],
        0.4 * size,
      );
      // The verse's number before its first syllable ("1. Twin-kle", "2.
      // Up a-bove") when a song has several, as printed hymns and songs set
      // them.
      var first = 0;
      for (var k = 1; k < centers.length; k++) {
        if (centers[k] < centers[first]) first = k;
      }
      // A source that numbers its verses itself ("1. Gdy-") keeps its own.
      if (verseCount >= 2 &&
          (numberVerses ?? true) &&
          centers.isNotEmpty &&
          !RegExp(r'^\s*\d+[.)]').hasMatch(lyrics[first].text)) {
        final label = '${rows[row].$2}.';
        final labelHalf = halfWidthOf(label);
        final x = centers[first] -
            halfWidthOf(lyrics[first].text) -
            0.3 * size -
            labelHalf;
        _primitives.add(TextPrimitive(label, Point(x, baselineY), size: size));
        _expand(null, x - labelHalf, baselineY - 0.72 * size, x + labelHalf,
            baselineY + 0.25 * size);
      }

      for (var i = 0; i < lyrics.length; i++) {
        final lyric = lyrics[i];
        final centerX = centers[i];
        final halfWidth = halfWidthOf(lyric.text);
        _primitives.add(TextPrimitive(
          lyric.text,
          Point(centerX, baselineY),
          size: size,
          elementId: lyric.elementId,
        ));
        _expand(
          lyric.elementId,
          centerX - halfWidth,
          baselineY - 0.72 * size,
          centerX + halfWidth,
          baselineY + 0.25 * size,
        );

        if (lyric.hyphenToNext && i + 1 < lyrics.length) {
          // Dash centered between this syllable's end and the next one's
          // start, on the x-height line.
          final gapStart = centerX + halfWidth;
          final gapEnd = centers[i + 1] - halfWidthOf(lyrics[i + 1].text);
          if (gapEnd > gapStart + 0.2) {
            final mid = (gapStart + gapEnd) / 2;
            final dashHalf = min(0.3, (gapEnd - gapStart) / 4);
            _addLine(
              Point(mid - dashHalf, baselineY - 0.25 * size),
              Point(mid + dashHalf, baselineY - 0.25 * size),
              0.1,
              elementId: lyric.elementId,
            );
          }
        } else if (lyric.hyphenToNext && _measureRegions.isNotEmpty) {
          // The word goes on in the next system ("Voy-" | "ant"): its hyphen
          // still follows the syllable, between it and the system's end, as
          // engravers set it — without one the line ended on a fragment.
          final gapStart = centerX + halfWidth;
          final gapEnd = min(gapStart + 2.0, _measureRegions.last.endX);
          if (gapEnd > gapStart + 0.2) {
            final mid = (gapStart + gapEnd) / 2;
            final dashHalf = min(0.3, (gapEnd - gapStart) / 4);
            _addLine(
              Point(mid - dashHalf, baselineY - 0.25 * size),
              Point(mid + dashHalf, baselineY - 0.25 * size),
              0.1,
              elementId: lyric.elementId,
            );
          }
        }

        if (lyric.elidesToNext &&
            i + 1 < lyrics.length &&
            lyrics[i + 1].elementId == lyric.elementId) {
          // Elision (synalepha): an undertie (‿) below the two syllables sung
          // on the one note, bridging this syllable's end to the next's start.
          final x1 = centerX + halfWidth * 0.6;
          final x2 = centers[i + 1] - halfWidthOf(lyrics[i + 1].text) * 0.6;
          if (x2 > x1 + 0.1) {
            final y = baselineY + 0.12 * size;
            final dip = y + 0.18 * size;
            _addCurve(
              Point(x1, y),
              Point(x1 + (x2 - x1) * 0.3, dip),
              Point(x1 + (x2 - x1) * 0.7, dip),
              Point(x2, y),
              0.1,
            );
          }
        }

        if (lyric.extender) {
          // Extender runs along the baseline under the following voice-1
          // notes that carry no syllable of their own in this verse.
          final startIndex = infoIndexOf[lyric.elementId]!;
          double? endX;
          for (var j = startIndex + 1; j < _tieInfos.length; j++) {
            final info = _tieInfos[j];
            if (info.voice != 0 || info.note == null) continue;
            if (info.id != null && lyricIds.contains(info.id)) break;
            endX = info.right;
          }
          if (endX != null && endX > centerX + halfWidth + 0.2) {
            _addLine(
              Point(centerX + halfWidth + 0.15, baselineY),
              Point(endX, baselineY),
              0.1,
              elementId: lyric.elementId,
            );
          }
        }
      }
    }
  }

  /// v0.4.5: text annotations (chord symbols, tempo/rehearsal text) on a
  /// shared baseline above their note. The baseline clears only the ink within
  /// the horizontal span the annotations occupy (a per-column skyline), so a
  /// high note elsewhere on the line no longer lifts the whole chord-symbol row.
  void _layoutAnnotations() {
    if (score.annotations.isEmpty && score.chordSymbols.isEmpty) return;
    final size = s.annotationSize;
    final infoOf = <String, _TieInfo>{
      for (final info in _tieInfos)
        if (info.id != null) info.id!: info,
    };

    final merged = _tempoWordIds();
    // The style a score states for each text (italic expression, bold
    // tempo words); chord symbols have none.
    final styleOf = <(String, String), (bool, bool)>{
      for (final a in score.annotations)
        (a.elementId, a.text): (a.italic, a.bold),
    };
    final timeX = _chordTimeX(infoOf);
    final aboveItems = <(String, String, double?)>[
      for (final a in score.annotations)
        if (a.placement == AnnotationPlacement.above &&
            !merged.contains(a.elementId))
          (a.elementId, a.text, null),
      for (final c in score.chordSymbols)
        (
          c.elementId,
          c.text,
          c.offset == Fraction.zero ? null : timeX(c.elementId, c.offset),
        ),
    ];
    final belowItems = <(String, String, double?)>[
      for (final a in score.annotations)
        if (a.placement == AnnotationPlacement.below)
          (a.elementId, a.text, null),
    ];

    void layoutRow(List<(String, String, double?)> items,
        {required bool above}) {
      if (items.isEmpty) return;
      // Gather each item's note-centered anchor and estimated half-width, then
      // order left-to-right and spread so wide symbols on close notes never
      // overlap.
      final placed =
          <(String, String, double, double)>[]; // id, text, ctr, half
      for (final (id, text, at) in items) {
        // A rest is a valid anchor — "Fine", tempo text or "N.C." over a rest
        // is ordinary engraving, and the LilyPond and kern readers produce it
        // from real files (rejecting it made 14% of a LilyPond corpus fail to
        // lay out at all). Only an id that names no element is an error.
        final info = infoOf[id];
        if (info == null) {
          throw ArgumentError(
              'annotation/chord symbol references an unknown element id: $id');
        }
        placed.add((
          id,
          text,
          at ?? (info.left + info.right) / 2,
          _textHalf(text, size),
        ));
      }
      placed.sort((a, b) => a.$3.compareTo(b.$3));
      final centers = [for (final p in placed) p.$3];
      final halves = [for (final p in placed) p.$4];
      _spreadRight(centers, halves, 0.4 * size);
      // A row spread past the line's end comes back from the right, so the
      // last chord symbol is not drawn off the edge.
      if (_measureRegions.isNotEmpty) {
        _pullInFromRight(
            centers, halves, 0.4 * size, _measureRegions.last.endX);
      }

      // The row clears the local skyline under the text span, not unrelated
      // high/low ink elsewhere on the staff.
      var regionL = double.infinity, regionR = double.negativeInfinity;
      for (var i = 0; i < centers.length; i++) {
        regionL = min(regionL, centers[i] - halves[i]);
        regionR = max(regionR, centers[i] + halves[i]);
      }
      final baselineY = above
          ? min(
              -1.0,
              (_skylineTop(regionL, regionR) ?? 0) -
                  s.annotationGap -
                  0.25 * size)
          : max(
              6.0,
              (_skylineBottom(regionL, regionR) ?? 4) +
                  s.annotationGap +
                  0.72 * size);

      for (var i = 0; i < placed.length; i++) {
        final (id, text, _, halfWidth) = placed[i];
        final centerX = centers[i];
        final style = styleOf[(id, text)];
        _primitives.add(TextPrimitive(
          text,
          Point(centerX, baselineY),
          size: size,
          elementId: id,
          italic: style?.$1 ?? false,
          bold: style?.$2 ?? false,
        ));
        _expand(
          id,
          centerX - halfWidth,
          baselineY - 0.72 * size,
          centerX + halfWidth,
          baselineY + 0.25 * size,
        );
      }
    }

    layoutRow(aboveItems, above: true);
    layoutRow(belowItems, above: false);
  }

  /// Where a chord symbol [offset] after its anchor note falls on the line:
  /// between the centers of the elements sounding either side of that time
  /// (any voice of the anchor's bar), in proportion to the time between them.
  /// Null — draw it over its anchor — when the time is outside the anchor's
  /// bar on this line.
  double? Function(String id, Fraction offset) _chordTimeX(
      Map<String, _TieInfo> infoOf) {
    // Each element's bar and onset in it, and each bar's columns as
    // (onset, center x) and its length.
    final where = <String, (int, Fraction)>{};
    final columns = <int, List<(Fraction, double)>>{};
    final lengths = <int, Fraction>{};
    for (var mi = 0; mi < score.measures.length; mi++) {
      final m = score.measures[mi];
      var length = Fraction.zero;
      for (var v = 0; v < 4; v++) {
        final voice = m.voiceAt(v);
        var t = Fraction.zero;
        for (var i = 0; i < voice.length; i++) {
          final id = voice[i].id;
          if (id != null) {
            where[id] = (mi, t);
            if (infoOf[id] case final info?) {
              (columns[mi] ??= []).add((t, (info.left + info.right) / 2));
            }
          }
          t += m.effectiveDurationAt(i, voice: v);
        }
        if (t > length) length = t;
      }
      lengths[mi] = length;
    }
    return (id, offset) {
      final (mi, onset) = where[id] ?? (-1, Fraction.zero);
      final cols = columns[mi];
      if (cols == null) return null;
      final t = onset + offset;
      if (t < Fraction.zero || t > lengths[mi]!) return null;
      (Fraction, double)? before, after;
      for (final c in cols) {
        if (c.$1 <= t && (before == null || c.$1 > before.$1)) before = c;
        if (c.$1 > t && (after == null || c.$1 < after.$1)) after = c;
      }
      if (before == null) return null;
      if (after == null) {
        // Past the bar's last column: toward the bar's right edge.
        final region = _measureRegions.where((r) => r.index == mi).firstOrNull;
        if (region == null || lengths[mi]! <= before.$1) return before.$2;
        after = (lengths[mi]!, region.endX);
      }
      final span = (after.$1 - before.$1).toDouble();
      return before.$2 +
          (after.$2 - before.$2) * (t - before.$1).toDouble() / span;
    };
  }

  /// Figured-bass figures stacked under each bass note, below all other ink
  /// (so it clears lyrics when both are present). Figures in one column align
  /// to their note; rows stack downward.
  void _layoutFiguredBass() {
    if (score.figuredBass.isEmpty) return;
    const rowHeight = 1.7;
    final infoOf = <String, _TieInfo>{
      for (final info in _tieInfos)
        if (info.id != null) info.id!: info,
    };
    // Clear only the ink under the figured bass's own note span (a per-column
    // skyline), not the whole system's lowest note.
    var regionL = double.infinity, regionR = double.negativeInfinity;
    for (final fb in score.figuredBass) {
      final info = infoOf[fb.noteId];
      if (info == null) continue;
      regionL = min(regionL, info.left);
      regionR = max(regionR, info.right);
    }
    final localBottom = _skylineBottom(regionL, regionR) ?? 4;
    final topBaseline = max(6.2, localBottom + s.lyricGap + 1.0);
    // Left edges of every resolved figured-bass column, so a continuation
    // ('_') row can draw its extension line rightward to the next column.
    final columnLefts = <double>[
      for (final fb in score.figuredBass)
        if (infoOf[fb.noteId] case final i?) i.left,
    ]..sort();
    for (final fb in score.figuredBass) {
      final info = infoOf[fb.noteId];
      if (info == null || info.note == null) {
        continue;
      }
      final centerX = (info.left + info.right) / 2;
      for (var row = 0; row < fb.figures.length; row++) {
        final y = topBaseline + row * rowHeight;
        // A '_' row is a held figure: draw a horizontal extension line reaching
        // the next figured-bass column (or this note's right edge if last).
        if (fb.figures[row] == '_') {
          final next = columnLefts.firstWhere(
            (l) => l > info.left + 1e-6,
            orElse: () => info.right,
          );
          final lineY = y - 0.5;
          _addLine(
              Point(info.left, lineY), Point(next, lineY), s.staffLineThickness,
              elementId: fb.noteId);
          continue;
        }
        final glyphs = _figuredBassGlyphs(fb.figures[row]);
        if (glyphs.isEmpty) continue;
        final widths = [for (final g in glyphs) _glyphWidth(g)];
        final total =
            widths.fold(0.0, (a, b) => a + b) + 0.1 * (glyphs.length - 1);
        var x = centerX - total / 2;
        for (var k = 0; k < glyphs.length; k++) {
          _addGlyph(glyphs[k], x, y, elementId: fb.noteId);
          x += widths[k] + 0.1;
        }
      }
    }
  }
}
