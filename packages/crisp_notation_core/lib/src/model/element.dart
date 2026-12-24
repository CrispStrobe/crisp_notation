/// Score elements: notes, chords and rests.
library;

import '../internal/util.dart';
import '../theory/duration.dart';
import '../theory/fraction.dart';
import '../theory/pitch.dart';

/// Articulation marks attachable to a [NoteElement].
enum Articulation {
  /// Short, detached (dot).
  staccato,

  /// Held for full value (dash).
  tenuto,

  /// Emphasized (horizontal wedge).
  accent,

  /// Strongly emphasized (vertical wedge).
  marcato,

  /// Held beyond its value (fermata; always drawn above the element).
  fermata,

  /// Up-bow — string bowing, drawn above the element (always).
  upBow,

  /// Down-bow — string bowing, drawn above the element (always).
  downBow,

  /// Staccatissimo — shorter and more detached than staccato, drawn as a
  /// wedge. Distinct from [staccato]: a format that has both means both, and
  /// collapsing them loses the composer's distinction.
  ///
  /// Measured before adding: 103 of 1,500 sampled `.mxl` and 56 of 1,500
  /// `.mscx` carry a real one (not a style definition — MuseScore DEFINES every
  /// articulation in its style block, so grepping the word finds files that
  /// merely could use it).
  staccatissimo,

  /// Breath mark — a comma above the staff telling the player to breathe, drawn
  /// AFTER the note it follows.
  ///
  /// It lives here rather than in a class of its own because that is how the
  /// formats themselves model it: MusicXML puts `<breath-mark/>` inside
  /// `<notations><articulations>`. Measured: 196 of 1,500 `.mscx`, 88 of 1,500
  /// `.mxl`, and 580 of 4,106 `.ly` (`\breathe`).
  breath,

  /// Spiccato — a bouncing, off-the-string stroke, drawn as a vertical stroke
  /// (MusicXML `<spiccato/>`). Distinct from the [staccatissimo] wedge.
  spiccato,

  /// Stress — the note is stressed within the phrase (a small `ˈ`-like mark;
  /// MusicXML `<stress/>`).
  stress,

  /// Unstress — the note is weak within the phrase (a small `˘`-like mark;
  /// MusicXML `<unstress/>`).
  unstress,

  /// Soft accent — a gentle swell on the note (`<>` drawn small; MusicXML
  /// `<soft-accent/>`).
  softAccent,

  /// Snap (Bartók) pizzicato — a circle with a vertical stroke; the string is
  /// plucked so it snaps against the fingerboard (MusicXML
  /// `<technical><snap-pizzicato/>`).
  snapPizzicato,

  /// Stopped — a `+` above the note: a hand-stopped horn note, or a left-hand
  /// pizzicato (MusicXML `<technical><stopped/>`). Drawn above the staff.
  stopped,

  /// Open — a small circle above the note: an open (unmuted) brass note or an
  /// open string (MusicXML `<technical><open/>`). Drawn above the staff. Not
  /// a natural harmonic, which is [harmonic].
  open,

  /// Double tonguing (wind) — two dots (MusicXML
  /// `<technical><double-tongue/>`).
  doubleTongue,

  /// Triple tonguing (wind) — three dots (MusicXML
  /// `<technical><triple-tongue/>`).
  tripleTongue,

  /// A string harmonic — a small circle above the note (MusicXML
  /// `<technical><harmonic>`, MEI `@artic="harm"`, LilyPond `\flageolet`,
  /// MuseScore `stringsHarmonic`). Drawn above the staff.
  harmonic,
}

/// Arpeggio (rolled chord) direction, drawn as a vertical wavy line to the
/// left of the chord (v0.7.2). The arrow points the way the roll travels.
enum Arpeggio {
  /// Rolled low → high; arrowhead at the top.
  up,

  /// Rolled high → low; arrowhead at the bottom.
  down,
}

/// Ornaments drawn above a note (v0.6.2).
enum Ornament {
  /// Trill (tr).
  trill,

  /// Short trill / upper mordent (squiggle without a line).
  shortTrill,

  /// Mordent / lower mordent (squiggle with a vertical line).
  mordent,

  /// Turn (Doppelschlag).
  turn,

  /// Inverted turn (turn from below).
  invertedTurn,

  /// Trill with a sharp above it — the upper auxiliary is raised (baroque).
  trillSharp,

  /// Trill with a flat above it — the upper auxiliary is lowered (baroque).
  trillFlat,

  /// Trill with a natural above it — the upper auxiliary is natural (baroque).
  trillNatural,

  /// Schleifer (slide) — a quick run of two or three notes from below into
  /// the main note (MusicXML `<schleifer/>`).
  schleifer,

  /// Haydn ornament — a turn-like figure named after its use in Haydn's
  /// autographs (MusicXML `<haydn/>`).
  haydn,

  /// Vertical turn — a turn drawn upright (MusicXML `<vertical-turn/>`).
  verticalTurn;

  /// For a trill-with-accidental variant, the accidental drawn above the `tr`
  /// (as a small standard accidental glyph); null for the plain ornaments.
  int? get trillAccidentalAlter => switch (this) {
        trillSharp => 1,
        trillFlat => -1,
        trillNatural => 0,
        _ => null,
      };
}

/// A single rhythmic event in a measure: a note/chord or a rest.
///
/// Elements are value types; treat their lists as immutable. The optional
/// [id] tags the element for the interaction layer (hit testing,
/// highlighting) — ids should be unique within a score.
sealed class MusicElement {
  /// Identifier for hit testing and highlighting; null = not addressable.
  final String? id;

  /// The element's rhythmic duration.
  final NoteDuration duration;

  /// Creates an element with [duration] and an optional interaction [id].
  const MusicElement({required this.duration, this.id});
}

/// The shape of a note's head, overriding the default oval. The duration
/// still selects the filled/open/whole/double-whole variant of the shape.
enum NoteheadShape {
  /// The normal oval notehead (default).
  normal,

  /// An "x" head — unpitched / percussion, or a dead note.
  x,

  /// A diamond head — harmonics and some unpitched notation.
  diamond,

  /// An upward triangle head — a common shape-note / percussion head.
  triangleUp,

  /// A slash head — rhythm-only ("play the chord") notation.
  slash,

  /// A circled-x head — for special effects and cue markings.
  circleX,
}

/// The [NoteElement.fingerings] value that means the LEFT-HAND THUMB, written
/// `T` — a string player's fingering, and on the cello the mark that says the
/// hand has come out of the neck into thumb position.
///
/// Negative on purpose: fingerings are digits, and `5` is already the pianist's
/// little finger, so the thumb cannot be spelled as a digit without colliding.
/// MusicXML writes it as the text `T`, which is what editions print.
const int kFingeringThumb = -1;

/// How a note's [NoteElement.graceNotes] are performed and drawn.
enum GraceStyle {
  /// Acciaccatura — a crushed grace, drawn with a slash through the stem
  /// (the default; MusicXML `<grace slash="yes">`).
  acciaccatura,

  /// Appoggiatura — a leaning grace with no slash, notated at its written
  /// value (MusicXML `<grace>` / `slash="no"`).
  appoggiatura,
}

/// A note (one pitch) or chord (several pitches) sharing one duration and,
/// when rendered, one stem.
class NoteElement extends MusicElement {
  /// The sounding pitches; length 1 = single note, more = chord.
  final List<Pitch> pitches;

  /// Accidental override: `true` forces an accidental (courtesy accidental),
  /// `false` hides it, `null` (default) shows one exactly when the pitch
  /// deviates from what the key signature and earlier accidentals in the
  /// measure imply.
  final bool? showAccidental;

  /// Ties all matching pitches to the next element in the same voice.
  ///
  /// Use [tiedPitches] for a chord that reattacks some of its matching pitches.
  final bool tieToNext;

  /// Pitches that continue when only part of the chord is tied.
  final Set<Pitch> tiedPitches;

  /// Whether this element starts any tie.
  bool get hasOutgoingTie => tieToNext || tiedPitches.isNotEmpty;

  /// Whether this pitch may continue into the next element in the voice.
  bool tiesPitchToNext(Pitch pitch) =>
      (tieToNext || tiedPitches.contains(pitch)) && pitches.contains(pitch);

  /// Returns this note with ties only on the supplied pitches in the chord.
  NoteElement withTiedPitches(Iterable<Pitch> pitches) {
    final selected = pitches.where(this.pitches.contains).toSet();
    if (selected.isEmpty && !hasOutgoingTie) return this;
    final wholeChord =
        selected.isNotEmpty && this.pitches.every(selected.contains);
    return copyWith(
      tieToNext: wholeChord,
      tiedPitches: wholeChord ? const {} : Set.unmodifiable(selected),
    );
  }

  /// Articulation marks: drawn on the notehead side (opposite the stem),
  /// stacked outward in enum order; a fermata always goes above.
  final Set<Articulation> articulations;

  /// Grace notes played before this element, drawn as small eighths to its
  /// left. Their [graceStyle] chooses acciaccatura (slashed) or appoggiatura.
  final List<Pitch> graceNotes;

  /// Whether [graceNotes] are an acciaccatura (slashed, the default) or an
  /// appoggiatura (unslashed).
  final GraceStyle graceStyle;

  /// Which of [graceNotes] (by index) are tied into this note: LilyPond's
  /// `\grace { d''16 g'' ~ } <d'' g''>4`, MusicXML's grace `<tie
  /// type="start"/>` into the note after it.
  ///
  /// A tied grace's pitch is not struck again by this note: the grace's sound
  /// carries on through it, so a player that sounds grace notes holds that
  /// key from the grace to the end of this note (see [pitchesTiedFromGrace]).
  /// An index past [graceNotes], or one whose pitch this note does not have,
  /// ties nothing. Empty (the default): every pitch is struck after the
  /// graces. `playbackTimeline` and the MIDI writer carry no grace notes, so
  /// for them this note still sounds every pitch from its own onset.
  final Set<int> graceTiesToMain;

  /// The pitches of this note that continue a tied grace note (see
  /// [graceTiesToMain]) rather than being struck: matched by key, so a grace
  /// spelled enharmonically still ties.
  List<Pitch> get pitchesTiedFromGrace {
    if (graceTiesToMain.isEmpty) return const [];
    final keys = {
      for (final i in graceTiesToMain)
        if (i >= 0 && i < graceNotes.length) graceNotes[i].midiNumber,
    };
    return [
      for (final p in pitches)
        if (keys.contains(p.midiNumber)) p
    ];
  }

  /// Whether the grace at [index] ties into a pitch this note has.
  bool graceTiesInto(int index) =>
      graceTiesToMain.contains(index) &&
      index >= 0 &&
      index < graceNotes.length &&
      pitches.any((p) => p.midiNumber == graceNotes[index].midiNumber);

  /// Ornament drawn above the element (above a fermata when both exist).
  final Ornament? ornament;

  /// Fingering marks stacked above the note, in list order from the notehead
  /// upward: digits 0–9, or [kFingeringThumb] for a string player's `T`.
  /// Usually one per pitch of a chord, but the length is not tied to
  /// [pitches]; an empty list draws nothing.
  final List<int> fingerings;

