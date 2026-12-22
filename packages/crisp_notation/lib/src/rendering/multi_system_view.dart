import 'dart:math' as math;

import 'package:crisp_notation_core/crisp_notation_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../interaction/editor_caret.dart';
import '../interaction/editor_mark.dart';
import '../interaction/element_region_controller.dart';
import '../interaction/staff_target.dart';
import 'layout_painter.dart';
import 'music_font.dart';
import 'score_semantics.dart';
import 'text_metrics.dart';
import 'theme.dart';

/// Renders a [Score] wrapped into multiple systems (lines) that fit the
/// available width — sheet-music style.
///
/// Line breaking comes from `crisp_notation_core`'s [layoutSystems]: measures
/// are packed greedily, every system restates clef and key signature, and
/// all systems except the last are justified to the full width (disable
/// with [justify]). Resizing the widget rebreaks the score.
///
/// Highlighting and tapping work exactly like `StaffView`: changing
/// [highlightedIds] repaints but never relayouts, and [onElementTap]
/// reports element ids from any system.
class MultiSystemView extends LeafRenderObjectWidget {
  /// The score to render.
  final Score score;

  /// Colors and ergonomics.
  final CrispNotationTheme theme;

  /// Pixels per staff space. Fixed (unlike `StaffView` there is no
  /// fit-to-width mode — the available width is what drives line
  /// breaking, so it cannot also derive the scale).
  final double staffSpace;

  /// Vertical distance in staff spaces between the bounding boxes of
  /// consecutive systems.
  final double systemGap;

  /// Staff spaces from one system's bottom staff line to the next system's
  /// top staff line, opened up wherever their ink would come closer than
  /// [systemGap]. Null stacks systems [systemGap] apart, ink to ink.
  final double? systemDistance;

  /// Whether to stretch every non-final system to the full width.
  final bool justify;

  /// Multiplier on note spacing for every system before any justification
  /// (at least 1.0), for music spread wider than its natural spacing.
  final double spacingStretch;

  /// Whether the first system draws its time signature, which governs beaming
  /// either way.
  final bool drawTimeSignature;

  /// Ids of elements to paint in [CrispNotationTheme.highlightColor].
  final Set<String> highlightedIds;

  /// Per-element ink colors (id → color) — e.g. green/red for correct/wrong
  /// notes. A highlight in [highlightedIds] still wins over these and
  /// [CrispNotationTheme.elementColors].
  final Map<String, Color> elementColors;

  /// Called with the element id when the user taps an element on any
  /// system.
  final void Function(String elementId)? onElementTap;

  /// Called with a quantized [StaffTarget] when the user taps empty staff
  /// (not on an element) on any system — for click-to-place. The target
  /// carries the `systemIndex`, the global `measureIndex` and the nearest
  /// line/space `staffPosition`.
  final void Function(StaffTarget target)? onStaffTap;

  /// Called on mouse hover (pointer move, no button) with the staff location
  /// under the cursor, or null when the pointer leaves the widget. Desktop
  /// placement preview: drive [ghostTarget] from this.
  final void Function(StaffTarget? target)? onHover;

  /// An insertion caret to draw (between elements or at a model position), or
  /// null to hide it.
  final EditorCaret? caret;

  /// Whether to label the first bar of each wrapped system with its global
  /// measure number (the opening bar's "1" is left implicit).
  final bool showMeasureNumbers;

  /// Whether to draw each note's name below the staff (a beginner aid).
  final bool showNoteNames;

  /// Append each note's octave to the [showNoteNames] overlay (e.g. F2).
  final bool showNoteOctaves;

  /// How [showNoteNames] spells each pitch (letter / German / solfège).
  final NoteNameStyle noteNameStyle;

  /// A translucent preview notehead to draw at this staff location (e.g. the
  /// live [onHover] target), or null for none.
  final StaffTarget? ghostTarget;

  /// Duration whose notehead the [ghostTarget] preview uses.
  final NoteDuration ghostDuration;

  /// Called when a drag begins on an existing element, with its id.
  final void Function(String elementId)? onElementDragStart;

  /// Called as a dragged element moves, with its id and the live quantized
  /// [StaffTarget] under the pointer (carrying the system index).
  final void Function(String elementId, StaffTarget target)?
      onElementDragUpdate;

  /// Called when the drag ends, with the element id and the drop target.
  final void Function(String elementId, StaffTarget target)? onElementDragEnd;

  /// Per-element overlay flags (assessment / ear-training): each id is drawn in
  /// its [EditorMark] color with a small wedge above it. Wins over
  /// [elementColors]; a highlight in [highlightedIds] still wins over both.
  final Map<String, EditorMark> errorOverlay;

  /// Fingering marks to draw that the score does not itself carry, keyed by note
  /// element id — for fingerings computed at display time, e.g. a bowed-string
  /// arranger fingering an imported song. Digits 0–9 or [kFingeringThumb].
  final Map<String, List<int>> extraFingerings;

  /// A contiguous element range (`(startId, endId)`) painted as a translucent
  /// loop/selection band spanning the two ids across systems, or null for none.
  final (String startId, String endId)? loopRange;

  /// A region controller (C7) this view feeds its element hit-regions to, for
  /// app-side marquee selection and drag-to-reorder, or null.
  final ElementRegionController? controller;

  /// Ids to omit from painting entirely — notehead, stem, flag, beam, ledger.
  /// A clean, theme-independent hide (no background-color trickery, no ink
  /// bleed): the app suppresses a note it is previewing itself (e.g. while
  /// dragging it, with its own ghost following the pointer). Repaint only.
  final Set<String> suppressElementIds;

