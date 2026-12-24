# Public API reference

This guide describes the score, layout, and editing interfaces in
crisp_notation 0.15. For signatures and constructor options, see the Dart API
reference for [crisp_notation_core](https://pub.dev/documentation/crisp_notation_core/0.15.0/)
and [crisp_notation](https://pub.dev/documentation/crisp_notation/0.15.0/).
The [workflows](WORKFLOWS.md) show how to put the APIs together.

## Choose a score model

| Use | Model |
| --- | --- |
| A single staff, including polyphony within that staff | `Score` containing a list of `Measure` values |
| A keyboard score with a paired upper and lower staff | `GrandStaff` |
| Several staves aligned in one system | `StaffSystem` |
| Parts that line-break or paginate together | `MultiPartScore` |

A `Score` carries a clef, key, initial meter and tempo, and measures.
Elements describe notes, chords, and rests. A measure can contain up to four
voices. A `TupletSpan` addresses a range within one voice and one measure.
Nested tuplets multiply their timing ratios. An unmetered score has a null
`timeSignature`. Use `Score.simple` to build short scores from note strings,
or use the model constructors and copy methods for programmatic editing.

Keep element IDs unique within the document if you use hit testing,
selection, or overlays. IDs also anchor ties, slurs, and other features.
Preserve existing IDs when an edit should keep those references attached.
Treat lists passed to model values as immutable so value comparison and
layout caching stay valid.

Use `linkedPart` and `withLinkedPart` to edit one part while carrying
score-wide measure structure across the other parts. Use `withOssia` or
`withDivisi` for staves that appear only where they have music, and
`cutawayParts` to draw whole parts that way (a cutaway score); an ossia is
drawn at cue size (`cueParts`, `StaffSystem.cueStaves`, `cueStaffScale` of a
staff space, its bottom line where a full staff's would be, and
`StaffSystemLayout.staffPositionY` maps its lines). When a system
hides staves, the corresponding layout keeps a mapping back to document part
indices.

## Units and conventions

| Value | Convention |
| --- | --- |
| Pitch | Scientific pitch notation. C4 is MIDI 60, and octaves change at C. `Pitch` carries the written spelling and supports cent offsets. |
| Staff position | `Pitch.staffPosition(clef)` is zero on the bottom staff line and increases by one per line or space upward. `Clef.pitchAt` maps back to pitch. |
| Musical time | `Fraction` counts exact fractions of a whole note. A quarter note is `1/4`. `Measure.effectiveDurationAt` includes tuplet scaling. |
| Bar number | `Score.barNumberAt` counts from 1, skips pickups, and counts every bar a multi-measure rest stands for. A bar with `Measure.number` takes that number, and later bars count on from it. The measure-number overlay, the MusicXML `<measure number>`, the MEI `@n` and MuseScore's `<noOffset>` all use it; MuseScore `<irregular>` bars read as uncounted. |
| Layout geometry | Staff spaces, with one space equal to the gap between adjacent staff lines. The origin of a staff layout is its top line at the left edge, and y increases downwards. |
| Flutter scale | `staffSpace` is pixels per staff space. Views that fit to width can compute it from their constraints. |
| Printed size | `Spatium` converts staff space to a physical size, and `pageMetricsFor` converts paper and margins into the layout's units. |
| Source page | `ScoreMetadata.pageSetup` holds the paper, staff size, margins and system/staff distances a file states (MusicXML `<defaults>` and MEI `<scoreDef>` `page.*`/`vu.height`, read and written; MEI carries no system or staff distances); `PageSetup.metrics` gives its `PageMetrics`, and the CLI sets PDFs on it unless `--paper`/`--staff-pt` say otherwise. |

Use `ChordSymbolKind` for MusicXML chord kinds and `ChordSymbol.degrees`
for additions, alterations, and omissions such as those in `G7(b9,#11)`.
The theory API also includes intervals, scales, harmony, Roman numerals,
figured bass, chord identification, key finding, voice leading, and
pitch-class and twelve-tone analysis.

## Create layouts and exports

Load the engraving font's SMuFL metadata into `LayoutSettings`. A layout
contains the positioned glyphs, lines, curves, text, and element hit geometry.
Identical model data and settings produce identical layout geometry. The
platform's rasterizer determines how rendered pixels look.

| Use | Entry point |
| --- | --- |
| A single staff or tab staff | `LayoutEngine.layout` or `TabLayoutEngine.layout` |
| Staves aligned across the same measure columns | `layoutStaffSystem` or `layoutGrandStaff` |
| Wrapped notation | `layoutSystems`, `layoutStaffSystemSystems`, or `layoutGrandStaffSystems` |
| Pages for a staff or ensemble | `layoutPages` or `layoutMultiPartPages` |
| SVG | `scoreToSvg`, `grandStaffToSvg`, or the system SVG writers |
| Vector PDF | `scoreLayoutToPdf`, `pagedLayoutToPdf`, or `multiPartPagesToPdf` |

Wrapped layouts use a shared width in staff spaces. In `layoutSystems`,
`layoutStaffSystemSystems`, `layoutPages`, and `layoutMultiPartPages`,
`justifyLast: true` also stretches the last system toward the right margin
when justification is enabled. Pagination packs systems within the page
content box, with margins and optional vertical justification. Set
`firstPageTop` to reserve room for a title block. The multipart paged
layout can also reserve a first-system indent for part names. Page spacers
(`spacers`, extra room in staff spaces) and free text (`textFrames`, a
`TextFrame` each) stand above the system that opens at their bar, which
always opens one: `MultiPartScore` carries them, `layoutPages` takes them
as arguments, and each page lists its `PositionedTextFrame`s for the PDF
writer and the Flutter page view to draw.

SVG can embed an engraving font. Supply the font bytes when writing PDF,
and use `PdfTextFont` for lyrics and markings that need a custom text font.
The PDF writer subsets supported fonts, and `subsetSvgFonts` can subset the
fonts already embedded in SVG. Flutter also supplies `exportScoreToPng` and
`exportScoreToSvg` for a single score.

The layout supports staff and percussion notation, grand staff,
cross-staff notation, dynamics, lyrics, harmony symbols, and tablature with
optional string assignments. For tablature, set a `Tuning` and preserve
`TabVoicing` when you need the exact strings from an imported score.
`NoteElement.tieToNext` ties all matching pitches on consecutive notes in
the same voice. Use `withTiedPitches` to select which chord tones continue.
In `Score.simple`, `c4+e4~:h c4+e4:h` ties E4 and reattacks C4.
Staff layout, tablature, and MIDI use that selection. MusicXML, MEI,
MuseScore, Humdrum `**kern`, LilyPond, ABC, and GPIF read and write individual
chord ties.
The legacy Guitar Pro reader recovers them from each string's tie destination.
MEI stores ties on individual notes within a chord. Humdrum marks the tied
pitch's subtoken with `[` at the start, `_` in the middle, and `]` at the end.
For example, `2c [2e` followed by `2c 2e]` sustains E4 and reattacks C4.
In LilyPond, `<c' e'~>2 <c' e'>2` expresses the same tie. Putting the
`~` after the chord duration ties every matching pitch.
In ABC with `L:1/4`, write `[CE-]2 [CE]2` to tie E4. Put the hyphen after
the chord length to tie every matching pitch, as in `[CE]2- [CE]2`.
When an inline tempo splits an ABC chord, the intermediate fragments tie
every pitch. The final fragment carries the chord's original ties.
Braille export writes voices 2–4 of a bar after voice 1 as full-measure
in-accord parts (`⠣⠜`), each with its own accidentals, dynamics, slurs and
hairpins within the voice and an octave mark on its first note; marks
between voices are not written. Further voices that all sound over only
the same stretch of the bar (hidden rests elsewhere), beginning and ending
with voice 1's notes, make a part-measure in-accord: `⠨⠅` around the
stretch and `⠐⠂` before each further voice's part. `grandStaffToBraille` writes a keyboard part's two
staves as parallels (`⠨⠜` right hand over `⠸⠜` left), section by section
or, with `barOverBar`, each left-hand bar in its right-hand bar's column,
and `multiPartToBraille` uses it for every braced pair; `brailleLines` sets
braille in lines of a given width, breaking between bars, and
`braillePages` on pages whose top line carries a centred running head and
the page number, parted by form feeds.
Braille export marks the ties in voice 1 of each staff. When a pitch
reattacks in both chords, each sustained pitch gets its own tie sign.
The octave interval uses dots 3 and 6. A unison with the written note uses
the same cell with an octave mark. Octaves 0 and 8 use doubled end signs.
Braille places a dynamic at the affected note. A dynamic anchored to a
rest moves to the next note in the voice. Hairpin signs enclose
the notes in the wedge's range, through any intervening rests.
MusicXML round trips preserve multiple supported dynamics at one anchor,
including each mark's order and placement above or below the staff.
A worded dynamic (`DynamicMarking.text`: "poco f", "sfzp") prints its
dynamic letters in the music font and its other words in italic, and plays
at `level`. MusicXML carries it as `<other-dynamics>`, MEI as `<dynam>`
text, MuseScore as an `other-dynamics` `<Dynamic>` with its `<text>` and
LilyPond as `#(make-dynamic-script …)` (inline or bound to a variable);
other formats keep the level only.
A dynamic direction with a voice label waits for the next visible
note or rest in that voice. Export writes the voice of the anchor.
A voiced wedge starts at the next note in its named voice and ends on
the last note in that voice at its stop. MusicXML export writes voice
labels on both wedge directions.
The next pitched note after a word sign receives an octave mark.
Braille places bowing before an arpeggio, then writes staccato or staccatissimo,
accents, and tenuto before the affected note's accidental and octave sign.
Fermatas, breath marks, and caesuras follow the note and its chord intervals.
An anchored `BreathMark` takes precedence over a note's breath articulation,
so a MusicXML breath mark represented in both places appears once.
The extended marks — spiccato, stress, unstress, soft accent, snap
pizzicato, stopped, open, double and triple tonguing, and the schleifer,
Haydn and vertical-turn ornaments — round-trip through MusicXML, MEI and
MuseScore. Stopped and open sit above the staff with the bowing marks; the
rest stack on the notehead side. MEI writes the three ornaments as a
generic `<ornam>` naming the SMuFL glyph. LilyPond, ABC, kern and braille
keep only the marks they have a form for and drop the others rather than
substitute a different mark.
Braille writes a note-attached trill, mordent, or turn before the affected
note's accidental and octave sign. An accidental on a trill's auxiliary
note comes before the trill sign and leaves the measure's accidental state intact.
An extended trill over several notes uses one opening trill sign with two
continuation dots and a termination sign after the last affected note's ties.
The next pitched note receives an octave sign. An extension confined to one
note uses the ordinary trill sign. MusicXML imports an upper auxiliary
accidental attached to the trill mark or the start of its wavy line. MusicXML
export writes it above the trill mark, and braille places it before the trill sign.
Braille uses the general glissando sign for `Glissando` and `Portamento`.
The sign follows an affected pitch and, for the last pitch of an event,
its closing slur sign. Model spans attach to whole chords, so the glide
sign follows each chord tone. A passage with intervening music uses a
doubled opening sign and a single sign before the destination. An
otherwise empty measure crossed by the slide encloses a glide sign
between explicit barline signs.
Braille writes fingerings after a note's augmentation dots or after its
chord interval, before following slur, slide, or tie signs. Explicit pitch
indices keep fingerings on the associated intervals, including when a
chord has unfingered tones. Without indices, a complete fingering stack
maps from the lowest pitch up and follows the clef's chord direction.
Other stacks are written in order on the reference note. Braille supports
fingering digits 1–5, open string `0`, and the left-hand thumb.
MusicXML imports and writes fingering assignments on the individual
noteheads. A stack of multiple marks placed entirely on the opening
notehead is retained as a chord stack.
Braille writes the repeated-note tremolo sign after the note or final chord
interval and its fingering, before slurs, slides, and ties. The subdivision
comes from the written flag count plus the tremolo strokes. The available
signs cover eighths through 128ths.
Braille uses a separate let-ring sign for a `LaissezVibrer` mark, after
the note and any fingering. A chord receives the sign on each tone.
Following notes keep their written attacks and use the ordinary
accidental rules.
Braille writes pedal-down before the opening note and its dynamics,
slurs, or other prefixes. Pedal-up follows the closing note or chord
and its ties. When separate spans share an endpoint, a single change
sign precedes the shared note. A span confined to one note has a press
before and a release after that note. If that span is a retake, the
shared note gets the change sign before it and the final release after it.
MusicXML imports a pedal `change` as a release and retake on the next
pitched note in the pedal's original voice. MusicXML export writes shared
endpoints as `change` directions on a pedal line.
A voiced pedal or octave shift opens on the next note in its named
voice, and its stop uses the last note in that voice. Export writes
the voice on both directions.
MIDI export sends sustain controller 64 on the pitched voice's channel.
A pedal retake releases and presses again before the shared note.
Overlapping spans on a voice share a continuous hold.
Repeated passes get their own controller events. If playback leaves
a pedal span by a jump, it releases after the last played note in that span.
MIDI import reads controller 64 per track and channel. It anchors the
pedal span to the note fragments it overlaps on the sixteenth-note
grid, keeping written note lengths independent of the pedal. An
immediate release and press share the next span's first note.
MEI export writes note-anchored `pedal` controls with `down`, `bounce`,
or `up` at each event's measure. Import pairs those events within each
staff and layer, and also reads pedal spans with `startid` and `endid`.
Timestamped controls use the prevailing meter and tuplet-adjusted
note timing. A press or retake anchors to the sounding or next note.
A release anchors to the last note that began before the release beat.
MEI writes glissandos, portamentos, octave brackets, and trill extensions
in the measure containing their start note. Their end references can
point into a later measure. Octave brackets use `dis.place="above"` for
8va and `dis.place="below"` for 8vb.
MEI writes each stated beam group (with `Score.beamsExplicit`), feathered
beam (`form="acc"` or `"rit"`) and forced slant (`slope`, the rise in staff
spaces, positive upward) as a `<beam>` in its layer, and a beam over a
barline as a `<beamSpan>`. A beam that would cross a tuplet's boundary is
left out. Import keeps every `<beam>` and `<beamSpan>`; a document with any
plain one is beamed only where it says, while feathered and slanted beams
alone leave the rest to the meter.
MEI writes IDs on rests as well as notes. Dynamics, text directions,
pedals, and octave brackets can reference those rests in single-staff
and multipart scores.
MEI round trips keep `reh` rehearsal labels distinct from ordinary
`dir` text. Dynamics and hairpins retain their staff-side placement.
MEI import resolves a timestamped rehearsal label, text direction, or
dynamic to the visible event at the given beat or the next
visible event in that layer. It uses the prevailing meter and tuplet
timing and keeps the resolved event as the anchor.
MEI slur, hairpin, glissando, portamento, octave-bracket, and trill-line import
accepts `tstamp` and `tstamp2` alongside event references. A later-measure
endpoint uses its own meter and the opening anchor's layer. Export
writes the resolved anchors as IDs.
MEI `accidupper` preserves the written upper auxiliary accidental of
a trill line. Standalone trill ornaments also retain sharp, flat, and
natural markings.
MEI chord labels in `harm` accept `startid` or a one-based beat `tstamp`.
Text inside `rend` and `seg` contributes to the chord name in source
order. The chord parser keeps the root, quality, degrees and slash
bass. Within a chord label, a SMuFL `symbol` can name a flat, natural,
sharp, double flat, or double sharp using `glyph.name` or `glyph.num`.
The same attributes can identify diminished, half-diminished, augmented,
minor, and major-seventh signs, as well as extension grouping marks and
the altered-bass slash. A major-seventh triangle defaults to a seventh
when no extension number follows. Unsupported glyphs cause import to
skip that chord label. MEI export
writes the canonical chord name as text. An entry without inline text can
reference a local `chordDef` with `chordref`. Import uses a parseable
definition label or identifies a chord from written pitches. A member
with `inth` can supply a simple or compound interval above the lowest
named pitch. Import follows local `copyof` chains on definitions and
chord members. A missing target, wrong element type, external reference,
or cycle leaves the chord unresolved.

A fretted member uses `tab.course` (or legacy `tab.string`) and
`tab.fret` with the tuning in effect on the addressed staff. A later
`scoreDef` can retune individual numbered courses. A standard preset
or legacy tuning list replaces the staff tuning. Import accepts
numbered pitches on `course` and MEI's standard, Drop D, open D, open G,
and open A guitar presets. Lute presets cover six-course Renaissance
tuning and the six main courses of Baroque D major and D minor tuning.
Declare any additional Baroque bass courses explicitly. Open
courses retain their written spelling. Fretted pitches use the default
MIDI spelling. Legacy `tab.courses` and `tab.strings` lists assign
pitches to courses in list order. A definition’s list takes precedence
over the staff tuning. A legacy staff list supplies the tuning when the
staff has no `tuning` element.

MEI `harm` entries can import the referenced fretboard grid as a
`PlacedChordDiagram`. Use `rendgrid="grid"` or `"gridtext"` to
request a grid. An unlabeled reference also supplies a grid when
its definition has numeric frets. The diagram uses its event anchor,
course order, open or muted marks, finger numbers, and base fret. A
valid `barre` uses its referenced chord members as the inclusive
course endpoints. Import keeps the first valid barré in each grid.
When identifying a chord, the barré fret supplies any missing fret
inside that range. Explicit frets and muted courses take precedence.
MEI export writes grids as local `chordDef` entries and references them
from their anchors. A grid preserves frets, fingers, its base fret, and
barré endpoints. MEI import calculates the displayed row count from the
frets.

MusicXML reads and writes fretboard diagrams as a `frame` inside
`harmony`. The frame carries string count, row count, base fret, open
and muted strings, frets, and numeric fingering. A frame needs at least
one played string. A diagram can carry one barré. MusicXML encodes its
endpoints on frame notes at the barré fret. Diagrams attach to score
events. A harmony's offset between events is retained on its chord
symbol.

MEI tablature notes and `tabGrp` groups use the same staff tuning. A
group imports as one simultaneous pitched event with its written
duration. Muted or unresolved members contribute no pitch. An event
with no playable pitches becomes a rest of the same duration. Export
writes pitched notation, using the resulting pitches and rhythm.
Imported course numbers also populate `Score.tabVoicings` in pitch
order. MusicXML reads and writes these assignments as a
`technical/string` element on the corresponding pitched note, so the
assignments also survive MEI to MusicXML conversion. Tab rendering
computes frets from the pitches and selected tuning, then finds positions
for unassigned or unplayable strings. Each tab layout uses one tuning for
the entire layout. MusicXML export writes pitched notes and string
assignments. To make tablature from the export, supply the tuning to the
renderer.

A timestamp selects an event in the indicated staff and layer using the
prevailing meter and tuplet timing. `ChordSymbol.offset` stores the
remaining time in whole notes. Export resolves positive and negative
offsets against the written bar positions, including pickups. It writes
a timestamp with up to eight decimal places in the destination measure.
The timestamp uses that measure's beat unit and keeps the anchor's staff
and layer. An entry in trailing silence within the destination measure
uses the last note or rest of that layer as its imported anchor. A
short layer can therefore carry an offset longer than its last event.
Export uses the original anchor if the onset is outside the destination
staff's written measure or the destination layer is empty.
If a shifted onset exactly matches an event with an exported ID and
the decimal beat would require rounding, export points `startid` at
that event in the destination measure. Other shifted entries use the
decimal timestamp.
MEI chord lengths use `dur.metrical`, a count of the containing
measure's beat units. Import also accepts a written `dur` value or
a space-separated sum of note values when a metrical length is absent
or invalid. Import stores the length in `ChordSymbol.duration` in
whole notes. Export writes it with up to eight decimal places, using the
destination measure's meter for a displaced chord. An explicit zero
keeps the chord label silent in chord-symbol playback.
When a chord has no valid explicit length, MEI import can derive it
from `tstamp2`. A plain beat or `0m+beat` ends it in its own measure.
`1m+beat` ends it in the next measure and uses that measure’s beat
unit. The calculation uses the written bar lengths, including pickups.
An invalid endpoint leaves the chord’s length unspecified. Export
writes the resulting duration as `dur.metrical`.
For harmony, `tstamp.ges` is the fallback when there is no `startid`
or parseable `tstamp`. If a chord has no explicit length or parseable
`tstamp2`, import uses `tstamp2.ges` to determine its end. These fallbacks
use the same staff, layer and meter rules as the written beat attributes.
For MEI figured bass in `harm/fb`, a timestamp resolves to the note
sounding at that beat, or the next note in the same staff, layer,
and measure. Resolution uses tuplet-adjusted time. A timestamp with
no suitable note produces no stack. An explicit `startid` preserves its
event anchor. Export writes the resolved anchor as `startid`.
A figured-bass row ending in `_` carries an extension line. A row
containing only `_` draws the line without a figure. MEI uses
`f extender="true"` and MusicXML uses `figure/extend`. The engraver
draws a numbered extension from the figure to the next figured-bass
column, or just beyond the figure when it is the last column.
MEI imports a slash following a figure number and `rend` styling with
`bslash` or `fslash` as the model’s raised figure. Both directions use
the same raised-number glyph. MEI export writes the backslash form,
and MusicXML uses its slash suffix.
Import reads text and child elements inside each figure in source order.
An accidental before a digit becomes a MusicXML figure prefix. An
accidental after a digit becomes a suffix.
MIDI export tracks the lasting dynamic separately for each voice. A mark
on a rest takes effect at that voice's next note. Momentary accents
change that note's velocity, and explicit performed velocities take
precedence over notation-derived values.
MIDI export interpolates hairpin velocities across written note onsets
in the affected voice. A lasting dynamic at the ending note is the
target. An unmarked endpoint uses a 16-point rise or fall in velocity,
within the MIDI range, and leaves the voice's lasting level in force
after the wedge.
Braille uses a long appoggiatura sign for a single unslashed grace and short
signs for slashed or grouped graces. A group of four or more doubles its first
sign and closes with a single sign. Grace pitches use eighth-note cells,
matching the MusicXML writer's representation of the pitch-only model.
Graces share octave and accidental context with the main note and contribute
no counted duration. A tie sign follows each grace pitch tied into the main note.
Braille uses single slur marks for short phrases and brackets for longer
phrases. It counts rests within the phrase and distinguishes successive
phrases that share an endpoint. An enclosing phrase uses brackets around
its inner phrase.
Braille accidentals carry within the measure at the same written step
and octave. A tied continuation can inherit an alteration without setting
the accidental for later attacks. Standard key changes cancel outgoing
accidentals with natural signs. A first-measure key or meter override
supplies the opening signature. Custom key alterations appear on the notes.
Quarter-tone and three-quarter-tone accidentals use distinct signs and
participate in the same carry and cancellation rules. For written unisons
with different accidentals, the sounding pitch orders the chord tones.
MusicXML writes an explicit accidental with the corresponding quarter-tone
name when the note requests one.
A finer inflection is `Pitch.cents` on top of the semitone or quarter tone,
and `Pitch.accidentalGlyph` names a SMuFL sign drawn instead of the standard
accidental (Sagittal, HEJI). Either makes the accidental always show.
MusicXML carries them as a decimal `<alter>` and `<accidental smufl>`; MIDI
export bends the voice's channel by `Pitch.centsOffset` (a chord takes its
first pitch's offset; ±2 semitones bend range), and MIDI import reads the
bend in force at a note's start back into `Pitch.cents` (past ±50 cents on
the nearer key; ±2 cents count as untuned).
Braille marks a visible tuplet before its first note or rest. An ordinary
triplet uses the compact sign. Nested triplets and triplets in bars with
other group sizes use the full numbered sign. The sign gives the group
number, with the ratio's denominator inferred from the rhythm.
Braille keeps measures in written order and marks both repeat boundaries.
Numbered endings are marked once at the start of the ending. A numeric range
is retained when it matches the ending's passes.
Segno and coda signs precede their measures. D.C., D.S., To Coda, and Fine
appear between word signs at the end of the measure, after any closing
repeat. When a sectional or final double bar precedes an instruction,
the exporter inserts the corresponding barline sign. An octave sign
reestablishes pitch after the navigation mark.
Braille represents two or three measures of compressed silence with that
many whole-rest cells. Four or more use a count and one whole-rest cell,
with an octave mark on the next pitched note.
Braille uses the compound double-whole sign for a written breve note,
which distinguishes it from a whole note marked with a fifth finger or
open string. A written breve rest uses the two-cell breve-rest sign.
In a passage of written 256th notes or rests, braille places the 256th
value sign before the first event. A subsequent change of value range
gets the corresponding sign for eighths and longer or for 16ths through
128ths. The 512th and 1024th durations still share the 32nd and 64th
cells, respectively.
For ordinary rhythms, braille marks a change between adjacent values
that share a cell, such as a half and a 32nd. It also marks smaller values
in unmetered passages and incomplete opening or closing bars. Eighth-note
graces interrupt an active smaller-value range, which resumes on the
main note when needed.
Braille uses a shape prefix for X-shaped and diamond-shaped noteheads.
The prefix precedes a note's articulations, ornaments, and accidentals.
In a chord, each affected tone receives its own shape prefix before
its written note or interval and any accidental. MusicXML and staff
layout preserve mixed shapes on the individual pitches.
Printed metronome marks retain the beat unit, augmentation dots, and BPM.
The opening mark precedes the key and meter. The last printable inline
mark at offset zero supplies the barline mark when present. Later marks
use music parentheses and reset the octave context. Inline offsets use
the written voice's tuplet-adjusted time. A change between onsets appears before the
next written event. Playback-only tempos affect timing in playback.
Braille writes supported annotation text at its note or rest using
uncontracted letters, numbers, common Latin accents, and punctuation.
Multiword directions sit between word signs, with a music hyphen when
they interrupt a measure. Rehearsal labels retain capitals and open a
new segment above the associated music. MusicXML round-trips the
distinction between `words` and `rehearsal` directions. A voice label
keeps either kind of direction with its note or rest when voices are
interleaved.
Braille writes a companion line below each measure with voice 1
`ChordSymbol` anchors. Chord names follow the model's printed spellings.
Signed offsets place a chord under the event sounding at its entry in
written score order, using tuplet-adjusted durations and accounting for
pickups, bar capacities, and compressed rests. A chord on an event
boundary aligns with the event beginning there. A hyphen marks an entry
partway through an event. Multiple symbols at an event follow entry
order. A chord at the start of a measure-repeat or compressed rest sign
aligns below the sign. Entries without an available note, rest, or sign
at that time use the original anchor.
MusicXML import attaches harmony to the next visible note or rest on its
assigned staff, with the top staff as the default. It measures the
`<offset>` from the MusicXML cursor at the harmony, then stores the
difference from the anchor's onset. If no visible event follows, import
uses the first voice with visible events in that measure. It chooses the
last event starting at or before the harmony's onset, or the first event
if the harmony starts earlier. Export writes the staff number
when multiple staves share one MusicXML part.
MusicXML export chooses divisions from the exact durations of all four
voices, including tuplet ratios and whole-bar rest lengths, as well as
tempo and harmony offsets. A voice backup rewinds the exact duration
already written. If the preceding voices are empty, the first written
voice starts at the barline.
Explicit clef, key, and meter changes on the first measure supply the
opening MusicXML signatures. Import reads them as the score's starting values.
An inline clef at onset zero takes precedence over the measure's clef
change and is written in the leading attributes.
Other inline clefs use the MusicXML cursor in divisions. Export can
move the cursor to the clef's onset and restore it so sustain durations
and other voices retain their timing.
Import applies these clefs in musical time across voice backups. An
unpitched note without a display position uses the middle line of the
clef in force at that note's onset.
Braille uses a full-measure repeat for a simile that refers to the previous
bar. For a two- or four-bar lookback, a backward numeral repeat identifies
the original bar and repeats it once at the simile's position.
Braille uses distinct cells for common time and cut time. Additive meters
keep their upper beat groups and shared denominator. An interchangeable
meter appears immediately after its primary signature.
Braille starts with downward chord intervals. Chord direction follows the
clef at the chord's onset, including changes inside tuplets. Bass and tenor
chords read upward. The first chord in a new direction gets a clef sign
and an octave mark on its reference note.

## Read and write complete scores

Choose a reader based on whether you need one staff or the whole document.
For example, `scoreFromMusicXml` reads a single staff and
`multiPartScoreFromMusicXml` keeps the full score. Likewise,
`scoreToMusicXml` and `multiPartToMusicXml` write different model types.
For compressed MusicXML, use `readMusicXmlFromMxl` or `writeMusicXmlToMxl`.
The [format guide](CLI.md#convert-files-and-preserve-parts) lists the
supported directions and CLI behavior.

The model and destination format determine what a round trip preserves.
Use MusicXML or another notation format for written music, and MIDI for
sounding events. For a LilyPond file with several `\score` blocks, use
`lilyPondScoreCount` and pass `piece:` to the reader to select a piece.
With OMR, the core parses recognition tokens, and the CLI uses the native
CrispEmbed engine to recognize the image first. See the [OMR guide](OMR.md).

## Playback and interaction

`playbackTimeline` emits note and rest events with an element ID, start,
duration, and measure. The timeline expands repeat passes and navigation by
default. A section closed by an end repeat plays twice, or
`Measure.repeatTimes` times when set. Nested repeats use their own closing
bars. Endings that name a later pass raise the count further.
MusicXML `<repeat times>`, MuseScore `<endRepeat>` and
LilyPond `\repeat volta N` carry the count (LilyPond export writes a counted
section without endings that way), and Humdrum lists the section that many
times in its expansion list (`*>[A,A,A,B]`), as MEI does in
`<expansion plist>` (both only when the score has no endings), and ABC
writes a colon per pass (`|::` … `::|`, ABC 2.1 §4.8).
After a D.C. or D.S. return, repeats are not taken again and only the last
ending of each set of endings plays, unless `Score.repeatsOnReturn` (or the
`repeatsOnReturn:` argument) asks for the repeats again ("D.C. con rip.",
read and written as MusicXML words).
With `Score.sectionOrder` (ABC `P:AABB`) the timeline plays the sections
that `Measure.sectionLabel` opens in that order, each with its own repeats.
Set `expandRepeats: false` for document order. Use
`playbackSchedule` to obtain the timeline and a tempo map with the same
measure visits. The map applies `Measure.tempoChange` at each barline and
`Measure.inlineTempos` at their offsets in whole notes from the start of
the measure. MusicXML, MEI, LilyPond, ABC, MuseScore, Humdrum, and Guitar Pro
interchange and MIDI playback use these offsets. MEI uses decimal beat
positions and can reference a note to preserve an exact tuplet onset. When an
onset has a recurring decimal
and no note to reference, MEI export writes it to eight decimal places
in beats. LilyPond export uses delayed tempo commands for changes within a
measure and rounds beat counts to whole numbers, including playback-only tempos.
ABC places `[Q:…]` at the current position in the voice. If a change falls
inside a note, ABC export writes tied fragments so the sounding duration
stays the same. ABC export writes a visible `Q:` field for playback-only
changes. MuseScore XML uses relative positions to store a change during a
held note and preserves the visibility of active tempo marks. Its
metronome glyph and stored playback rate determine the beat unit and BPM
read into the score. Humdrum `*MM` stores quarter notes per minute and imports
as a printed quarter-note tempo. Export adds a leading `**recip` spine when
needed to position a change between notes while keeping their durations.
Guitar Pro GPIF stores master-track tempo positions as fractions of the
meter's full bar length, including in pickups. Import retains each automation
point and its visibility. Export uses discrete changes and expresses beat
units outside GPIF's eighth, quarter, dotted-quarter, half, and dotted-half
values as equivalent quarter-note tempos. Legacy Guitar Pro stores changes
on beats. Import computes their offsets from dotted and tuplet durations
and applies them across tracks. A gradual transition is imported as a
discrete change at its written beat.
Engraving places printed metronome marks at these offsets, including when a
change falls between notes. A printed MusicXML mark with a separate
playback offset uses the playback position. A staff system draws marks
above its first full staff. Set `LayoutSettings.drawTempoMarks` to `false`
to hide the marks in the view. The app supplies the audio engine and
selects which events to highlight.

Load `Bravura.load()` before painting with the default music font in
Flutter. See the [widget table and editing workflow](FLUTTER.md)
to choose a view.

- A tap on an element reports its ID. A tap on empty staff reports a
  `StaffTarget` from which you can obtain the quantized position and measure.
  `StaffTarget.pitchFor(clef)` uses the clef supplied by the app. Use the
  clef in force at that target when the score changes clefs.
- Drag callbacks report the element and its target. The app updates the
  score. Views with `dragPreviewOpacity` can paint the moving note during
  the drag. The multipart editor reports the document part, including
  on systems with hidden staves.
- `highlightedIds` and per-element colors repaint existing layout geometry.
  Score, spacing, and available width changes can trigger new layout.
- `ElementRegionController` makes the current layout's hit regions available
  for selection. Geometry is available after layout and clears when the
  view detaches. `ScoreEditorController` handles marks, loops,
  highlighting, and scroll-to-note through an app-supplied scroll controller.
- `evaluateDrill` compares played pitches with expected score elements.
  `TranspositionController` lets an app drive written or concert pitch and
  rebuild from the resulting score.

## Errors and compatibility

Readers and `Score.simple` can report malformed or unsupported input with
`FormatException`. Public operations can also throw `ArgumentError` on
invalid values, such as a nonpositive system width or an unspellable
transposition. Handle these errors at your app's import or editing boundary.
Several span layouts skip missing endpoints so a selected subset of a score
can still render. Use valid references when constructing an editable score.

These packages are pre-1.0. Use the package changelogs for API changes when
upgrading a minor version. The documented pitch, geometry, timing, and
interaction conventions are the contracts an app can build on.