  /// Optional indices in [pitches], one for each entry in [fingerings].
  /// An empty list leaves the fingering stack attached to the whole event.
  final List<int> fingeringPitchIndices;

  /// Fingerings for this written tone. An unassigned stack is carried on the
  /// first written tone when exporting to a notehead-based format.
  List<int> fingeringsForPitch(int pitchIndex) => fingeringPitchIndices.isEmpty
      ? (pitchIndex == 0 ? fingerings : const [])
      : [
          for (final (index, finger) in fingerings.indexed)
            if (fingeringPitchIndices[index] == pitchIndex) finger,
        ];

  /// Arpeggio (rolled chord) sign drawn as a vertical wavy line to the left
  /// of the chord, or null. Model-only (no DSL shorthand).
  final Arpeggio? arpeggio;

  /// Single-note tremolo: 1–5 strokes drawn through the stem, or null. Model
  /// only. Requires a stemmed note (ignored on whole notes and breves).
  final int? tremolo;

  /// Flutter-tonguing: the tremolo strokes ([tremolo], three when it is
  /// null) marked "flz." above the note — MusicXML `<tremolo>` with
  /// `<other-technical>flz.</other-technical>`, MEI `@stem.mod="z"`,
  /// MuseScore's `buzzroll` tremolo, LilyPond `:32` with `^"flz."`.
  final bool flutterTongue;

  /// The default head shape for the pitches in this element.
  final NoteheadShape notehead;

  /// Head shapes that override [notehead], keyed by zero-based [pitches] index.
  final Map<int, NoteheadShape> noteheadsByPitch;

  /// The head shape of the pitch at [pitchIndex].
  NoteheadShape noteheadForPitch(int pitchIndex) =>
      noteheadsByPitch[pitchIndex] ?? notehead;

  /// The performed note-on velocity (0..127), when the source captures it (e.g.
  /// a MIDI import). Null for notated scores that express loudness through
  /// [DynamicMarking]s instead. A player can voice this as a per-note gain, and
  /// `scoreToMidi` writes it back when present.
  final int? velocity;

  /// The stem direction the source states: true down, false up, null when
  /// the engraver decides (by position, voice and beam). Two voices on one
  /// staff need it — without it a file's lower voice could take its stems
  /// up through the upper voice's notes (2,398 such heads in the corpus).
  final bool? stemsDown;

  /// Creates a note or chord from [pitches] and a [duration].
  ///
  /// [pitches] must be non-empty. (Not asserted: list lengths cannot be
  /// checked in a const constructor.)
  const NoteElement({
    required this.pitches,
    required super.duration,
    this.showAccidental,
    this.tieToNext = false,
    this.tiedPitches = const {},
    this.articulations = const {},
    this.graceNotes = const [],
    this.graceStyle = GraceStyle.acciaccatura,
    this.graceTiesToMain = const {},
    this.ornament,
    this.fingerings = const [],
    this.fingeringPitchIndices = const [],
    this.arpeggio,
    this.tremolo,
    this.flutterTongue = false,
    this.notehead = NoteheadShape.normal,
    this.noteheadsByPitch = const {},
    this.velocity,
    this.stemsDown,
    super.id,
  });

  /// Convenience for a single-pitch note.
  NoteElement.note(
    Pitch pitch,
    NoteDuration duration, {
    bool? showAccidental,
    bool tieToNext = false,
    Set<Pitch> tiedPitches = const {},
    Set<Articulation> articulations = const {},
    List<Pitch> graceNotes = const [],
    GraceStyle graceStyle = GraceStyle.acciaccatura,
    Set<int> graceTiesToMain = const {},
    Ornament? ornament,
    List<int> fingerings = const [],
    Arpeggio? arpeggio,
    int? tremolo,
    bool flutterTongue = false,
    NoteheadShape notehead = NoteheadShape.normal,
    int? velocity,
    bool? stemsDown,
    String? id,
  }) : this(
          pitches: [pitch],
          duration: duration,
          showAccidental: showAccidental,
          tieToNext: tieToNext,
          tiedPitches: tiedPitches,
          articulations: articulations,
          graceNotes: graceNotes,
          graceStyle: graceStyle,
          graceTiesToMain: graceTiesToMain,
          ornament: ornament,
          fingerings: fingerings,
          arpeggio: arpeggio,
          tremolo: tremolo,
          flutterTongue: flutterTongue,
          notehead: notehead,
          velocity: velocity,
          stemsDown: stemsDown,
          id: id,
        );

  /// This NoteElement with the given fields replaced.
  ///
  /// A null argument means "leave this field alone", so a nullable field cannot
  /// be CLEARED through [copyWith] — construct one directly for that. Every
  /// constructor parameter has a counterpart here, and a test reads this file to
  /// prove it stays that way when fields are added.
  NoteElement copyWith({
    List<Pitch>? pitches,
    NoteDuration? duration,
    bool? showAccidental,
    bool? tieToNext,
    Set<Pitch>? tiedPitches,
    Set<Articulation>? articulations,
    List<Pitch>? graceNotes,
    GraceStyle? graceStyle,
    Set<int>? graceTiesToMain,
    Ornament? ornament,
    List<int>? fingerings,
    List<int>? fingeringPitchIndices,
    Arpeggio? arpeggio,
    int? tremolo,
    bool? flutterTongue,
    NoteheadShape? notehead,
    Map<int, NoteheadShape>? noteheadsByPitch,
    int? velocity,
    bool? stemsDown,
    String? id,
  }) =>
      NoteElement(
        pitches: pitches ?? this.pitches,
        duration: duration ?? this.duration,
        showAccidental: showAccidental ?? this.showAccidental,
        tieToNext: tieToNext ?? this.tieToNext,
        tiedPitches: tiedPitches ?? this.tiedPitches,
        articulations: articulations ?? this.articulations,
        graceNotes: graceNotes ?? this.graceNotes,
        graceStyle: graceStyle ?? this.graceStyle,
        graceTiesToMain: graceTiesToMain ?? this.graceTiesToMain,
        ornament: ornament ?? this.ornament,
        fingerings: fingerings ?? this.fingerings,
        fingeringPitchIndices: fingeringPitchIndices ??
            (fingerings == null ? this.fingeringPitchIndices : const []),
        arpeggio: arpeggio ?? this.arpeggio,
        tremolo: tremolo ?? this.tremolo,
        flutterTongue: flutterTongue ?? this.flutterTongue,
        notehead: notehead ?? this.notehead,
        noteheadsByPitch: noteheadsByPitch ?? this.noteheadsByPitch,
        velocity: velocity ?? this.velocity,
        stemsDown: stemsDown ?? this.stemsDown,
        id: id ?? this.id,
      );

  @override
  bool operator ==(Object other) =>
      other is NoteElement &&
      other.duration == duration &&
      other.showAccidental == showAccidental &&
      other.tieToNext == tieToNext &&
      setEquals(other.tiedPitches, tiedPitches) &&
      other.ornament == ornament &&
      other.id == id &&
      other.arpeggio == arpeggio &&
      other.tremolo == tremolo &&
      other.flutterTongue == flutterTongue &&
      other.notehead == notehead &&
      other.noteheadsByPitch.length == noteheadsByPitch.length &&
      noteheadsByPitch.entries
          .every((entry) => other.noteheadsByPitch[entry.key] == entry.value) &&
      other.velocity == velocity &&
      other.stemsDown == stemsDown &&
      other.graceStyle == graceStyle &&
      listEquals(other.pitches, pitches) &&
      setEquals(other.articulations, articulations) &&
      listEquals(other.graceNotes, graceNotes) &&
      setEquals(other.graceTiesToMain, graceTiesToMain) &&
      listEquals(other.fingerings, fingerings) &&
      listEquals(other.fingeringPitchIndices, fingeringPitchIndices);

  @override
  int get hashCode => Object.hash(
        duration,
        showAccidental,
        tieToNext,
        Object.hashAllUnordered(tiedPitches),
        ornament,
        arpeggio,
        tremolo,
        flutterTongue,
        notehead,
        Object.hashAllUnordered(noteheadsByPitch.entries
            .map((entry) => Object.hash(entry.key, entry.value))),
        id,
        graceStyle,
        velocity,
        stemsDown,
        Object.hashAll(pitches),
        Object.hashAllUnordered(articulations),
        Object.hashAll(graceNotes),
        Object.hashAllUnordered(graceTiesToMain),
        Object.hashAll(fingerings),
        Object.hashAll(fingeringPitchIndices),
      );

  @override
  String toString() =>
      'NoteElement(${pitches.join('+')}, $duration${tieToNext ? ', tied' : ''}'
      '${tiedPitches.isEmpty ? '' : ', tied pitches: ${tiedPitches.join('+')}'}'
      '${articulations.isEmpty ? '' : ', ${articulations.map((a) => a.name).join('+')}'}'
      '${graceNotes.isEmpty ? '' : ', grace: ${graceNotes.join('+')}'}'
      '${graceTiesToMain.isEmpty ? '' : ', grace ties: ${(graceTiesToMain.toList()..sort()).join(',')}'}'
      '${fingerings.isEmpty ? '' : ', fingers: ${fingerings.join(',')}'}'
      '${arpeggio == null ? '' : ', ${arpeggio!.name} arpeggio'}'
      '${tremolo == null ? '' : ', tremolo $tremolo'}'
      '${flutterTongue ? ', flz.' : ''}'
      '${notehead == NoteheadShape.normal ? '' : ', ${notehead.name} head'}'
      '${id == null ? '' : ', id: $id'})';
}

/// A slur between two note elements, referenced by their ids.
///
/// The start element must come before the end element in reading order;
/// both ids must exist in the score (the layout engine throws an
/// [ArgumentError] otherwise). Use ties ([NoteElement.tieToNext]) for
/// same-pitch connections; slurs are phrasing marks over any pitches.
class Slur {
  /// Id of the note element the slur starts on.
  final String startId;

  /// Id of the note element the slur ends on.
  final String endId;

  /// Which side of the notes the slur goes: as the source or the app states
  /// it, or [SlurPlacement.auto] for the engraving rule (above when the
  /// stems are mixed, otherwise on the side away from the stems).
  final SlurPlacement placement;

  /// Creates a slur from [startId] to [endId].
  const Slur(this.startId, this.endId, {this.placement = SlurPlacement.auto});

  @override
  bool operator ==(Object other) =>
      other is Slur &&
      other.startId == startId &&
      other.endId == endId &&
      other.placement == placement;

  @override
  int get hashCode => Object.hash(startId, endId, placement);

  @override
  String toString() => 'Slur($startId -> $endId'
      '${placement == SlurPlacement.auto ? '' : ', ${placement.name}'})';
}

/// The side of the notes a [Slur] is drawn on.
enum SlurPlacement {
  /// Chosen by the layout from the stems.
  auto,

  /// Over the notes.
  above,

  /// Under the notes.
  below,
}