  /// When non-null, the view **owns the live drag** (C10b): while an element is
  /// being dragged it is suppressed from the normal layout and re-painted
  /// translated to follow the pointer — the real glyph (notehead, stem,
  /// accidental, flag, ledgers), snapped vertically to the nearest line/space
  /// (pitch) and free horizontally — faded to this opacity (1.0 = solid). The
  /// app needs no `ghostTarget` / `suppressElementIds` bookkeeping for moves;
  /// null (default) keeps the old behavior (the view only reports drags).
  final double? dragPreviewOpacity;

  /// Creates a multi-system view.
  const MultiSystemView({
    super.key,
    required this.score,
    this.theme = CrispNotationTheme.standard,
    this.staffSpace = 12,
    this.systemDistance,
    this.systemGap = 4.0,
    this.justify = true,
    this.spacingStretch = 1.0,
    this.drawTimeSignature = true,
    this.highlightedIds = const {},
    this.elementColors = const {},
    this.onElementTap,
    this.onStaffTap,
    this.onHover,
    this.caret,
    this.showMeasureNumbers = false,
    this.showNoteNames = false,
    this.showNoteOctaves = false,
    this.extraFingerings = const {},
    this.noteNameStyle = NoteNameStyle.letter,
    this.ghostTarget,
    this.ghostDuration = NoteDuration.quarter,
    this.onElementDragStart,
    this.onElementDragUpdate,
    this.onElementDragEnd,
    this.errorOverlay = const {},
    this.loopRange,
    this.controller,
    this.suppressElementIds = const {},
    this.dragPreviewOpacity,
  });

  @override
  RenderMultiSystemView createRenderObject(BuildContext context) =>
      RenderMultiSystemView(
        score: score,
        theme: theme,
        staffSpace: staffSpace,
        systemGap: systemGap,
        systemDistance: systemDistance,
        justify: justify,
        spacingStretch: spacingStretch,
        drawTimeSignature: drawTimeSignature,
        highlightedIds: highlightedIds,
        elementColors: elementColors,
      )
        ..onElementTap = onElementTap
        ..onStaffTap = onStaffTap
        ..onHover = onHover
        ..caret = caret
        ..showMeasureNumbers = showMeasureNumbers
        ..showNoteNames = showNoteNames
        ..showNoteOctaves = showNoteOctaves
        ..extraFingerings = extraFingerings
        ..noteNameStyle = noteNameStyle
        ..ghostTarget = ghostTarget
        ..ghostDuration = ghostDuration
        ..onElementDragStart = onElementDragStart
        ..onElementDragUpdate = onElementDragUpdate
        ..onElementDragEnd = onElementDragEnd
        ..errorOverlay = errorOverlay
        ..loopRange = loopRange
        ..regionController = controller
        ..suppressElementIds = suppressElementIds
        ..dragPreviewOpacity = dragPreviewOpacity;

  @override
  void updateRenderObject(
    BuildContext context,
    RenderMultiSystemView renderObject,
  ) {
    renderObject
      ..score = score
      ..theme = theme
      ..staffSpace = staffSpace
      ..systemGap = systemGap
      ..systemDistance = systemDistance
      ..justify = justify
      ..spacingStretch = spacingStretch
      ..drawTimeSignature = drawTimeSignature
      ..highlightedIds = highlightedIds
      ..elementColors = elementColors
      ..onElementTap = onElementTap
      ..onStaffTap = onStaffTap
      ..onHover = onHover
      ..caret = caret
      ..showMeasureNumbers = showMeasureNumbers
      ..showNoteNames = showNoteNames
      ..showNoteOctaves = showNoteOctaves
      ..extraFingerings = extraFingerings
      ..noteNameStyle = noteNameStyle
      ..ghostTarget = ghostTarget
      ..ghostDuration = ghostDuration
      ..onElementDragStart = onElementDragStart
      ..onElementDragUpdate = onElementDragUpdate
      ..onElementDragEnd = onElementDragEnd
      ..errorOverlay = errorOverlay
      ..loopRange = loopRange
      ..regionController = controller
      ..suppressElementIds = suppressElementIds
      ..dragPreviewOpacity = dragPreviewOpacity;
  }
}