/// A string bend on a tab note, referenced by its id. [steps] is the bend
/// amount in whole steps: 1.0 = full (a whole tone), 0.5 = half, 1.5 = one
/// and a half, 0.25 = quarter. Rendered as an upward bend arrow with the
/// amount label; ignored by standard-notation rendering.
/// One point in a [Bend] or [TremoloBar] curve: at [offset] (0 = the note's
/// attack, 1 = its release) the pitch has changed by [steps] whole tones
/// (positive = up, negative = down). A sequence of points describes an
/// arbitrary bend/whammy contour — bend-release, prebend, dip, dive-and-return
/// — on the standard quarter-tone point grid used by tab interchange formats.
class BendPoint {
  /// Position along the note's duration, 0 (attack) .. 1 (release).
  final double offset;

  /// Pitch change at [offset], in whole tones (positive up, negative down).
  final double steps;

  /// Creates a bend/whammy point at [offset] reaching [steps] whole tones.
  const BendPoint(this.offset, this.steps);

  @override
  bool operator ==(Object other) =>
      other is BendPoint && other.offset == offset && other.steps == steps;

  @override
  int get hashCode => Object.hash(offset, steps);

  @override
  String toString() => 'BendPoint($offset, ${steps}st)';
}

/// A string bend on a tab note, referenced by its id. A plain bend rises to
/// [steps] whole tones (½ / full / 1½ …). Pass [points] for a multi-segment
/// contour — bend-release (up then back), prebend (starts already bent, i.e. a
/// point at offset 0 with steps > 0), prebend-release, bend-release-bend — as a
/// quarter-tone point grid; when [points] is non-empty the tab engine draws the
/// contour and ignores [steps]. Rendered by the tab engine only.
class Bend {
  /// Id of the bent note.
  final String noteId;

  /// Bend amount in whole steps (1.0 = full). Used only when [points] is empty.
  final double steps;

  /// An explicit bend contour; empty (default) = a plain rise to [steps].
  final List<BendPoint> points;

  /// Creates a plain bend on [noteId] (default a full-step bend).
  const Bend(this.noteId, {this.steps = 1.0}) : points = const [];

  /// Creates a multi-point bend contour on [noteId] from [points] (each a
  /// [BendPoint] on the 0..1 offset grid). Use for bend-release, prebend, etc.
  const Bend.curve(this.noteId, this.points) : steps = 1.0;

  @override
  bool operator ==(Object other) =>
      other is Bend &&
      other.noteId == noteId &&
      other.steps == steps &&
      listEquals(other.points, points);

  @override
  int get hashCode => Object.hash(noteId, steps, Object.hashAll(points));

  @override
  String toString() => points.isEmpty
      ? 'Bend($noteId, ${steps}st)'
      : 'Bend.curve($noteId, $points)';
}

/// A vibrato on a note, referenced by its id: a horizontal wavy line drawn
/// above the note (on both the notation and tab staves). [wide] selects a
/// larger-amplitude (whammy-bar/exaggerated) wave.
class Vibrato {
  /// Id of the vibrato'd note.
  final String noteId;

  /// Whether to draw a wide (large-amplitude) wave rather than a normal one.
  final bool wide;

  /// Creates a vibrato on [noteId] (default a normal-width wave).
  const Vibrato(this.noteId, {this.wide = false});

  @override
  bool operator ==(Object other) =>
      other is Vibrato && other.noteId == noteId && other.wide == wide;

  @override
  int get hashCode => Object.hash(noteId, wide);

  @override
  String toString() => 'Vibrato($noteId${wide ? ', wide' : ''})';
}

/// A palm-mute span over a run of notes, referenced by the first and last
/// note's ids (a single note if [startId] == [endId]): a "P.M." label
/// followed by a dashed bracket line above the staff (drawn on both the
/// notation and tab staves).
class PalmMute {
  /// Id of the first muted note.
  final String startId;

  /// Id of the last muted note.
  final String endId;

  /// Creates a palm-mute span from [startId] to [endId].
  const PalmMute(this.startId, this.endId);

  @override
  bool operator ==(Object other) =>
      other is PalmMute && other.startId == startId && other.endId == endId;

  @override
  int get hashCode => Object.hash(startId, endId);

  @override
  String toString() => 'PalmMute($startId -> $endId)';
}

/// A let-ring span over a run of notes, referenced by the first and last
/// note's ids (a single note if [startId] == [endId]): a "let ring" label
/// followed by a dashed bracket line above the staff (drawn on both the
/// notation and tab staves).
class LetRing {
  /// Id of the first note that rings.
  final String startId;

  /// Id of the last note that rings.
  final String endId;

  /// Creates a let-ring span from [startId] to [endId].
  const LetRing(this.startId, this.endId);

  @override
  bool operator ==(Object other) =>
      other is LetRing && other.startId == startId && other.endId == endId;

  @override
  int get hashCode => Object.hash(startId, endId);

  @override
  String toString() => 'LetRing($startId -> $endId)';
}

/// How a tab note's fret digit is presented — for muted, softly-played and
/// harmonic notes (mutually exclusive per note).
enum TabNoteStyle {
  /// Dead (muted): each sounding string shows an "x" instead of a fret.
  dead,

  /// Ghost (played softly): the fret digit is drawn in parentheses, `(3)`.
  ghost,

  /// Natural harmonic: the fret digit is drawn in angle brackets, `<12>`.
  harmonic,

  /// Artificial harmonic: fret in angle brackets with an "A.H." label above.
  artificialHarmonic,

  /// Pinch (pick) harmonic: fret in angle brackets with a "P.H." label above.
  pinchHarmonic,

  /// Tapped harmonic: fret in angle brackets with a "T.H." label above.
  tappedHarmonic,

  /// Semi-harmonic (partly damped): fret in angle brackets with an "S.H."
  /// label above.
  semiHarmonic,

  /// Feedback harmonic: fret in angle brackets with an "Fbk." label above.
  feedbackHarmonic,
}

/// The short label drawn above a harmonic [style], or null for a natural
/// harmonic (which carries no label) and non-harmonic styles.
String? harmonicLabel(TabNoteStyle? style) => switch (style) {
      TabNoteStyle.artificialHarmonic => 'A.H.',
      TabNoteStyle.pinchHarmonic => 'P.H.',
      TabNoteStyle.tappedHarmonic => 'T.H.',
      TabNoteStyle.semiHarmonic => 'S.H.',
      TabNoteStyle.feedbackHarmonic => 'Fbk.',
      _ => null,
    };

/// Whether a [TabNoteStyle] is one of the harmonic variants (natural,
/// artificial, pinch, tapped, semi or feedback) — all drawn with the
/// angle-bracketed fret.
bool isHarmonicStyle(TabNoteStyle style) =>
    style == TabNoteStyle.harmonic ||
    style == TabNoteStyle.artificialHarmonic ||
    style == TabNoteStyle.pinchHarmonic ||
    style == TabNoteStyle.tappedHarmonic ||
    style == TabNoteStyle.semiHarmonic ||
    style == TabNoteStyle.feedbackHarmonic;

/// Marks a tab note with a [TabNoteStyle] — [TabNoteStyle.dead] (muted "x"),
/// [TabNoteStyle.ghost] (parenthesized) or [TabNoteStyle.harmonic]
/// (angle-bracketed) — referenced by the note's id. Rendered by the tab engine only;
/// ignored by standard-notation rendering. (Named to avoid clashing with the
/// rendering layer's drag-preview `GhostNote`.)
class TabNoteMark {
  /// Id of the marked note.
  final String noteId;

  /// Whether the note is dead or ghosted.
  final TabNoteStyle style;

  /// Marks [noteId] with [style].
  const TabNoteMark(this.noteId, this.style);

  @override
  bool operator ==(Object other) =>
      other is TabNoteMark && other.noteId == noteId && other.style == style;

  @override
  int get hashCode => Object.hash(noteId, style);

  @override
  String toString() => 'TabNoteMark($noteId, ${style.name})';
}

/// A BARRE: one finger laid flat across several strings at one fret, held for
/// the chord anchored at [noteId].
///
/// ⚠ This is a distinct fact from the fingering digits, which is why it needs
/// its own record. A barre chord's digits already come out right — every string
/// stopped at the hand's fret is finger 1 — but "1, 1, 1" does not say that ONE
/// finger lies across them, and a player reads the barre, not the repetition.
/// Guitar Pro files state it explicitly and we used to drop it on import.
///
/// [fret] is where the finger lies. [lowestString] is Guitar Pro's own
/// `BarreString` value, PRESERVED VERBATIM: on the files inspected it is a
/// string index (string 0 is the top tab line, so the barre covers
/// `0..lowestString`), but that reading is inferred from data rather than from
/// a specification, so nothing here reinterprets or rescales it. Null means the
/// file gave only a fret.
class TabBarre {
  /// Id of the note element the barre is held for.
  final String noteId;

  /// The fret the finger lies across.
  final int fret;

  /// The furthest string the barre reaches, or null when the file did not say.
  final int? lowestString;

  /// Records a barre at [fret] for [noteId].
  const TabBarre(this.noteId, this.fret, {this.lowestString});

  /// How the fret is PRINTED: a Roman numeral, as guitar editions set it —
  /// `CIII` is this with a leading C (for *ceja* / *barré*).
  ///
  /// ⚠ Lives here, on the thing it describes, so there is exactly one of it.
  /// The engraver needs it to draw the mark and an editor needs it to show the
  /// same text in a tab grid; two copies would be a drift waiting to happen,
  /// and the app already has an unrelated I–VI lookup for STRING numerals that
  /// must not be pressed into service for frets.
  String get roman {
    if (fret <= 0 || fret > 24) return '$fret';
    const numerals = <(int, String)>[
      (10, 'X'),
      (9, 'IX'),
      (5, 'V'),
      (4, 'IV'),
      (1, 'I'),
    ];
    var n = fret;
    final out = StringBuffer();
    for (final (value, symbol) in numerals) {
      while (n >= value) {
        out.write(symbol);
        n -= value;
      }
    }
    return out.toString();
  }

  @override
  bool operator ==(Object other) =>
      other is TabBarre &&
      other.noteId == noteId &&
      other.fret == fret &&
      other.lowestString == lowestString;

  @override
  int get hashCode => Object.hash(noteId, fret, lowestString);

  @override
  String toString() => 'TabBarre($noteId, fret $fret'
      '${lowestString == null ? '' : ', to string $lowestString'})';
}

/// Pins a tab note/chord to explicit strings, overriding the tab engine's
/// default lowest-fret placement. [strings] gives the string index for each
/// pitch of the note **in the note's pitch order** (`0` = top tab line). An
/// entry whose fret would be negative or out of range is ignored (the engine
/// falls back to lowest-fret for that pitch). Rendered by the tab engine only.
class TabVoicing {
  /// Id of the note whose string placement is pinned.
  final String noteId;

  /// String index per pitch, in the note's pitch order (0 = top line).
  final List<int> strings;

  /// Pins [noteId]'s pitches to [strings].
  const TabVoicing(this.noteId, this.strings);

  @override
  bool operator ==(Object other) =>
      other is TabVoicing &&
      other.noteId == noteId &&
      _listEquals(other.strings, strings);

  @override
  int get hashCode => Object.hash(noteId, Object.hashAll(strings));

  @override
  String toString() => 'TabVoicing($noteId, $strings)';

  static bool _listEquals(List<int> a, List<int> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}

/// A chord fretboard diagram.
///
/// [frets] gives the fret for each string in **tuning order** — index 0 is the
/// top tab line (the highest-sounding string), matching `Tuning`. A value of
/// `0` is an open string, `-1` a muted (x) string, and `n > 0` the fretted
/// number. The diagram draws the lowest string on the left. [baseFret] is the
/// fret of the top row (1 draws the nut); [fretSpan] the number of rows shown.
/// Optional [name] labels it, [fingers] annotates finger numbers per string
/// (parallel to [frets]; a null entry draws none), and [barreFret] draws a
/// barre at that fret over [barreStrings] or across the whole grid.
class ChordDiagram {
  /// Fret per string in tuning order (0 = open, -1 = muted, n = fretted).
  final List<int> frets;

  /// Chord name drawn above the grid, or null.
  final String? name;

  /// Finger numbers per string (parallel to [frets]; null entry = none).
  final List<int?>? fingers;

  /// Fret of the top row (1 = at the nut).
  final int baseFret;

  /// Number of fret rows drawn.
  final int fretSpan;

  /// Fret of a barre, or null.
  final int? barreFret;

  /// Inclusive barre endpoints in tuning order (0 = top tab line).
  final (int, int)? barreStrings;

  /// Creates a chord diagram.
  const ChordDiagram(
    this.frets, {
    this.name,
    this.fingers,
    this.baseFret = 1,
    this.fretSpan = 4,
    this.barreFret,
    this.barreStrings,
  });

  @override
  bool operator ==(Object other) =>
      other is ChordDiagram &&
      _intListEq(other.frets, frets) &&
      other.name == name &&
      _nIntListEq(other.fingers, fingers) &&
      other.baseFret == baseFret &&
      other.fretSpan == fretSpan &&
      other.barreFret == barreFret &&
      other.barreStrings == barreStrings;

  @override
  int get hashCode => Object.hash(
        Object.hashAll(frets),
        name,
        fingers == null ? null : Object.hashAll(fingers!),
        baseFret,
        fretSpan,
        barreFret,
        barreStrings,
      );

  @override
  String toString() => 'ChordDiagram(${name ?? '?'}: $frets'
      '${baseFret == 1 ? '' : ' @$baseFret'})';