/// Render object behind [MultiSystemView].
class RenderMultiSystemView extends RenderBox
    implements MouseTrackerAnnotation, ElementRegionProvider {
  /// Creates the render object.
  RenderMultiSystemView({
    required Score score,
    required CrispNotationTheme theme,
    required double staffSpace,
    required double systemGap,
    double? systemDistance,
    required bool justify,
    double spacingStretch = 1.0,
    bool drawTimeSignature = true,
    required Set<String> highlightedIds,
    Map<String, Color> elementColors = const {},
  })  : _score = score,
        _theme = theme,
        _staffSpace = staffSpace,
        _systemGap = systemGap,
        _systemDistance = systemDistance,
        _justify = justify,
        _spacingStretch = spacingStretch,
        _drawTimeSignature = drawTimeSignature,
        _highlightedIds = highlightedIds,
        _elementColors = elementColors {
    _tap = TapGestureRecognizer(debugOwner: this)..onTapUp = _handleTapUp;
    _pan = PanGestureRecognizer(debugOwner: this)
      ..onStart = _handleDragStart
      ..onUpdate = _handleDragUpdate
      ..onEnd = _handleDragEnd
      ..onCancel = _handleDragCancel;
  }

  late final TapGestureRecognizer _tap;
  late final PanGestureRecognizer _pan;

  /// The element currently being dragged, or null.
  String? _draggingId;
  Offset? _lastDragLocal;
  Offset? _dragStartLocal;

  MultiSystemLayout? _layout;
  late final LayoutPainter _painter = LayoutPainter(
    theme: _theme,
    scale: _staffSpace,
    highlightedIds: _highlightedIds,
    elementColors: _elementColors,
  );

  /// Called with the element id when the user taps an element.
  void Function(String elementId)? onElementTap;

  /// Called with a quantized [StaffTarget] when the user taps empty staff.
  void Function(StaffTarget target)? onStaffTap;

  /// Called on mouse hover with the staff location, or null on exit.
  void Function(StaffTarget? target)? onHover;

  /// Called when a drag begins on an existing element.
  void Function(String elementId)? onElementDragStart;

  /// Called as a dragged element moves, with the live target.
  void Function(String elementId, StaffTarget target)? onElementDragUpdate;

  /// Called when the drag ends, with the drop target.
  void Function(String elementId, StaffTarget target)? onElementDragEnd;

  bool get _wantsElementDrag =>
      onElementDragStart != null ||
      onElementDragUpdate != null ||
      onElementDragEnd != null;

  EditorCaret? _caret;

  /// The insertion caret to draw, or null. Repaint only.
  EditorCaret? get caret => _caret;
  set caret(EditorCaret? value) {
    if (value == _caret) return;
    _caret = value;
    markNeedsPaint();
  }

  bool _showMeasureNumbers = false;

  /// Whether to label the first bar of every wrapped system with its global
  /// measure number (the multi-line convention — the opening bar's "1" is left
  /// implicit). Repaint only.
  bool get showMeasureNumbers => _showMeasureNumbers;
  set showMeasureNumbers(bool value) {
    if (value == _showMeasureNumbers) return;
    _showMeasureNumbers = value;
    markNeedsPaint();
  }

  Map<String, List<int>> _extraFingerings = const {};

  /// Fingering marks drawn on top of the score's own, keyed by note element id
  /// (see [MultiSystemView.extraFingerings]). Relayouts.
  Map<String, List<int>> get extraFingerings => _extraFingerings;
  set extraFingerings(Map<String, List<int>> value) {
    // Deep compare: the values are lists, whose `==` is identity, so a caller
    // rebuilding the map every frame would otherwise relayout every frame.
    if (_sameFingerings(_extraFingerings, value)) return;
    _extraFingerings = value;
    markNeedsLayout();
  }

  static bool _sameFingerings(
    Map<String, List<int>> a,
    Map<String, List<int>> b,
  ) {
    if (a.length != b.length) return false;
    for (final entry in a.entries) {
      final other = b[entry.key];
      if (other == null || !listEquals(entry.value, other)) return false;
    }
    return true;
  }

  bool _showNoteNames = false;

  /// Whether to draw each note's name below the staff (a beginner aid). The
  /// labels are part of the engraving, so this relayouts.
  bool get showNoteNames => _showNoteNames;
  set showNoteNames(bool value) {
    if (value == _showNoteNames) return;
    _showNoteNames = value;
    markNeedsLayout();
  }

  bool _showNoteOctaves = false;

  /// Whether the note-name overlay includes each note's octave (e.g. F2). Part
  /// of the engraving, so this relayouts.
  bool get showNoteOctaves => _showNoteOctaves;
  set showNoteOctaves(bool value) {
    if (value == _showNoteOctaves) return;
    _showNoteOctaves = value;
    markNeedsLayout();
  }

  NoteNameStyle _noteNameStyle = NoteNameStyle.letter;

  /// How [showNoteNames] spells each pitch (letter / German / solfège).
  NoteNameStyle get noteNameStyle => _noteNameStyle;
  set noteNameStyle(NoteNameStyle value) {
    if (value == _noteNameStyle) return;
    _noteNameStyle = value;
    if (_showNoteNames) markNeedsLayout();
  }

  StaffTarget? _ghostTarget;

  /// The preview-notehead location, or null. Repaint only.
  StaffTarget? get ghostTarget => _ghostTarget;
  set ghostTarget(StaffTarget? value) {
    if (value == _ghostTarget) return;
    _ghostTarget = value;
    markNeedsPaint();
  }

  NoteDuration _ghostDuration = NoteDuration.quarter;

  /// The ghost preview's duration. Repaint only.
  NoteDuration get ghostDuration => _ghostDuration;
  set ghostDuration(NoteDuration value) {
    if (value == _ghostDuration) return;
    _ghostDuration = value;
    if (_ghostTarget != null) markNeedsPaint();
  }

  Score _score;

  /// The score to render.
  Score get score => _score;
  set score(Score value) {
    if (value == _score) return;
    _score = value;
    markNeedsLayout();
    markNeedsSemanticsUpdate();
  }

  CrispNotationTheme _theme;

  /// Colors and ergonomics.
  CrispNotationTheme get theme => _theme;
  set theme(CrispNotationTheme value) {
    if (value == _theme) return;
    final needsLayout = value.lineBoost != _theme.lineBoost ||
        value.musicFont != _theme.musicFont ||
        value.fingeringPlacement != _theme.fingeringPlacement;
    _theme = value;
    _painter.theme = value;
    if (needsLayout) {
      markNeedsLayout();
    } else {
      _painter.clearCache();
      markNeedsPaint();
    }
  }

  double _staffSpace;

  /// Pixels per staff space.
  double get staffSpace => _staffSpace;
  set staffSpace(double value) {
    if (value == _staffSpace) return;
    _staffSpace = value;
    markNeedsLayout();
  }

  double _systemGap;

  /// Vertical distance in staff spaces between systems.
  double get systemGap => _systemGap;
  set systemGap(double value) {
    if (value == _systemGap) return;
    _systemGap = value;
    markNeedsLayout();
  }

  double? _systemDistance;

  /// Staff spaces between systems, staff line to staff line, if set.
  double? get systemDistance => _systemDistance;
  set systemDistance(double? value) {
    if (value == _systemDistance) return;
    _systemDistance = value;
    markNeedsLayout();
  }

  bool _justify;

  /// Whether non-final systems stretch to the full width.
  bool get justify => _justify;
  set justify(bool value) {
    if (value == _justify) return;
    _justify = value;
    markNeedsLayout();
  }

  double _spacingStretch;

  /// Multiplier on note spacing for every system before justification.
  double get spacingStretch => _spacingStretch;
  set spacingStretch(double value) {
    if (value == _spacingStretch) return;
    _spacingStretch = value;
    markNeedsLayout();
  }

  bool _drawTimeSignature;

  /// Whether the first system draws its time signature.
  bool get drawTimeSignature => _drawTimeSignature;
  set drawTimeSignature(bool value) {
    if (value == _drawTimeSignature) return;
    _drawTimeSignature = value;
    markNeedsLayout();
  }

  Set<String> _highlightedIds;

  /// Ids painted in the highlight color. Repaint only — no relayout.
  Set<String> get highlightedIds => _highlightedIds;
  set highlightedIds(Set<String> value) {
    if (value == _highlightedIds ||
        (value.length == _highlightedIds.length &&
            value.containsAll(_highlightedIds))) {
      return;
    }
    _highlightedIds = value;
    _painter.highlightedIds = value;
    markNeedsPaint();
  }

  Set<String> _suppressIds = const {};

  /// Ids omitted from painting entirely (C10a). Repaint only — no relayout.
  Set<String> get suppressElementIds => _suppressIds;
  set suppressElementIds(Set<String> value) {
    if (value == _suppressIds ||
        (value.length == _suppressIds.length &&
            value.containsAll(_suppressIds))) {
      return;
    }
    _suppressIds = value;
    _painter.suppressIds = value;
    markNeedsPaint();
  }

  double? _dragPreviewOpacity;

  /// When non-null, the view paints the dragged element following the pointer
  /// (C10b). Repaint only.
  double? get dragPreviewOpacity => _dragPreviewOpacity;
  set dragPreviewOpacity(double? value) {
    if (value == _dragPreviewOpacity) return;
    _dragPreviewOpacity = value;
    if (_draggingId != null) markNeedsPaint();
  }

  Map<String, Color> _elementColors;

  /// Per-element ink colors. Repaint only — no relayout.
  Map<String, Color> get elementColors => _elementColors;
  set elementColors(Map<String, Color> value) {
    if (mapEquals(value, _elementColors)) return;
    _elementColors = value;
    _syncPainterColors();
    markNeedsPaint();
  }

  Map<String, EditorMark> _errorOverlay = const {};

  /// Per-element overlay flags. Repaint only.
  Map<String, EditorMark> get errorOverlay => _errorOverlay;
  set errorOverlay(Map<String, EditorMark> value) {
    if (mapEquals(value, _errorOverlay)) return;
    _errorOverlay = value;
    _syncPainterColors();
    markNeedsPaint();
  }

  (String, String)? _loopRange;

  /// The loop/selection band range. Repaint only.
  (String, String)? get loopRange => _loopRange;
  set loopRange((String, String)? value) {
    if (value == _loopRange) return;
    _loopRange = value;
    markNeedsPaint();
  }

  ElementRegionController? _regionController;

  /// The C7 region controller this view feeds (marquee / drag-reorder), or
  /// null. Re-binds on change; neither layout nor paint.
  ElementRegionController? get regionController => _regionController;
  set regionController(ElementRegionController? value) {
    if (identical(value, _regionController)) return;
    _regionController?.detach(this);
    _regionController = value;
    _regionController?.attach(this);
  }

  /// Feeds the painter the widget's element colors with the overlay colors
  /// merged on top (overlay wins), so flagged notes draw in their mark color.
  void _syncPainterColors() {
    _painter.elementColors = _errorOverlay.isEmpty
        ? _elementColors
        : {
            ..._elementColors,
            for (final entry in _errorOverlay.entries)
              entry.key: entry.value.color,
          };
  }

  // -------------------------------------------------------------- geometry

  /// The current multi-system layout, or null while the font metadata is
  /// loading.
  MultiSystemLayout? get multiSystemLayout => _layout;

  /// Pixels per staff space.
  double get scale => _staffSpace;

  /// The pixel origin of [system]'s staff-space (0, 0) — its top staff
  /// line at the left edge.
  Offset originOfSystem(int system) {
    final layout = _layout;
    if (layout == null) return Offset.zero;
    var y = 0.0;
    for (var i = 0; i < system; i++) {
      y += (layout.systems[i].layout.height + _gapAfter(layout, i)) *
          _staffSpace;
    }
    return Offset(0, y - layout.systems[system].layout.top * _staffSpace);
  }

  double _gapAfter(MultiSystemLayout layout, int i) =>
      layout.gapAfter(i, _systemGap, systemDistance: _systemDistance);

  LayoutSettings _settingsFor(SmuflMetadata metadata) {
    final boost = _theme.lineBoost;
    final base = LayoutSettings(
        metadata: metadata,
        fingeringPlacement: _theme.fingeringPlacement,
        textWidth: textWidthFor(_theme.textFontFamily));
    if (boost == 1.0) return base;
    return LayoutSettings(
      metadata: metadata,
      fingeringPlacement: _theme.fingeringPlacement,
      textWidth: textWidthFor(_theme.textFontFamily),
      staffLineThickness: base.staffLineThickness * boost,
      stemThickness: base.stemThickness * boost,
      legerLineThickness: base.legerLineThickness * boost,
      thinBarlineThickness: base.thinBarlineThickness * boost,
    );
  }

  Size _measure(BoxConstraints constraints) {
    final metadata = MusicFonts.metadataOrNull(_theme.musicFont);
    if (metadata == null) {
      _layout = null;
      return constraints.constrain(
        Size(
          constraints.hasBoundedWidth ? constraints.maxWidth : 40 * _staffSpace,
          12 * _staffSpace,
        ),
      );
    }
    final maxWidthSpaces =
        constraints.hasBoundedWidth ? constraints.maxWidth / _staffSpace : 40.0;
    final layout = layoutSystems(
      _score,
      _settingsFor(metadata),
      maxWidth: maxWidthSpaces,
      justify: _justify,
      spacingStretch: _spacingStretch,
      drawTimeSignature: _drawTimeSignature,
      showNoteNames: _showNoteNames,
      showNoteOctaves: _showNoteOctaves,
      noteNameStyle: _noteNameStyle,
      extraFingerings: _extraFingerings,
    );
    _layout = layout;
    final widthSpaces =
        layout.systems.map((s) => s.layout.width).reduce(math.max);
    return constraints.constrain(
      Size(
        widthSpaces * _staffSpace,
        layout.heightWith(_systemGap, systemDistance: _systemDistance) *
            _staffSpace,
      ),
    );
  }

  @override
  void performLayout() {
    if (MusicFonts.metadataOrNull(_theme.musicFont) == null) {
      MusicFonts.load(_theme.musicFont).then((_) {
        if (attached) markNeedsLayout();
      });
    }
    _painter.clearCache();
    size = _measure(constraints);
    _painter.scale = _staffSpace;
  }

  @override
  Size computeDryLayout(BoxConstraints constraints) => _measure(constraints);

  /// The id of the element containing [local] on any system, or null.
  String? elementIdAt(Offset local) {
    final layout = _layout;
    if (layout == null) return null;
    final slop = _theme.hitSlop;
    for (var i = 0; i < layout.systems.length; i++) {
      final origin = originOfSystem(i);
      final point = math.Point(
        (local.dx - origin.dx) / _staffSpace,
        (local.dy - origin.dy) / _staffSpace,
      );
      String? bestId;
      var bestArea = double.infinity;
      for (final region in layout.systems[i].layout.regions) {
        final b = region.bounds;
        final inflated = math.Rectangle(
          b.left - slop,
          b.top - slop,
          b.width + 2 * slop,
          b.height + 2 * slop,
        );
        if (inflated.containsPoint(point)) {
          final area = inflated.width * inflated.height;
          if (area < bestArea) {
            bestArea = area;
            bestId = region.elementId;
          }
        }
      }
      if (bestId != null) return bestId;
    }
    return null;
  }

  /// The empty-staff location under [local], quantized to the nearest
  /// line/space, or null while the layout is loading. Resolves the system
  /// whose band contains [local] (nearest if the tap fell in a gap), then the
  /// system-local measure and staff position — the multi-system analogue of
  /// `RenderStaffView.quantizeStaffPosition`.
  StaffTarget? resolveStaffTarget(Offset local) {
    final layout = _layout;
    if (layout == null || layout.systems.isEmpty) return null;

    // Pick the system whose vertical band is nearest to the tap.
    var systemIndex = 0;
    var bestDist = double.infinity;
    var y = 0.0;
    for (var i = 0; i < layout.systems.length; i++) {
      final h = layout.systems[i].layout.height * _staffSpace;
      final dist = local.dy < y
          ? y - local.dy
          : (local.dy > y + h ? local.dy - (y + h) : 0.0);
      if (dist < bestDist) {
        bestDist = dist;
        systemIndex = i;
      }
      if (i + 1 < layout.systems.length) {
        y += h + _gapAfter(layout, i) * _staffSpace;
      }
    }

    final system = layout.systems[systemIndex];
    final origin = originOfSystem(systemIndex);
    final point = math.Point(
      (local.dx - origin.dx) / _staffSpace,
      (local.dy - origin.dy) / _staffSpace,
    );
    // Same quantization as RenderStaffView: 2 units per staff space, top line
    // is position 8, clamped to the ledger range.
    final staffPosition = (8 - 2 * point.y).round().clamp(-6, 14);

    // Last measure whose start is at or left of the tap; global via the
    // system's first-measure offset.
    var localMeasure = 0;
    for (final region in system.layout.measureRegions) {
      if (region.startX <= point.x) {
        localMeasure = region.index;
      } else {
        break;
      }
    }

    return StaffTarget(
      staffPosition: staffPosition,
      measureIndex: system.firstMeasure + localMeasure,
      systemIndex: systemIndex,
    );
  }

  /// Read-only hit regions of every element with an id, in **local pixel**
  /// coordinates, each tagged with the global `measureIndex` it sits in —
  /// for app-side marquee / shift-click range selection and custom overlays.
  @override
  List<({String id, Rect bounds, int measureIndex})> get elementRegions {
    final layout = _layout;
    if (layout == null) return const [];
    final out = <({String id, Rect bounds, int measureIndex})>[];
    for (var i = 0; i < layout.systems.length; i++) {
      final origin = originOfSystem(i);
      final system = layout.systems[i];
      for (final region in system.layout.regions) {
        final b = region.bounds;
        final centerX = b.left + b.width / 2;
        var localMeasure = 0;
        for (final m in system.layout.measureRegions) {
          if (m.startX <= centerX) {
            localMeasure = m.index;
          } else {
            break;
          }
        }
        out.add((
          id: region.elementId,
          bounds: Rect.fromLTWH(
            origin.dx + b.left * _staffSpace,
            origin.dy + b.top * _staffSpace,
            b.width * _staffSpace,
            b.height * _staffSpace,
          ),
          measureIndex: system.firstMeasure + localMeasure,
        ));
      }
    }
    return out;
  }

  /// The ids of every element whose hit region intersects [localRect] (local
  /// pixel coordinates) — a marquee selection.
  @override
  List<String> elementIdsIn(Rect localRect) => [
        for (final region in elementRegions)
          if (region.bounds.overlaps(localRect)) region.id,
      ];

  // ------------------------------------------------------------------ input

  @override
  bool hitTestSelf(Offset position) =>
      onElementTap != null ||
      onStaffTap != null ||
      onHover != null ||
      _wantsElementDrag;

  @override
  void handleEvent(PointerEvent event, covariant BoxHitTestEntry entry) {
    if (event is PointerDownEvent) {
      if (onElementTap != null || onStaffTap != null) _tap.addPointer(event);
      if (_wantsElementDrag) _pan.addPointer(event);
    } else if (event is PointerHoverEvent && onHover != null) {
      onHover!.call(resolveStaffTarget(event.localPosition));
    }
  }

  void _handleDragStart(DragStartDetails details) {
    _lastDragLocal = details.localPosition;
    _dragStartLocal = details.localPosition;
    _draggingId = elementIdAt(details.localPosition);
    if (_draggingId != null) {
      onElementDragStart?.call(_draggingId!);
      if (_dragPreviewOpacity != null) markNeedsPaint();
    }
  }

  void _handleDragUpdate(DragUpdateDetails details) {
    _lastDragLocal = details.localPosition;
    final id = _draggingId;
    if (id == null) return;
    if (_dragPreviewOpacity != null) markNeedsPaint();
    final target = resolveStaffTarget(details.localPosition);
    if (target != null) onElementDragUpdate?.call(id, target);
  }

  void _handleDragEnd(DragEndDetails details) {
    final id = _draggingId;
    final local = _lastDragLocal;
    if (id != null && local != null) {
      final target = resolveStaffTarget(local);
      if (target != null) onElementDragEnd?.call(id, target);
    }
    _endDrag();
  }

  void _handleDragCancel() => _endDrag();

  void _endDrag() {
    final wasDragging = _draggingId != null;
    _draggingId = null;
    _dragStartLocal = null;
    if (wasDragging && _dragPreviewOpacity != null) markNeedsPaint();
  }

  // MouseTrackerAnnotation — reports null when the pointer leaves the widget.
  /// No enter callback (hover moves drive [onHover] via [handleEvent]).
  @override
  PointerEnterEventListener? get onEnter => null;

  /// Fires [onHover] with null when the pointer leaves the widget.
  @override
  PointerExitEventListener? get onExit =>
      onHover == null ? null : (_) => onHover?.call(null);

  /// The default cursor (this view does not change it).
  @override
  MouseCursor get cursor => MouseCursor.defer;

  /// Whether this render object participates in mouse tracking (only when a
  /// hover handler is set).
  @override
  bool get validForMouseTracker => onHover != null;

  void _handleTapUp(TapUpDetails details) {
    final id = elementIdAt(details.localPosition);
    if (id != null) {
      onElementTap?.call(id);
    } else if (onStaffTap != null) {
      final target = resolveStaffTarget(details.localPosition);
      if (target != null) onStaffTap!.call(target);
    }
  }

  @override
  void dispose() {
    _regionController?.detach(this);
    _tap.dispose();
    _pan.dispose();
    _painter.dispose();
    super.dispose();
  }

  // ------------------------------------------------------ accessibility (3.9)

  List<SemanticsNode> _semanticsNodes = const [];

  @override
  void describeSemanticsConfiguration(SemanticsConfiguration config) {
    super.describeSemanticsConfiguration(config);
    // Each note/rest becomes an explicit child node a screen reader can focus.
    config.isSemanticBoundary = true;
    config.explicitChildNodes = true;
  }

  @override
  void assembleSemanticsNode(
    SemanticsNode node,
    SemanticsConfiguration config,
    Iterable<SemanticsNode> children,
  ) {
    final labels = _semanticLabels;
    final regions = _semanticRegions;
    final nodes = buildScoreSemanticsNodes(
      labels: labels,
      regions: regions,
      existingNodes: _semanticsNodes,
    );
    _semanticsNodes = nodes;
    node.updateWith(config: config, childrenInInversePaintOrder: nodes);
  }

  // Labels for every identified element, used by screen readers.
  Map<String, String> get _semanticLabels => semanticLabels(_score);

  // Hit regions in local pixels in reading order: system by system top to
  // bottom, left to right within each system. The layout's regions are
  // already left-to-right, so iterating systems in order yields the correct
  // sequence for a screen reader.
  List<({String id, Rect bounds})> get _semanticRegions {
    final layout = _layout;
    if (layout == null) return const [];
    final out = <({String id, Rect bounds})>[];
    for (var i = 0; i < layout.systems.length; i++) {
      final origin = originOfSystem(i);
      for (final region in layout.systems[i].layout.regions) {
        final b = region.bounds;
        out.add((
          id: region.elementId,
          bounds: Rect.fromLTWH(
            origin.dx + b.left * _staffSpace,
            origin.dy + b.top * _staffSpace,
            b.width * _staffSpace,
            b.height * _staffSpace,
          ),
        ));
      }
    }
    return out;
  }

  // ------------------------------------------------------------------ paint

  bool get _liveDragActive =>
      _dragPreviewOpacity != null &&
      _draggingId != null &&
      _lastDragLocal != null &&
      _dragStartLocal != null;

  @override
  void paint(PaintingContext context, Offset offset) {
    final layout = _layout;
    if (layout == null) return;
    // While the view owns the drag (C10b), hide the dragged element from the
    // normal pass; it is re-painted following the pointer by _paintDragPreview.
    if (_liveDragActive) {
      _painter.suppressIds = {..._suppressIds, _draggingId!};
    }
    _paintLoopBand(context.canvas, offset); // behind the notes
    for (var i = 0; i < layout.systems.length; i++) {
      _painter.paintLayout(
        context.canvas,
        offset + originOfSystem(i),
        layout.systems[i].layout,
      );
    }
    if (_liveDragActive) _painter.suppressIds = _suppressIds;
    _paintErrorMarks(context.canvas, offset);
    _paintDragPreview(context.canvas, offset);
    _paintGhost(context.canvas, offset);
    _paintCaret(context.canvas, offset);
    _paintMeasureNumbers(context.canvas, offset);
  }

  /// Labels the first bar of every wrapped system (including the first) with its
  /// global measure number, just above the top staff line at the left edge. The
  /// first system is numbered too so the toggle has a visible effect even on a
  /// one-system score.
  void _paintMeasureNumbers(Canvas canvas, Offset offset) {
    if (!_showMeasureNumbers) return;
    final layout = _layout;
    if (layout == null) return;
    for (var i = 0; i < layout.systems.length; i++) {
      // A system that opens on a pickup has no number.
      final number = layout.systems[i].firstBarNumber;
      if (number == null) continue;
      final origin = offset + originOfSystem(i);
      final tp = TextPainter(
        text: TextSpan(
          text: '$number',
          style: TextStyle(
            color: _theme.staffColor,
            fontSize: 0.9 * _staffSpace,
            fontFamily: _theme.textFontFamily,
            fontWeight: FontWeight.w500,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(
        canvas,
        Offset(origin.dx + 0.2 * _staffSpace, origin.dy - 2.1 * _staffSpace),
      );
    }
  }

  /// The staff-space position of [id]'s notehead (or, failing that, its first
  /// glyph — e.g. a rest) within its home system's layout, plus that system's
  /// index; null if the element has no glyph.
  (int system, math.Point<double> pos)? _noteheadAnchor(String id) {
    final layout = _layout;
    if (layout == null) return null;
    for (var i = 0; i < layout.systems.length; i++) {
      final prims = layout.systems[i].layout.primitives;
      for (final p in prims) {
        if (p is GlyphPrimitive &&
            p.elementId == id &&
            p.smuflName.startsWith('notehead')) {
          return (i, p.position);
        }
      }
      for (final p in prims) {
        if (p is GlyphPrimitive && p.elementId == id) return (i, p.position);
      }
    }
    return null;
  }

  /// Paints the dragged element translated to follow the pointer: vertically
  /// snapped to the target line/space (pitch), horizontally by the raw pointer
  /// delta. The real glyph moves — stem, accidental, flag, ledgers included.
  void _paintDragPreview(Canvas canvas, Offset offset) {
    if (!_liveDragActive) return;
    final id = _draggingId!;
    final anchor = _noteheadAnchor(id);
    final target = resolveStaffTarget(_lastDragLocal!);
    if (anchor == null || target == null) return;
    final (homeSystem, pos) = anchor;
    final dx = _lastDragLocal!.dx - _dragStartLocal!.dx;
    final targetY = (8 - target.staffPosition) / 2; // staff spaces
    final origin = Offset(
      offset.dx + originOfSystem(homeSystem).dx + dx,
      offset.dy +
          originOfSystem(target.systemIndex).dy +
          (targetY - pos.y) * _staffSpace,
    );
    _painter.paintElement(
      canvas,
      origin,
      _layout!.systems[homeSystem].layout,
      id,
      opacity: _dragPreviewOpacity!,
    );
  }

  /// The (system index, staff-space bounds) of element [id], or null.
  (int, math.Rectangle<double>)? _locate(String id) {
    final layout = _layout;
    if (layout == null) return null;
    for (var i = 0; i < layout.systems.length; i++) {
      for (final region in layout.systems[i].layout.regions) {
        if (region.elementId == id) return (i, region.bounds);
      }
    }
    return null;
  }

  /// The local **pixel** rectangle of element [id], or null — for scroll-to-note
  /// (the app scrolls its own viewport to bring this rect into view).
  Rect? rectOfElement(String id) {
    final located = _locate(id);
    if (located == null) return null;
    final origin = originOfSystem(located.$1);
    final b = located.$2;
    return Rect.fromLTWH(
      origin.dx + b.left * _staffSpace,
      origin.dy + b.top * _staffSpace,
      b.width * _staffSpace,
      b.height * _staffSpace,
    );
  }

  void _paintLoopBand(Canvas canvas, Offset offset) {
    final range = _loopRange;
    final layout = _layout;
    if (range == null || layout == null) return;
    var start = _locate(range.$1);
    var end = _locate(range.$2);
    if (start == null || end == null) return;
    // Order start before end (by system, then x).
    if (start.$1 > end.$1 ||
        (start.$1 == end.$1 && start.$2.left > end.$2.left)) {
      final swap = start;
      start = end;
      end = swap;
    }
    final paint = Paint()
      ..color = _theme.highlightColor.withValues(alpha: 0.18);
    for (var i = start.$1; i <= end.$1; i++) {
      final origin = offset + originOfSystem(i);
      final left = i == start.$1 ? start.$2.left : 0.0;
      final right = i == end.$1 ? end.$2.right : layout.systems[i].layout.width;
      canvas.drawRect(
        Rect.fromLTRB(
          origin.dx + left * _staffSpace,
          origin.dy + -1 * _staffSpace,
          origin.dx + right * _staffSpace,
          origin.dy + 5 * _staffSpace,
        ),
        paint,
      );
    }
  }

  void _paintErrorMarks(Canvas canvas, Offset offset) {
    if (_errorOverlay.isEmpty) return;
    for (final entry in _errorOverlay.entries) {
      final located = _locate(entry.key);
      if (located == null) continue;
      final origin = offset + originOfSystem(located.$1);
      final b = located.$2;
      final cx = origin.dx + (b.left + b.width / 2) * _staffSpace;
      final topY = origin.dy + -1.6 * _staffSpace;
      final w = 0.55 * _staffSpace;
      // A small downward wedge above the staff, in the mark's color.
      final path = Path()
        ..moveTo(cx - w / 2, topY)
        ..lineTo(cx + w / 2, topY)
        ..lineTo(cx, topY + w)
        ..close();
      canvas.drawPath(path, Paint()..color = entry.value.color);
    }
  }

  /// The (system index, start x in staff spaces) of [measureIndex], or null if
  /// no system holds it.
  (int, double)? _measurePlacement(int measureIndex) {
    final layout = _layout;
    if (layout == null) return null;
    for (var i = 0; i < layout.systems.length; i++) {
      final system = layout.systems[i];
      if (measureIndex < system.firstMeasure ||
          measureIndex > system.lastMeasure) {
        continue;
      }
      final localIndex = measureIndex - system.firstMeasure;
      for (final region in system.layout.measureRegions) {
        if (region.index == localIndex) return (i, region.startX);
      }
    }
    return null;
  }

  void _paintGhost(Canvas canvas, Offset offset) {
    final ghost = _ghostTarget;
    if (ghost == null) return;
    final placement = _measurePlacement(ghost.measureIndex);
    if (placement == null) return;
    final (system, startX) = placement;
    final xSpaces = startX + 1.0; // just inside the measure
    final glyph = switch (_ghostDuration.base) {
      DurationBase.whole => SmuflGlyph.noteheadWhole,
      DurationBase.half => SmuflGlyph.noteheadHalf,
      _ => SmuflGlyph.noteheadBlack,
    };
    final color = _theme.highlightColor.withValues(alpha: 0.45);
    final y = (8 - ghost.staffPosition) / 2;
    final metadata = MusicFonts.metadataOrNull(_theme.musicFont);
    final width = metadata?.bBoxOf(glyph).width ?? 1.18;
    final origin = offset + originOfSystem(system);
    _painter.paintGlyph(
      canvas,
      origin,
      glyph,
      math.Point(xSpaces - width / 2, y),
      color,
    );
    final paint = Paint()
      ..color = color
      ..strokeWidth = 0.16 * _staffSpace;
    for (var p = -2; p >= ghost.staffPosition; p -= 2) {
      _paintLedger(canvas, origin, xSpaces, p, width, paint);
    }
    for (var p = 10; p <= ghost.staffPosition; p += 2) {
      _paintLedger(canvas, origin, xSpaces, p, width, paint);
    }
  }

  void _paintLedger(
    Canvas canvas,
    Offset origin,
    double xSpaces,
    int position,
    double headWidth,
    Paint paint,
  ) {
    final y = (8 - position) / 2;
    canvas.drawLine(
      origin +
          Offset(
            (xSpaces - headWidth / 2 - 0.4) * _staffSpace,
            y * _staffSpace,
          ),
      origin +
          Offset(
            (xSpaces + headWidth / 2 + 0.4) * _staffSpace,
            y * _staffSpace,
          ),
      paint,
    );
  }

  void _paintCaret(Canvas canvas, Offset offset) {
    final caret = _caret;
    final layout = _layout;
    if (caret == null || layout == null) return;

    int? system;
    double? xSpaces;
    final beforeId = caret.beforeElementId;
    if (beforeId != null) {
      outer:
      for (var i = 0; i < layout.systems.length; i++) {
        for (final region in layout.systems[i].layout.regions) {
          if (region.elementId == beforeId) {
            system = i;
            xSpaces = region.bounds.left - 0.3;
            break outer;
          }
        }
      }
    } else if (caret.measureIndex != null) {
      final placement = _measurePlacement(caret.measureIndex!);
      if (placement != null) {
        system = placement.$1;
        xSpaces = placement.$2;
      }
    }
    if (system == null || xSpaces == null) return;

    final origin = offset + originOfSystem(system);
    final paint = Paint()
      ..color = _theme.highlightColor
      ..strokeWidth = 0.14 * _staffSpace;
    // A vertical insertion bar spanning the staff with a small overshoot.
    canvas.drawLine(
      origin + Offset(xSpaces * _staffSpace, -1 * _staffSpace),
      origin + Offset(xSpaces * _staffSpace, 5 * _staffSpace),
      paint,
    );
  }
}