  static bool _intListEq(List<int> a, List<int> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  static bool _nIntListEq(List<int?>? a, List<int?>? b) {
    if (a == null || b == null) return a == b;
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}

/// A [ChordDiagram] placed above a note element (by [elementId]) on a staff —
/// the lead-sheet convention of a diagram over the note where the chord
/// changes. [scale] sizes the diagram down for the staff (default 0.6).
class PlacedChordDiagram {
  /// Id of the note the diagram sits above.
  final String elementId;

  /// The diagram to draw.
  final ChordDiagram diagram;

  /// Size factor applied to the standalone diagram (default 0.6).
  final double scale;

  /// Places [diagram] above the note with id [elementId].
  const PlacedChordDiagram(this.elementId, this.diagram, {this.scale = 0.6});

  @override
  bool operator ==(Object other) =>
      other is PlacedChordDiagram &&
      other.elementId == elementId &&
      other.diagram == diagram &&
      other.scale == scale;

  @override
  int get hashCode => Object.hash(elementId, diagram, scale);

  @override
  String toString() => 'PlacedChordDiagram($elementId, $diagram)';
}

/// A tapped tab note (left- or right-hand tapping), referenced by its id: a
/// "T" drawn above the fret. Rendered by the tab engine only; ignored by
/// standard-notation rendering.
class Tap {
  /// Id of the tapped note.
  final String noteId;

  /// Marks [noteId] as tapped.
  const Tap(this.noteId);

  @override
  bool operator ==(Object other) => other is Tap && other.noteId == noteId;

  @override
  int get hashCode => noteId.hashCode;

  @override
  String toString() => 'Tap($noteId)';
}

/// A tremolo-bar (whammy) gesture on a tab note, referenced by its id. This is
/// a *separate* system from string [Bend]s. A plain bar dips to [steps] whole
/// tones (negative = dive down) and returns to pitch — drawn as a V above the
/// fret. Pass [points] for an explicit contour — dip, dive, dive-and-return,
/// return-and-dip — as a [BendPoint] grid (offset 0..1, steps in whole tones);
/// when [points] is non-empty the tab engine draws the contour and ignores
/// [steps]. Rendered by the tab engine only; ignored by standard notation.
class TremoloBar {
  /// Id of the note the bar acts on.
  final String noteId;

  /// Pitch change in whole tones at the low point (negative = dive down). Used
  /// only when [points] is empty.
  final double steps;

  /// An explicit whammy contour; empty (default) = a plain dip to [steps].
  final List<BendPoint> points;

  /// Creates a tremolo-bar dip on [noteId] (default a whole-step dive).
  const TremoloBar(this.noteId, {this.steps = -1.0}) : points = const [];

  /// Creates a tremolo-bar contour on [noteId] from [points] (each a
  /// [BendPoint]). Use for dip / dive / dive-and-return gestures.
  const TremoloBar.curve(this.noteId, this.points) : steps = -1.0;

  @override
  bool operator ==(Object other) =>
      other is TremoloBar &&
      other.noteId == noteId &&
      other.steps == steps &&
      listEquals(other.points, points);

  @override
  int get hashCode => Object.hash(noteId, steps, Object.hashAll(points));

  @override
  String toString() => points.isEmpty
      ? 'TremoloBar($noteId, ${steps}st)'
      : 'TremoloBar.curve($noteId, $points)';
}

/// A right-hand (plucking) finger for classical-guitar tab: p (thumb / pulgar),
/// i (index / índice), m (middle / medio), a (ring / anular). Drawn below the
/// fret. Rendered by the tab engine only.
enum RightHandFinger {
  /// Thumb (p).
  thumb('p'),

  /// Index (i).
  indexFinger('i'),

  /// Middle (m).
  middle('m'),

  /// Ring (a).
  ring('a');

  const RightHandFinger(this.label);

  /// The single-letter p-i-m-a label.
  final String label;
}

/// A right-hand fingering on a tab note, referenced by its id. Rendered as the
/// [finger]'s p/i/m/a letter below the fret; ignored by standard notation.
class TabFingering {
  /// Id of the fingered note.
  final String noteId;

  /// Which plucking finger.
  final RightHandFinger finger;

  /// Assigns [finger] to [noteId].
  const TabFingering(this.noteId, this.finger);

  @override
  bool operator ==(Object other) =>
      other is TabFingering && other.noteId == noteId && other.finger == finger;

  @override
  int get hashCode => Object.hash(noteId, finger);

  @override
  String toString() => 'TabFingering($noteId, ${finger.label})';
}

/// A slap (thumb) or pop (snapped-string) attack on a tab note — the bass
/// technique — referenced by its id. Drawn as "S" (slap) or "P" (pop) above the
/// fret. Rendered by the tab engine only.
class SlapPop {
  /// Id of the struck note.
  final String noteId;

  /// True for a pop (snap), false for a slap (thumb).
  final bool pop;

  /// Marks [noteId] as a slap (default) or pop.
  const SlapPop(this.noteId, {this.pop = false});

  @override
  bool operator ==(Object other) =>
      other is SlapPop && other.noteId == noteId && other.pop == pop;

  @override
  int get hashCode => Object.hash(noteId, pop);

  @override
  String toString() => 'SlapPop($noteId, ${pop ? 'pop' : 'slap'})';
}

/// Rapid repeated (tremolo) picking of a tab note, referenced by its id. Drawn
/// as [strokes] short slashes below the fret. Rendered by the tab engine only.
class TremoloPicking {
  /// Id of the tremolo-picked note.
  final String noteId;

  /// Number of slashes (the picking density); at least 1.
  final int strokes;

  /// Marks [noteId] as tremolo-picked (default three slashes).
  const TremoloPicking(this.noteId, {this.strokes = 3})
      : assert(strokes >= 1, 'strokes must be >= 1');

  @override
  bool operator ==(Object other) =>
      other is TremoloPicking &&
      other.noteId == noteId &&
      other.strokes == strokes;

  @override
  int get hashCode => Object.hash(noteId, strokes);

  @override
  String toString() => 'TremoloPicking($noteId, $strokes)';
}

/// A rasgueado (flamenco strum) on a tab note or chord, referenced by its id.
/// Drawn as a downward strum arrow through the strings at the note. Rendered by
/// the tab engine only.
class Rasgueado {
  /// Id of the strummed note/chord.
  final String noteId;

  /// The finger-sequence pattern label drawn above the strum (e.g. `p a m i`,
  /// `amii`), or null for an unlabelled rasgueado.
  final String? pattern;

  /// Marks [noteId] as rasgueado, optionally with a strum [pattern] label.
  const Rasgueado(this.noteId, {this.pattern});

  @override
  bool operator ==(Object other) =>
      other is Rasgueado && other.noteId == noteId && other.pattern == pattern;

  @override
  int get hashCode => Object.hash(noteId, pattern);

  @override
  String toString() =>
      'Rasgueado($noteId${pattern == null ? '' : ', "$pattern"'})';
}

/// A golpe — a percussive tap on the guitar body (flamenco / fingerstyle),
/// referenced by a note's id. Drawn as a small cross ("×") above the fret.
/// Rendered by the tab engine only.
class Golpe {
  /// Id of the note the tap coincides with.
  final String noteId;

  /// Marks [noteId] with a golpe tap.
  const Golpe(this.noteId);

  @override
  bool operator ==(Object other) => other is Golpe && other.noteId == noteId;

  @override
  int get hashCode => noteId.hashCode;

  @override
  String toString() => 'Golpe($noteId)';
}

/// A wah-pedal position mark on a note, referenced by its id: "o" (pedal open /
/// toe up) or "+" (pedal closed / toe down), drawn above the fret — the
/// brass-mute convention reused for wah. Rendered by the tab engine only.
class Wah {
  /// Id of the marked note.
  final String noteId;

  /// True for an open pedal ("o"), false for a closed pedal ("+").
  final bool open;

  /// Marks [noteId] with a wah position ([open] = "o", else "+").
  const Wah(this.noteId, {this.open = false});

  @override
  bool operator ==(Object other) =>
      other is Wah && other.noteId == noteId && other.open == open;

  @override
  int get hashCode => Object.hash(noteId, open);

  @override
  String toString() => 'Wah($noteId, ${open ? 'open' : 'closed'})';
}

/// A volume fade (swell) spanning a run of notes, referenced by the first and
/// last note's ids: a growing wedge for a fade-in, a shrinking wedge for a
/// fade-out, drawn above the staff. Rendered by the tab engine only.
class Fade {
  /// Id of the first note in the fade.
  final String startId;

  /// Id of the last note in the fade.
  final String endId;

  /// True for a fade-out (shrinking wedge), false for a fade-in (growing).
  final bool out;

  /// Creates a fade from [startId] to [endId] ([out] = fade-out).
  const Fade(this.startId, this.endId, {this.out = false});

  @override
  bool operator ==(Object other) =>
      other is Fade &&
      other.startId == startId &&
      other.endId == endId &&
      other.out == out;

  @override
  int get hashCode => Object.hash(startId, endId, out);

  @override
  String toString() => 'Fade($startId -> $endId, ${out ? 'out' : 'in'})';
}

/// Direction of a [TabSlide] into or out of a single note. "In" slides start
/// off the fretboard and land on the note; "out" slides leave it toward nowhere
/// (a fade). (A shift/legato slide *between two notes* uses [Glissando].)
enum SlideInOut {
  /// Slide up into the note from a lower, unspecified fret.
  inFromBelow,

  /// Slide down into the note from a higher, unspecified fret.
  inFromAbove,

  /// Slide off the note upward to nowhere.
  outUpward,

  /// Slide off the note downward to nowhere.
  outDownward,
}

/// A slide into or out of a single tab note (a scoop / fall / doit), referenced
/// by its id — as opposed to a [Glissando], which connects two notes. Drawn as
/// a short diagonal line entering or leaving the fret digit in the [direction].
/// Rendered by the tab engine only.
class TabSlide {
  /// Id of the note the slide attaches to.
  final String noteId;

  /// Whether the slide enters from below/above or leaves upward/downward.
  final SlideInOut direction;

  /// Creates a slide in/out on [noteId] in [direction].
  const TabSlide(this.noteId, this.direction);

  /// True for the two "in" directions (the diagonal approaches the note).
  bool get isIn =>
      direction == SlideInOut.inFromBelow ||
      direction == SlideInOut.inFromAbove;

  @override
  bool operator ==(Object other) =>
      other is TabSlide &&
      other.noteId == noteId &&
      other.direction == direction;

  @override
  int get hashCode => Object.hash(noteId, direction);

  @override
  String toString() => 'TabSlide($noteId, ${direction.name})';
}

/// A pick-stroke direction mark on a tab note, referenced by its id: a
/// downstroke (⊓) or an upstroke (∨) drawn above the fret. Rendered by the tab
/// engine only.
class PickStroke {
  /// Id of the picked note.
  final String noteId;

  /// True for an upstroke (∨), false for a downstroke (⊓).
  final bool up;

  /// Marks [noteId] as a downstroke (default) or upstroke.
  const PickStroke(this.noteId, {this.up = false});

  @override
  bool operator ==(Object other) =>
      other is PickStroke && other.noteId == noteId && other.up == up;

  @override
  int get hashCode => Object.hash(noteId, up);

  @override
  String toString() => 'PickStroke($noteId, ${up ? 'up' : 'down'})';
}

/// A glissando/slide: a straight line drawn from one note to a later one,
/// referenced by their ids (like [Slur]). The start must precede the end in
/// reading order and both ids must exist, or layout throws an
/// [ArgumentError]. Model-only (no DSL shorthand).
class Glissando {
  /// Id of the note the line starts on.
  final String startId;

  /// Id of the note the line ends on.
  final String endId;

  /// Creates a glissando from [startId] to [endId].
  const Glissando(this.startId, this.endId);

  @override
  bool operator ==(Object other) =>
      other is Glissando && other.startId == startId && other.endId == endId;

  @override
  int get hashCode => Object.hash(startId, endId);

  @override
  String toString() => 'Glissando($startId -> $endId)';
}

/// A portamento between two note elements: a smooth **curved** slide line
/// (as opposed to a [Glissando]'s straight line) connecting the start and end
/// noteheads. Model-only / render-only.
class Portamento {
  /// Id of the note the slide starts on.
  final String startId;

  /// Id of the note the slide ends on.
  final String endId;

  /// Creates a portamento from [startId] to [endId].
  const Portamento(this.startId, this.endId);

  @override
  bool operator ==(Object other) =>
      other is Portamento && other.startId == startId && other.endId == endId;

  @override
  int get hashCode => Object.hash(startId, endId);

  @override
  String toString() => 'Portamento($startId -> $endId)';
}

/// A feathered (fanned) beam over a run of notes, referenced by the first
/// and last note's ids: the beam count fans from [beginBeams] at the start to
/// [endBeams] at the end (unequal → accelerando if growing, ritardando if
/// shrinking). The spanned notes are forced into one beam group regardless of
/// meter. Model-only. Both ids must exist and the start must precede the end,
/// or layout throws an [ArgumentError].
class FeatheredBeam {
  /// Id of the first note in the fan.
  final String startId;

  /// Id of the last note in the fan.
  final String endId;

  /// Number of beams at the start (≥ 1).
  final int beginBeams;

  /// Number of beams at the end (≥ 1).
  final int endBeams;

  /// Creates a feathered beam; defaults fan 1 → 4 (accelerando).
  const FeatheredBeam(
    this.startId,
    this.endId, {
    this.beginBeams = 1,
    this.endBeams = 4,
  })  : assert(beginBeams >= 1, 'beginBeams must be >= 1'),
        assert(endBeams >= 1, 'endBeams must be >= 1'),
        assert(beginBeams != endBeams, 'a feathered beam must change count');

  @override
  bool operator ==(Object other) =>
      other is FeatheredBeam &&
      other.startId == startId &&
      other.endId == endId &&
      other.beginBeams == beginBeams &&
      other.endBeams == endBeams;

  @override
  int get hashCode => Object.hash(startId, endId, beginBeams, endBeams);

  @override
  String toString() =>
      'FeatheredBeam($startId -> $endId, $beginBeams..$endBeams)';
}

/// Forces the beam over a run of notes to a fixed slant (and into one beam
/// group), referenced by the first and last note's ids. [slant] is the beam's
/// total vertical change from the first stem to the last, in staff spaces and
/// layout coordinates (y grows downward): **0 = horizontal**, positive slopes
/// down to the right, negative up to the right. Model-only. Both ids must
/// exist and the start must precede the end, or layout throws an
/// [ArgumentError].
class BeamSlant {
  /// Id of the first note under the beam.
  final String startId;

  /// Id of the last note under the beam.
  final String endId;

  /// Total vertical change (staff spaces, y-down); 0 = horizontal.
  final double slant;

  /// Creates a forced beam slant (default horizontal).
  const BeamSlant(this.startId, this.endId, {this.slant = 0});

  @override
  bool operator ==(Object other) =>
      other is BeamSlant &&
      other.startId == startId &&
      other.endId == endId &&
      other.slant == slant;

  @override
  int get hashCode => Object.hash(startId, endId, slant);

  @override
  String toString() => 'BeamSlant($startId -> $endId, slant $slant)';
}

/// A beam group the source states, referenced by its first and last note's
/// ids in one voice of one bar: the beamable notes from [startId] through
/// [endId] share one beam (rests between them are passed over). Used with
/// [Score.beamsExplicit]; groups over a barline are [CrossMeasureBeam]s.
class BeamSpan {
  /// Id of the first note under the beam.
  final String startId;

  /// Id of the last note under the beam.
  final String endId;

  /// Creates a stated beam group from [startId] to [endId].
  const BeamSpan(this.startId, this.endId);

  @override
  bool operator ==(Object other) =>
      other is BeamSpan && other.startId == startId && other.endId == endId;

  @override
  int get hashCode => Object.hash(startId, endId);

  @override
  String toString() => 'BeamSpan($startId -> $endId)';
}

/// Beams a run of notes across one or more barlines, referenced by the first
/// and last note's ids: the notes from [startId] through [endId] (which lie in
/// different measures) are drawn under a single beam that continues over the
/// barline, instead of each measure beaming on its own. Same id/order rules as
/// [Slur]. Model-only. Used for syncopation notation; the run must stay within
/// one system (a beam cannot cross a line break).
class CrossMeasureBeam {
  /// Id of the first note under the beam.
  final String startId;

  /// Id of the last note under the beam (in a later measure).
  final String endId;

  /// Creates a cross-measure beam from [startId] to [endId].
  const CrossMeasureBeam(this.startId, this.endId);

  @override
  bool operator ==(Object other) =>
      other is CrossMeasureBeam &&
      other.startId == startId &&
      other.endId == endId;

  @override
  int get hashCode => Object.hash(startId, endId);

  @override
  String toString() => 'CrossMeasureBeam($startId -> $endId)';
}

/// A sustain-pedal span: "Ped." under the start note and a release star
/// under the end note, referenced by their ids. Same id/order rules as
/// [Slur]/[Glissando]. Model-only (no DSL shorthand).
class Pedal {
  /// Id of the note the pedal presses on.
  final String startId;

  /// Id of the note the pedal releases on.
  final String endId;

  /// Creates a pedal span from [startId] to [endId].
  const Pedal(this.startId, this.endId);

  @override
  bool operator ==(Object other) =>
      other is Pedal && other.startId == startId && other.endId == endId;

  @override
  int get hashCode => Object.hash(startId, endId);

  @override
  String toString() => 'Pedal($startId -> $endId)';
}

/// A rest.
class RestElement extends MusicElement {
  /// Takes its time and space but draws nothing: a spacer that holds a voice
  /// in place (MusicXML `<forward>` or `print-object="no"`, LilyPond `s`,
  /// MEI `<space>`, ABC `x`). Without it, the notes after a gap in a voice
  /// were read too early.
  final bool hidden;

  /// Creates a rest of [duration]; [hidden] for a spacer.
  const RestElement(NoteDuration duration, {super.id, this.hidden = false})
      : super(duration: duration);

  @override
  bool operator ==(Object other) =>
      other is RestElement &&
      other.duration == duration &&
      other.id == id &&
      other.hidden == hidden;

  @override
  int get hashCode => Object.hash(duration, id, hidden);

  @override
  String toString() => 'RestElement($duration'
      '${hidden ? ', hidden' : ''}${id == null ? '' : ', id: $id'})';
}

/// Dynamic levels supported in v0.3.
enum DynamicLevel {
  /// Pianissimo.
  pp,

  /// Piano.
  p,

  /// Mezzo-piano.
  mp,

  /// Mezzo-forte.
  mf,

  /// Forte.
  f,

  /// Fortissimo.
  ff,

  // Extended levels (appended to keep the original indices stable).

  /// Pianississimo.
  ppp,

  /// Pianissississimo.
  pppp,

  /// Fortississimo.
  fff,

  /// Fortissississimo.
  ffff,

  /// Sforzando (sudden accent).
  sf,

  /// Sforzato (strong sudden accent).
  sfz,

  /// Sforzato-fortissimo.
  sffz,

  /// Forzando.
  fz,

  /// Forte-piano (loud then immediately soft).
  fp,

  /// Rinforzando.
  rf,
}

/// A dynamic marking attached to a note element (drawn centered below it,
/// under the staff — or over it when [above]).
class DynamicMarking {
  /// Id of the note element the marking belongs to.
  final String elementId;

  /// The dynamic level.
  final DynamicLevel level;

  /// Whether it stands over the staff, as a vocal line's dynamics do so the
  /// words keep the space below (MusicXML `placement="above"`).
  final bool above;

  /// The printed wording when it is more than [level] alone — "poco f",
  /// "sub. p", "f espress.", "sfzp" — or null to print the level. Words that
  /// spell dynamic letters are set in the dynamics font, the rest in italic;
  /// [level] is what playback uses (MusicXML `<other-dynamics>`).
  final String? text;

  /// Creates a dynamic marking.
  const DynamicMarking(this.elementId, this.level,
      {this.above = false, this.text});

  /// The level a dynamic's wording plays at: its last word that names a
  /// level ("poco f" → f, "f espress." → f), else the last letter of its
  /// last word made only of dynamic letters ("sfzp" → p). Null when no word
  /// is a dynamic ("cresc.").
  static DynamicLevel? levelIn(String text) {
    final words = text.split(RegExp(r'[\s.,;:()]+'));
    final levels = DynamicLevel.values.asNameMap();
    for (final word in words.reversed) {
      if (levels[word] case final level?) return level;
    }
    for (final word in words.reversed) {
      if (word.isNotEmpty && RegExp(r'^[pmfrszn]+$').hasMatch(word)) {
        return switch (word[word.length - 1]) {
          'p' => DynamicLevel.p,
          'f' => DynamicLevel.f,
          'z' => DynamicLevel.sfz,
          _ => null,
        };
      }
    }
    return null;
  }

  @override
  bool operator ==(Object other) =>
      other is DynamicMarking &&
      other.elementId == elementId &&
      other.level == level &&
      other.above == above &&
      other.text == text;

  @override
  int get hashCode => Object.hash(elementId, level, above, text);

  @override
  String toString() => 'DynamicMarking($elementId: ${text ?? level.name})';
}

/// Direction of a [Hairpin].
enum HairpinType {
  /// Opening wedge (getting louder).
  crescendo,

  /// Closing wedge (getting softer).
  diminuendo,
}

/// A crescendo/diminuendo wedge between two note elements, drawn below
/// the staff on the dynamics line.
class Hairpin {
  /// Id of the note element the wedge starts on.
  final String startId;

  /// Id of the note element the wedge ends on.
  final String endId;

  /// Whether the wedge opens (crescendo) or closes (diminuendo).
  final HairpinType type;

  /// Whether it stands over the staff, with a vocal line's dynamics
  /// (MusicXML `placement="above"`).
  final bool above;

  /// Creates a hairpin.
  const Hairpin(this.startId, this.endId, this.type, {this.above = false});

  @override
  bool operator ==(Object other) =>
      other is Hairpin &&
      other.startId == startId &&
      other.endId == endId &&
      other.type == type &&
      other.above == above;

  @override
  int get hashCode => Object.hash(startId, endId, type, above);

  @override
  String toString() => 'Hairpin($startId -> $endId, ${type.name})';
}

/// One lyric syllable attached to a note element, drawn below the staff.
class Lyric {
  /// Id of the note element the syllable sits under.
  final String elementId;

  /// The syllable text (without hyphen/extender markers).
  final String text;

  /// Whether a hyphen connects this syllable to the next one (the word
  /// continues on a later note).
  final bool hyphenToNext;

  /// Whether an extender (melisma) line follows this word-final syllable
  /// while subsequent notes carry no lyric of their own.
  final bool extender;

  /// Verse number (1-based). Verses stack top-to-bottom below the staff, each
  /// on its own baseline; syllables of the same verse never overlap.
  final int verse;

  /// Whether this syllable elides (synalepha) into the next syllable — the two
  /// are sung on the *same* note and joined by an undertie (‿). The following
  /// [Lyric] shares this [elementId] and [verse]. MusicXML `<elision>`.
  final bool elidesToNext;

  /// Creates a lyric syllable.
  const Lyric(
    this.elementId,
    this.text, {
    this.hyphenToNext = false,
    this.extender = false,
    this.verse = 1,
    this.elidesToNext = false,
  }) : assert(verse >= 1, 'verse must be >= 1');

  @override
  bool operator ==(Object other) =>
      other is Lyric &&
      other.elementId == elementId &&
      other.text == text &&
      other.hyphenToNext == hyphenToNext &&
      other.extender == extender &&
      other.verse == verse &&
      other.elidesToNext == elidesToNext;

  @override
  int get hashCode =>
      Object.hash(elementId, text, hyphenToNext, extender, verse, elidesToNext);

  @override
  String toString() => 'Lyric($elementId: "$text"'
      '${hyphenToNext ? ' -' : ''}${extender ? ' _' : ''}'
      '${elidesToNext ? ' ‿' : ''}${verse == 1 ? '' : ', v$verse'})';
}

/// Where staff text is placed relative to its anchor staff.
enum AnnotationPlacement {
  /// Text above the staff.
  above,

  /// Text below the staff.
  below,
}

/// A text annotation anchored at a note element: chord symbols, rehearsal
/// marks, tempo/expression text.
class Annotation {
  /// Id of the note element the text sits above.
  final String elementId;

  /// The text to display (e.g. `C`, `G7/B`, `Andante`).
  final String text;

  /// Staff side for this text.
  final AnnotationPlacement placement;

  /// Set in italic — expression text (*dolce*, *cresc.*) as a score states
  /// it (MusicXML `font-style="italic"`).
  final bool italic;

  /// Set in bold — tempo and character words (**Andante**).
  final bool bold;

  /// Whether this text identifies a rehearsal point.
  final bool rehearsal;

  /// Creates an annotation.
  const Annotation(
    this.elementId,
    this.text, {
    this.placement = AnnotationPlacement.above,
    this.italic = false,
    this.bold = false,
    this.rehearsal = false,
  });

  @override
  bool operator ==(Object other) =>
      other is Annotation &&
      other.elementId == elementId &&
      other.text == text &&
      other.placement == placement &&
      other.italic == italic &&
      other.bold == bold &&
      other.rehearsal == rehearsal;

  @override
  int get hashCode =>
      Object.hash(elementId, text, placement, italic, bold, rehearsal);

  @override
  String toString() => 'Annotation($elementId: "$text"'
      '${placement == AnnotationPlacement.above ? '' : ', below'}'
      '${italic ? ', italic' : ''}${bold ? ', bold' : ''})';
}

/// The quality of a [ChordSymbol]: MusicXML's full `<kind>` vocabulary.
/// [musicXmlKind] is the MusicXML `<kind>` value; [suffix] is what follows
/// the root in the printed symbol (`Cmaj7` = root `C` + suffix `maj7`);
/// [tones] the chord degrees it sounds, each with its semitones above the
/// root.
///
/// The first fifteen kinds are the original vocabulary and keep their
/// meaning (and their index). Whatever a kind does not name — `add9`, `b9`,
/// `#11`, `omit3` — is a [ChordDegree] on the symbol.
///
/// ⚠️ Where MusicXML leaves a voicing open, [tones] follows LilyPond 2.24's
/// `\chordmode`, which the playback oracle measures against: a dominant or
/// major THIRTEENTH leaves out the eleventh (it clashes with the major
/// third), a MINOR thirteenth keeps it.
enum ChordSymbolKind {
  /// Major triad (no suffix).
  major('major', '', {1: 0, 3: 4, 5: 7}),

  /// Minor triad (`m`).
  minor('minor', 'm', {1: 0, 3: 3, 5: 7}),

  /// Diminished triad (`dim`).
  diminished('diminished', 'dim', {1: 0, 3: 3, 5: 6}),

  /// Augmented triad (`aug`).
  augmented('augmented', 'aug', {1: 0, 3: 4, 5: 8}),

  /// Dominant seventh (`7`).
  dominantSeventh('dominant', '7', {1: 0, 3: 4, 5: 7, 7: 10}),

  /// Major seventh (`maj7`).
  majorSeventh('major-seventh', 'maj7', {1: 0, 3: 4, 5: 7, 7: 11}),

  /// Minor seventh (`m7`).
  minorSeventh('minor-seventh', 'm7', {1: 0, 3: 3, 5: 7, 7: 10}),

  /// Half-diminished seventh (`m7♭5`).
  halfDiminishedSeventh('half-diminished', 'm7b5', {1: 0, 3: 3, 5: 6, 7: 10}),

  /// Diminished seventh (`dim7`). Its seventh is doubly flattened, so it is
  /// spelled as a seventh (degree 7), not a sixth.
  diminishedSeventh('diminished-seventh', 'dim7', {1: 0, 3: 3, 5: 6, 7: 9}),

  /// Minor/major seventh (`mMaj7`).
  minorMajorSeventh('major-minor', 'mMaj7', {1: 0, 3: 3, 5: 7, 7: 11}),

  /// Major sixth (`6`).
  sixth('major-sixth', '6', {1: 0, 3: 4, 5: 7, 6: 9}),

  /// Minor sixth (`m6`).
  minorSixth('minor-sixth', 'm6', {1: 0, 3: 3, 5: 7, 6: 9}),

  /// Dominant ninth (`9`).
  dominantNinth('dominant-ninth', '9', {1: 0, 3: 4, 5: 7, 7: 10, 9: 14}),

  /// Suspended fourth (`sus4`).
  suspendedFourth('suspended-fourth', 'sus4', {1: 0, 4: 5, 5: 7}),

  /// Suspended second (`sus2`).
  suspendedSecond('suspended-second', 'sus2', {1: 0, 2: 2, 5: 7}),

  /// Major ninth (`maj9`).
  majorNinth('major-ninth', 'maj9', {1: 0, 3: 4, 5: 7, 7: 11, 9: 14}),

  /// Minor ninth (`m9`).
  minorNinth('minor-ninth', 'm9', {1: 0, 3: 3, 5: 7, 7: 10, 9: 14}),

  /// Dominant eleventh (`11`).
  dominantEleventh(
      'dominant-11th', '11', {1: 0, 3: 4, 5: 7, 7: 10, 9: 14, 11: 17}),

  /// Major eleventh (`maj11`).
  majorEleventh(
      'major-11th', 'maj11', {1: 0, 3: 4, 5: 7, 7: 11, 9: 14, 11: 17}),

  /// Minor eleventh (`m11`).
  minorEleventh('minor-11th', 'm11', {1: 0, 3: 3, 5: 7, 7: 10, 9: 14, 11: 17}),

  /// Dominant thirteenth (`13`), without the eleventh, as LilyPond voices
  /// it.
  dominantThirteenth(
      'dominant-13th', '13', {1: 0, 3: 4, 5: 7, 7: 10, 9: 14, 13: 21}),

  /// Major thirteenth (`maj13`), without the eleventh.
  majorThirteenth(
      'major-13th', 'maj13', {1: 0, 3: 4, 5: 7, 7: 11, 9: 14, 13: 21}),

  /// Minor thirteenth (`m13`), WITH the eleventh, as LilyPond voices it.
  minorThirteenth(
      'minor-13th', 'm13', {1: 0, 3: 3, 5: 7, 7: 10, 9: 14, 11: 17, 13: 21}),

  /// Augmented seventh (`aug7`): an augmented triad with a minor seventh.
  augmentedSeventh('augmented-seventh', 'aug7', {1: 0, 3: 4, 5: 8, 7: 10}),

  /// Neapolitan (`N6`): a major triad, on the lowered second degree the
  /// [ChordSymbol.root] names.
  neapolitan('Neapolitan', 'N6', {1: 0, 3: 4, 5: 7}),

  /// Italian augmented sixth (`It+6`).
  ///
  /// ⚠️ The augmented-sixth kinds count from the chord's BASS note in its
  /// usual position (A♭ C F♯ in C is an A♭ It+6), so [ChordSymbol.root] is
  /// that bass, and the sixth is augmented (degree 6, ten semitones).
  italian('Italian', 'It+6', {1: 0, 3: 4, 6: 10}),

  /// French augmented sixth (`Fr+6`): A♭ C D F♯ on A♭.
  french('French', 'Fr+6', {1: 0, 3: 4, 4: 6, 6: 10}),

  /// German augmented sixth (`Ger+6`): A♭ C E♭ F♯ on A♭.
  german('German', 'Ger+6', {1: 0, 3: 4, 5: 7, 6: 10}),

  /// The Tristan chord (`Tristan`): F B D♯ G♯ on F.
  tristan('Tristan', 'Tristan', {1: 0, 4: 6, 6: 10, 9: 15}),

  /// A pedal point (`ped`): the root alone.
  pedal('pedal', 'ped', {1: 0}),

  /// A power chord (`5`): root and fifth.
  power('power', '5', {1: 0, 5: 7}),

  /// A chord no other kind names: the root alone, plus the [ChordDegree]s
  /// MusicXML spells it out with.
  ///
  /// ⚠️ Its suffix is empty, so a text format (ABC, MEI, kern, a chord name)
  /// writes it as its root and degrees, and reads that back as a major
  /// chord.
  other('other', '', {1: 0}),

  /// No chord (`N.C.`): silence in a chord track. [ChordSymbol.text] is
  /// `N.C.` whatever the root, and it sounds nothing.
  ///
  /// ⚠️ MusicXML still gives a `none` harmony a root, so the model keeps one;
  /// read from text (`N.C.`) it is C.
  none('none', 'N.C.', {});

  const ChordSymbolKind(this.musicXmlKind, this.suffix, this.tones);

  /// The MusicXML `<kind>` value.
  final String musicXmlKind;

  /// The printed suffix after the root note name.
  final String suffix;

  /// The chord degrees this kind sounds (1 for the root, 3 for the third,
  /// ...), each with its semitones above the root, in root position.
  final Map<int, int> tones;
}

/// Semitones above the root of each chord degree as an added [ChordDegree]
/// counts it: major and perfect intervals except a MINOR seventh, as MusicXML
/// (and LilyPond's chord mode) counts an added degree. Degrees past 13 have
/// none.
const Map<int, int> chordDegreeSemitones = {
  1: 0, 2: 2, 3: 4, 4: 5, 5: 7, 6: 9, 7: 10, //
  8: 12, 9: 14, 10: 16, 11: 17, 12: 19, 13: 21,
};

/// What a [ChordDegree] does to its chord's [ChordSymbolKind.tones]: the
/// MusicXML `<degree-type>` values.
enum ChordDegreeType {
  /// Adds a degree the kind does not have (`add9`, `b9` over a seventh).
  add,

  /// Raises or lowers a degree the kind already has (`b5`, `#5`).
  alter,

  /// Leaves a degree of the kind out (`omit3`).
  subtract,
}

/// One degree added to, altered in or taken out of a [ChordSymbol]'s chord —
/// MusicXML's `<degree>`, the part of a lead-sheet symbol after its quality:
/// `add9`, `b9`, `#11`, `omit3`.
///
/// ⚠️ [alter] counts as MusicXML counts it, which depends on [type]. For an
/// [ChordDegreeType.add] it is relative to [chordDegreeSemitones] (a
/// dominant chord's degrees, so an added 7 with alter 0 is a MINOR seventh
/// and a major seventh is alter +1); for an [ChordDegreeType.alter] it is
/// relative to the degree the kind already has. A [ChordDegreeType.subtract]
/// ignores it.
class ChordDegree {
  /// The degree: 1 for the root, 3 for the third, 9 for the ninth, ...
  final int value;

  /// Semitones the degree is raised (positive) or lowered (negative) by.
  final int alter;

  /// Whether the degree is added, altered or subtracted.
  final ChordDegreeType type;

  /// Creates a degree of any [type].
  const ChordDegree(this.value,
      {this.alter = 0, this.type = ChordDegreeType.add});

  /// An added degree: `add9` is `ChordDegree.add(9)`, and `b9` over a seventh
  /// chord `ChordDegree.add(9, alter: -1)`.
  const ChordDegree.add(this.value, {this.alter = 0})
      : type = ChordDegreeType.add;

  /// A degree of the kind, altered: `b5` is `ChordDegree.alter(5, -1)`.
  const ChordDegree.alter(this.value, this.alter)
      : type = ChordDegreeType.alter;

  /// A degree left out: `omit3` is `ChordDegree.subtract(3)`.
  const ChordDegree.subtract(this.value)
      : alter = 0,
        type = ChordDegreeType.subtract;

  /// This degree with the given fields replaced.
  ChordDegree copyWith({int? value, int? alter, ChordDegreeType? type}) =>
      ChordDegree(value ?? this.value,
          alter: alter ?? this.alter, type: type ?? this.type);

  /// The degree as a chord symbol prints it: `add9`, `b9`, `#11`, `omit3`.
  /// An unaltered added degree says `add`; an altered one shows only its
  /// accidentals, whether it is added or altered.
  String get text {
    if (type == ChordDegreeType.subtract) return 'omit$value';
    if (type == ChordDegreeType.add && alter == 0) return 'add$value';
    return '${alter > 0 ? '#' * alter : 'b' * -alter}$value';
  }

  @override
  bool operator ==(Object other) =>
      other is ChordDegree &&
      other.value == value &&
      other.alter == alter &&
      other.type == type;

  @override
  int get hashCode => Object.hash(value, alter, type);

  @override
  String toString() => 'ChordDegree(${type.name} $value'
      '${alter == 0 ? '' : ', alter $alter'})';
}

/// A structured chord symbol (lead-sheet harmony) anchored above a note
/// element by [elementId]: a [root] note, a [quality], and an optional slash
/// [bass]. Unlike a free-text [Annotation], the root/bass are real [Pitch]es,
/// so the symbol transposes correctly. The **octave** of [root]/[bass] is
/// ignored — a chord symbol is a pitch class — so equality compares only the
/// step and alteration.
///
/// A chord track keeps a rhythm of its own, which three optional fields
/// carry; each defaults to what a symbol over a note has always meant:
/// - [offset]: from the anchor note's onset to the chord's own (a chord that
///   falls between two melody notes, or several chords over one long note);
/// - [duration]: how long it sounds, when it stops before the next symbol
///   (a rest in the chord track);
/// - [voicingOctave]: the octave its root sounds in, when the source states
///   one (a LilyPond `\chordmode` root written `c,`).
///
/// A slash [bass] that is a chord tone (matched by spelling, as LilyPond
/// does) inverts the chord: played, that tone and every tone above it move
/// down an octave, so it sounds lowest and only once. [addedBass] says the
/// bass is added under the whole chord instead (LilyPond's `c/+e`).
///
/// What the [quality] does not name is in [degrees]: `G7(b9)` is a dominant
/// seventh with an added flat ninth, `Csus4(add9)` a suspended fourth with an
/// added ninth, `C6/9` a sixth with an added ninth. [tones] is the chord
/// they make together.
class ChordSymbol {
  /// Id of the note element the symbol sits above.
  final String elementId;

  /// The chord root (octave ignored).
  final Pitch root;

  /// The chord quality.
  final ChordSymbolKind quality;

  /// The slash-chord bass (octave ignored), or null.
  final Pitch? bass;

  /// Time, in whole notes, from the onset of the [elementId] note to the
  /// chord's own onset. Zero (the default) puts the chord on its note.
  ///
  /// Readers keep it inside the anchor's bar where they can: the anchor is
  /// the note sounding when the chord starts, so the offset is usually
  /// positive and shorter than that note.
  final Fraction offset;

  /// How long the chord sounds, in whole notes, or null (the default) for
  /// "until the next chord symbol" (the last: to the end of the music).
  final Fraction? duration;

  /// The octave the root sounds in when the chord is played (scientific
  /// numbering: 4 is the middle-C octave), or null (the default) to voice it
  /// from middle C up, as LilyPond plays an unmarked `\chordmode` root.
  final int? voicingOctave;

  /// Whether [bass] is added below the full chord (LilyPond `c/+e`) rather
  /// than inverting it: then a chord tone of the same pitch class still
  /// sounds above it. False by default.
  final bool addedBass;

  /// The degrees added to, altered in or left out of the [quality]'s chord,
  /// in the order they are written. Empty (the default) for the plain
  /// [quality].
  final List<ChordDegree> degrees;

  /// Creates a chord symbol on [elementId].
  const ChordSymbol(
    this.elementId,
    this.root,
    this.quality, {
    this.bass,
    this.offset = Fraction.zero,
    this.duration,
    this.voicingOctave,
    this.addedBass = false,
    this.degrees = const [],
  });

  /// The chord degrees this symbol sounds — its [quality]'s
  /// [ChordSymbolKind.tones] with the [degrees] applied — each with its
  /// semitones above the root, in root position.
  ///
  /// An added degree counts from [chordDegreeSemitones], an altered one from
  /// the degree the kind has (or, when it has none, from
  /// [chordDegreeSemitones] too); a subtracted one is dropped. A degree with
  /// no semitone count (past 13) is ignored.
  Map<int, int> get tones {
    final out = Map<int, int>.of(quality.tones);
    for (final d in degrees) {
      switch (d.type) {
        case ChordDegreeType.subtract:
          out.remove(d.value);
        case ChordDegreeType.add:
          if (chordDegreeSemitones[d.value] case final s?) {
            out[d.value] = s + d.alter;
          }
        case ChordDegreeType.alter:
          if (out[d.value] ?? chordDegreeSemitones[d.value] case final s?) {
            out[d.value] = s + d.alter;
          }
      }
    }
    return out;
  }

  /// This symbol with the given fields replaced. The nullable [bass],
  /// [duration] and [voicingOctave] are cleared with [clearBass],
  /// [clearDuration] and [clearVoicingOctave].
  ChordSymbol copyWith({
    String? elementId,
    Pitch? root,
    ChordSymbolKind? quality,
    Pitch? bass,
    bool clearBass = false,
    Fraction? offset,
    Fraction? duration,
    bool clearDuration = false,
    int? voicingOctave,
    bool clearVoicingOctave = false,
    bool? addedBass,
    List<ChordDegree>? degrees,
  }) =>
      ChordSymbol(
        elementId ?? this.elementId,
        root ?? this.root,
        quality ?? this.quality,
        bass: clearBass ? null : (bass ?? this.bass),
        offset: offset ?? this.offset,
        duration: clearDuration ? null : (duration ?? this.duration),
        voicingOctave:
            clearVoicingOctave ? null : (voicingOctave ?? this.voicingOctave),
        addedBass: addedBass ?? this.addedBass,
        degrees: degrees ?? this.degrees,
      );

  /// The printed symbol, e.g. `Cmaj7`, `G7/B`, `F#m7b5`, `G7(b9)`,
  /// `C6/9`, `Csus4(add9)`; `N.C.` for [ChordSymbolKind.none].
  String get text {
    if (quality == ChordSymbolKind.none) return 'N.C.';
    return '${_name(root)}$suffixText'
        '${bass == null ? '' : '/${_name(bass!)}'}';
  }

  /// The printed symbol between the root and the slash bass: the
  /// [quality]'s suffix and the [degrees], written as lead sheets write them.
  ///
  /// A suspended chord with an added seventh (and ninth, and thirteenth)
  /// stacks them in front, `7sus4`/`9sus4`/`13sus4`; a sixth chord with an
  /// added ninth is `6/9`; a lone added degree on a plain triad is `add9`.
  /// Any other degrees follow in parentheses, `7(b9,#11)`.
  String get suffixText {
    var suffix = quality.suffix;
    final rest = [...degrees];
    bool has(int value) => rest.any((d) =>
        d.type == ChordDegreeType.add && d.value == value && d.alter == 0);
    void take(int value) => rest.removeAt(rest.indexWhere((d) =>
        d.type == ChordDegreeType.add && d.value == value && d.alter == 0));
    if ((quality == ChordSymbolKind.suspendedFourth ||
            quality == ChordSymbolKind.suspendedSecond) &&
        has(7)) {
      take(7);
      var top = 7;
      if (has(9)) {
        take(9);
        top = 9;
        if (has(13)) {
          take(13);
          top = 13;
        }
      }
      suffix = '$top$suffix';
    } else if ((quality == ChordSymbolKind.sixth ||
            quality == ChordSymbolKind.minorSixth) &&
        has(9)) {
      take(9);
      suffix = '$suffix/9';
    }
    if (rest.isEmpty) return suffix;
    if (suffix.isEmpty &&
        rest.length == 1 &&
        rest.single.type == ChordDegreeType.add &&
        rest.single.alter == 0) {
      return rest.single.text;
    }
    return '$suffix(${rest.map((d) => d.text).join(',')})';
  }

  static String _name(Pitch pitch) {
    const acc = {2: '##', 1: '#', 0: '', -1: 'b', -2: 'bb'};
    return '${pitch.step.name.toUpperCase()}${acc[pitch.alter]}';
  }

  @override
  bool operator ==(Object other) =>
      other is ChordSymbol &&
      other.elementId == elementId &&
      other.root.step == root.step &&
      other.root.alter == root.alter &&
      other.quality == quality &&
      other.bass?.step == bass?.step &&
      other.bass?.alter == bass?.alter &&
      other.offset == offset &&
      other.duration == duration &&
      other.voicingOctave == voicingOctave &&
      other.addedBass == addedBass &&
      listEquals(other.degrees, degrees);

  @override
  int get hashCode => Object.hash(
        elementId,
        root.step,
        root.alter,
        quality,
        bass?.step,
        bass?.alter,
        offset,
        duration,
        voicingOctave,
        addedBass,
        Object.hashAll(degrees),
      );

  @override
  String toString() {
    final extras = [
      if (offset != Fraction.zero) '+$offset',
      if (duration != null) 'for $duration',
      if (voicingOctave != null) 'octave $voicingOctave',
      if (addedBass) 'added bass',
    ];
    return 'ChordSymbol($elementId: "$text"'
        '${extras.isEmpty ? '' : ', ${extras.join(', ')}'})';
  }
}

/// A breath / pause symbol drawn after a note, above the top of the staff.
enum BreathSymbol {
  /// A comma (breath mark).
  comma,

  /// A caesura ("railroad tracks" — a longer break / grand pause).
  caesura,
}

/// Places a [BreathSymbol] after the note element with [noteId] — a breath
/// mark or caesura above the staff. Round-trips as MusicXML
/// `<breath-mark>` / `<caesura>`.
class BreathMark {
  /// Id of the note the symbol follows.
  final String noteId;

  /// Which symbol to draw.
  final BreathSymbol symbol;

  /// Marks a breath / caesura after [noteId].
  const BreathMark(this.noteId, this.symbol);

  @override
  bool operator ==(Object other) =>
      other is BreathMark && other.noteId == noteId && other.symbol == symbol;

  @override
  int get hashCode => Object.hash(noteId, symbol);

  @override
  String toString() => 'BreathMark($noteId, ${symbol.name})';
}

/// A laissez-vibrer ("let vibrate", l.v.) tie: a short curved tie trailing off
/// the right of [noteId] with no destination note — the ring-on notation for
/// piano, harp, vibraphone and cymbals. One is drawn per notehead of the
/// (possibly chord) element. [down] forces the curve below (true) or above
/// (false) the note; null follows the note's stem direction like an ordinary
/// tie.
class LaissezVibrer {
  /// Id of the note the l.v. tie hangs off.
  final String noteId;

  /// Curve direction override: true = below, false = above, null = auto
  /// (opposite the stem, as a normal tie).
  final bool? down;

  /// Marks [noteId] with a laissez-vibrer tie.
  const LaissezVibrer(this.noteId, {this.down});

  @override
  bool operator ==(Object other) =>
      other is LaissezVibrer && other.noteId == noteId && other.down == down;

  @override
  int get hashCode => Object.hash(noteId, down);

  @override
  String toString() => 'LaissezVibrer($noteId${down == null ? '' : ', '
      '${down! ? 'down' : 'up'}'})';
}

/// Figured-bass figures under a bass note (thoroughbass / continuo),
/// referenced by the note's id. [figures] are the stacked rows top-to-bottom —
/// each a short spec string of digits and alterations rendered with the SMuFL
/// figured-bass glyphs: digits `0`–`9`, `#`/`♯`, `b`/`♭`, `n`/`♮` and `+`
/// (e.g. `6`, `#6`, `b7`, `4+`). Drawn below the staff, aligned under the note;
/// ignored by tab rendering.
class FiguredBass {
  /// Id of the bass note the figures sit under.
  final String noteId;

  /// The figure rows, top to bottom (e.g. `['6', '4']` for a 6/4 chord).
  /// A trailing underscore extends that row; `'_'` alone is a continuation
  /// line without a printed figure.
  final List<String> figures;

  /// Creates a figured-bass stack on [noteId].
  const FiguredBass(this.noteId, this.figures);

  @override
  bool operator ==(Object other) =>
      other is FiguredBass &&
      other.noteId == noteId &&
      listEquals(other.figures, figures);

  @override
  int get hashCode => Object.hash(noteId, Object.hashAll(figures));

  @override
  String toString() => 'FiguredBass($noteId: ${figures.join('/')})';
}

/// A jazz / brass articulation attached to a note — a short gestural line
/// drawn just before or after the notehead (from a SMuFL brass glyph). These
/// round-trip as standard MusicXML `<articulations>`.
enum JazzArticulation {
  /// Scoop — slides up into the note from below (drawn before the notehead).
  scoop,

  /// Doit — a short upward flick off the end of the note (drawn after).
  doit,

  /// Fall (falloff) — drops away below the note at its end (drawn after).
  fall,

  /// Plop — drops into the note from above (drawn before the notehead).
  plop,

  /// Lift — a longer upward gesture off the note's end (drawn after).
  lift,

  /// Flip — an upper-neighbour flip off the note's end (drawn after).
  flip,

  /// Smear — a smeared slide up into the note (drawn before the notehead).
  smear,

  /// Bend — the note bends up and back at its end (drawn after).
  bend;

  /// Whether the mark is drawn before (left of) the notehead rather than
  /// after it.
  bool get isBefore => this == scoop || this == plop || this == smear;

  /// Whether the mark is anchored to the top notehead (a rising gesture)
  /// rather than the bottom.
  bool get rises =>
      this == doit ||
      this == plop ||
      this == lift ||
      this == flip ||
      this == bend;
}

/// Marks a note element with a [JazzArticulation], referenced by its id.
/// Rendered by the notation engine (not tab).
class JazzMark {
  /// Id of the marked note.
  final String noteId;

  /// Which jazz articulation to draw.
  final JazzArticulation type;

  /// Marks [noteId] with [type].
  const JazzMark(this.noteId, this.type);

  @override
  bool operator ==(Object other) =>
      other is JazzMark && other.noteId == noteId && other.type == type;

  @override
  int get hashCode => Object.hash(noteId, type);

  @override
  String toString() => 'JazzMark($noteId, ${type.name})';
}

/// An ottava bracket: the spanned elements are written an octave off
/// their sounding pitch, with a dashed bracket marking the range.
class Ottava {
  /// Id of the first spanned note element.
  final String startId;

  /// Id of the last spanned note element (inclusive).
  final String endId;

  /// False = 8va (bracket above; written an octave lower than sounding),
  /// true = 8vb (bracket below; written an octave higher).
  final bool down;

  /// Creates an ottava span.
  const Ottava(this.startId, this.endId, {this.down = false});

  @override
  bool operator ==(Object other) =>
      other is Ottava &&
      other.startId == startId &&
      other.endId == endId &&
      other.down == down;

  @override
  int get hashCode => Object.hash(startId, endId, down);

  @override
  String toString() => 'Ottava($startId -> $endId, ${down ? '8vb' : '8va'})';
}

/// An extended trill: a `tr` above [startId] followed by a wavy line running to
/// the end of [endId] (a single note if [startId] == [endId]). Drawn above the
/// staff. Use this instead of `Ornament.trill` when the trill should show its
/// duration with a wiggle line.
class TrillExtension {
  /// Id of the note the trill starts on.
  final String startId;

  /// Id of the last note the wavy line reaches (inclusive).
  final String endId;

  /// Written chromatic alteration of the upper auxiliary, from -2 to 2.
  /// Null means there is no explicit accidental on the trill.
  final int? auxiliaryAlter;

  /// Creates an extended-trill span from [startId] to [endId].
  const TrillExtension(this.startId, this.endId, {this.auxiliaryAlter})
      : assert(auxiliaryAlter == null ||
            (auxiliaryAlter >= -2 && auxiliaryAlter <= 2));

  @override
  bool operator ==(Object other) =>
      other is TrillExtension &&
      other.startId == startId &&
      other.endId == endId &&
      other.auxiliaryAlter == auxiliaryAlter;

  @override
  int get hashCode => Object.hash(startId, endId, auxiliaryAlter);

  @override
  String toString() => 'TrillExtension($startId -> $endId'
      '${auxiliaryAlter == null ? '' : ', auxiliaryAlter: $auxiliaryAlter'})';
}
