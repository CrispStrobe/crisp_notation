# Dart workflows

Install the model, codecs, layout engine, and timing API with
`dart pub add crisp_notation_core`. Import
`package:crisp_notation_core/crisp_notation_core.dart`. The library works
with strings, bytes, and model values. The application supplies file,
network, or browser I/O.

## Create and edit a score

`Score.simple` is useful for short scores and fixtures. In this example,
`|` separates measures, `+` joins pitches into a chord, `r` is a rest,
and duration tokens such as `:q` and `:h` set quarter and half notes.
The last duration carries to the next token without an explicit duration.
Use `;` between voices of a measure.

```dart
final score = Score.simple(
  timeSignature: TimeSignature.fourFour,
  notes: 'c4:q d4 e4 f4 | c4+e4+g4:h r:h',
  lyrics: 'One two three four five_',
);
```

To sustain E4 while reattacking C4, write `c4+e4~:h c4+e4:h`. Put `~`
immediately after the tied pitch. Include the duration when marking the
last pitch, as a `~` at the end of the token ties all matching pitches.
For example, `c4+e4:h~ c4+e4:h` sustains both pitches.

For editing, construct `Score`, `Measure`, `NoteElement`, and
`RestElement` values directly, or update them with `copyWith`. Give new
elements unique IDs and keep IDs on existing elements so references such
as slurs, highlights, and selection remain valid. Replace measure and
element lists on edits. `Score.simple` generates IDs when it parses the
text, so retain the resulting model if you need stable IDs across edits.

For keyboard scores, use `GrandStaff` for two linked staves. For an
ensemble, use `MultiPartScore` to keep parts together through layout
and conversion. To edit an extracted part and carry measure structure
across the document, pair `linkedPart` with `withLinkedPart` and use the
same `concertPitch` setting on both. Use `atConcertPitch` to display
sounding pitches, and `withOssia` or `withDivisi` for temporary staves.

## Import and convert a full score

Use a multipart reader when the input contains an ensemble or a
keyboard part spanning multiple staves. Choose a matching multipart
writer for the destination format. This example reads compressed MusicXML
and produces editable MuseScore XML at concert pitch.

```dart
import 'dart:typed_data';

import 'package:crisp_notation_core/crisp_notation_core.dart';

String mxlToMuseScore(Uint8List mxl) {
  final xml = readMusicXmlFromMxl(mxl);
  return multiPartToMscx(multiPartScoreFromMusicXml(xml).atConcertPitch());
}
```

| Input | Read parts | Write parts |
| --- | --- | --- |
| MusicXML or MXL | `multiPartScoreFromMusicXml` after unwrapping MXL | `multiPartToMusicXml`, then `writeMusicXmlToMxl` for compression |
| MuseScore XML or MSCZ | `multiPartScoreFromMscx` after `readMscxFromMscz` | `multiPartToMscx`, then `writeMsczFromMscx` for compression |
| MEI | `multiPartScoreFromMei` | `multiPartToMei` |
| Humdrum `**kern` | `multiPartScoreFromKern` | `multiPartToKern` |
| LilyPond | `multiPartFromLilyPond` | `multiPartToLilyPond` |
| ABC | `multiPartScoreFromAbc` | `multiPartScoreToAbc` |
| MIDI | `multiPartScoreFromMidi` keeps musical tracks | `multiPartScoreToMidi` exports format 1 with separate tracks |
| Guitar Pro GP/GPX or raw GPIF | `multiPartScoreFromGpif` after `readGpifFromGp` or `readGpifFromGpx` for containers | `multiPartToGpif`, then `writeGpFromGpif` for a `.gp` file |
| MusicRender or muspy JSON | `multiPartScoreFromMusicRender` | Use a multipart writer for the destination format |

Use `lilyPondScoreCount` and the matching reader's `piece:` option to
select one piece from a file of several scores. In a tunebook,
`scoreFromAbc(abc, tune: index)` selects a tune by zero-based index.
Use `scoreFromMidi` to merge tracks into one imported staff, or pass
`trackIndex` to select one musical track. The MIDI reader quantizes note
rhythm to sixteenth notes and preserves tempo changes at their original
tick positions. Sustain controller events in a musical track become
`Score.pedals` anchored to its quantized notes. A meter change between
barlines closes the preceding bar at the quantized position. A tempo
change at that tick moves with the meter.
Within each track, it assigns overlapping notes to up to four notation
voices. A track needing more voices uses a single-voice approximation.
Export sustains a tied pitch through its following notes.
Humdrum import reads `*MM` against the shared rhythm across staves.
`scoreToKern` and `multiPartToKern` add a `**recip` timing spine when
a tempo change needs its own row during a sustained note.
GPIF tempo automation is shared across tracks. `scoreFromGpif` makes it
available on the selected track, and `multiPartToGpif` writes it to the
master track. Use `writeGpFromGpif` to package the result as a `.gp` file.
For legacy `.gp3`, `.gp4`, and `.gp5`, use `gpToMultiPart` or the
version-specific `gp3ToScore`, `gp4ToScore`, or `gp5ToScore` with
`trackIndex`. Each track uses the file's shared tempo changes. GP5 places
the second voice in `Measure.voice2`, with its own tuplets and playing
technique endpoints. Legacy tie destinations recover their pitch and fret
from the preceding note on the same string in that voice.
For single-score MIDI export use `scoreToMidi`. MIDI export writes
`Score.pedals` as sustain controller events on pitched voice channels.
For braille use
`scoreToBraille` for one staff or `multiPartToBraille` to give each staff
a labelled section in a multipart score. Each section transcribes voice 1,
including visible `TupletSpan` groups, ties, `Slur` spans, `DynamicMarking`
values, and `Hairpin` wedges anchored in that voice. The braille tuplet sign
records the group number. Hidden timing spans use their written note values.
Set `Score.tempo` for the printed metronome mark in the heading. Use
`Measure.tempoChange` at a barline and `Measure.inlineTempos` with
whole-note offsets inside a bar. `Tempo(80, dots: 1)` marks a dotted
quarter at 80 beats per minute.
For braille, a printed inline mark at `Fraction.zero` supplies the
tempo for that barline. The first bar's mark appears in the header.
Anchor printed text with `Annotation(elementId, 'più mosso')`.
Use `Annotation(elementId, 'B2', rehearsal: true)` for a rehearsal
label. The rehearsal flag also controls MusicXML export.
Add a `ChordSymbol` to `Score.chordSymbols` using the ID of a note or
rest in voice 1. For example, `ChordSymbol('e0', Pitch(Step.g),
ChordSymbolKind.dominantSeventh, bass: Pitch(Step.b))` writes G7/B beneath
the event with ID `e0`. Set `ChordSymbol.offset` in whole notes relative
to the anchor. Braille follows the timed entry across notes, rests,
and barlines, and marks a mid-event entry with a hyphen.
When using `multiPartToMusicXml`, keep each chord symbol on the
`Score` that contains its anchor. The writer emits its staff number
when the staves share one MusicXML part.
Use `scoreFromMei` and `scoreToMei` for one staff, or the multipart
MEI functions above to preserve staff assignments. Styled chord labels
import as structured chord symbols, including SMuFL accidentals and
chord-quality signs. A local MEI chord definition can name the chord
or spell its notes as pitches and intervals above a named bass. Local
`copyof` references can reuse definitions or chord members. A fretted
definition can supply the pitches through the staff’s tuning or its own
legacy course list. Named MEI guitar and lute presets also supply the
open pitches. A referenced MEI fretboard shape is available in
`Score.chordDiagrams` for staff and tablature layout. A diagram’s
`barreStrings` gives the inclusive zero-based string range for a barré.
With a known tuning, those frets also contribute to the imported chord name.
`scoreToMei` and `multiPartToMei` write placed diagrams as local chord
definitions with their event references. `scoreFromMusicXml` and
`scoreToMusicXml` use the same diagram model for MusicXML chord frames.
An MEI tuning update applies to later chord references on the same
staff. MEI tablature notes and simultaneous fret groups import
as pitched score events, so the resulting `Score` can go to standard
notation layout or a pitched export. Imported string choices are
available in `Score.tabVoicings`. The MusicXML reader and writer map
those positions to per-pitch `technical/string` elements. Pass the
original tuning to `TabLayoutEngine.layout` to reproduce the frets. An MEI
chord timestamp becomes a `ChordSymbol.offset` relative to the event
in its layer. MEI
export writes a displaced chord as a beat timestamp and can move it to
an earlier or later measure on the same staff and layer.
An entry in trailing silence imports as an offset from the last
event in the layer. The offset can exceed the duration of that event.
Give tuplet notes and rests IDs so MEI can reference an exact chord
entry on those events when the beat would need decimal rounding.
Set `ChordSymbol.duration` in whole notes to give a chord an explicit
length. MEI import and export preserve it. Use
`playbackTimeline(score, voiceChordSymbols: true)` to schedule chords and
keep gaps where a chord ends before the next entry.
MEI import also derives `ChordSymbol.duration` from an end beat when
the file gives a valid `tstamp2` and no explicit length.
For files with gestural beats only, `tstamp.ges` supplies the offset
and `tstamp2.ges` can supply the length.
MEI figured bass imports into `Score.figuredBass`. A timestamp selects
the sounding or next bass note in the addressed layer of that measure.
Each `FiguredBass` stores the note ID and the figures in top-to-bottom order.
Use a trailing underscore to extend a figure, as in
`FiguredBass(noteId, ['6_', '4'])`. Use `'_'` for a continuation row
without a printed number. MEI and MusicXML preserve both forms.
Use a trailing backslash for a raised figure, as in `r'6\'`. MEI
import uses this form for slash-styled digits, and MusicXML export
writes the slash alteration.
MEI import keeps accidentals in their written order around the figure,
so `6♭` and `♭6` retain their distinct placement.
Use `:b` in `Score.simple` for a breve, as in `c4:b` or `r:b`.
Braille uses a compound sign for the pitched breve and a two-cell sign
for the breve rest.
Use `NoteDuration(DurationBase.twoHundredFiftySixth)` for a 256th note
or rest. Braille marks the start of the passage and subsequent changes
of value range.
Braille uses `Score.timeSignature`, measure time changes, and
`Measure.pickup` when deciding which shorter values need explicit signs.
Set `NoteElement.notehead` to `NoteheadShape.x` or `NoteheadShape.diamond`
to include the corresponding braille shape sign for the whole chord.
For mixed heads, set `noteheadsByPitch` with zero-based indices into
`pitches`. A regular oval can override a special chord default with
`NoteheadShape.normal`. MusicXML, staff layout, and braille export use
the shape assigned to each tone.
Set `Pitch.microtone` to a `MicrotonalAccidental` to give a note or chord
tone a quarter-tone or three-quarter-tone alteration. Braille writes the
corresponding accidental and carries it within the measure.
The initial `Score.clef`, each `Measure.clefChange`, and any
`Measure.inlineClefs` determine how chord intervals are read.
MusicXML uses first-measure `clefChange`, `keyChange`, and `timeChange`
as the opening signatures when set. Braille uses first-measure
`keyChange` and `timeChange` in its opening header. An `InlineClefChange` at
`Fraction.zero` supplies the clef at that measure's barline.
Other offsets are measured in whole notes from the barline. MusicXML
preserves these offsets even between note onsets.
Use `NoteElement.articulations` for staccato, staccatissimo, tenuto, accents,
bowing, and fermatas. Set `NoteElement.arpeggio` for a rolled chord and
anchor a `BreathMark` by element ID for a comma or caesura.
For example, `scoreToBraille(Score.simple(notes: "c4:q>' d4:q@"))`
writes accented staccato on C and a fermata on D.
Set `NoteElement.ornament` to preserve a note-attached turn, mordent, or trill.
In `Score.simple`, `%` marks a trill, `$` an upper mordent, `&` a lower mordent,
and `?` a turn. In Dart, use a raw string for a token containing `$`.
Use `Score.trillExtensions` with `TrillExtension(startId, endId)` for a trill line.
The end ID belongs to the last affected note. Equal IDs describe a trill
confined to one note. Pass `auxiliaryAlter` for an accidental on the upper
auxiliary, with `0` for a printed natural and `-2` through `2` for the
supported accidentals. MusicXML round trips, staff layout, and braille export
use that value.
Use `Glissando(startId, endId)` in `Score.glissandos` or
`Portamento(startId, endId)` in `Score.portamentos` for a slide between
written events. Braille uses the general glissando sign for both.
For braille fingerings, use `Score.simple(notes: 'c4:q=2 c4+e4+g4:q=1,3,5')`.
Give one number per chord tone from lowest to highest. Use `0` for an
open string and `kFingeringThumb` in `NoteElement.fingerings` for the
left-hand thumb.
To attach fingerings to individual noteheads, set
`NoteElement.fingeringPitchIndices` to one zero-based index in `pitches`
per entry in `fingerings`. For example, `fingerings: [3]` with
`fingeringPitchIndices: [1]` marks only the second listed pitch.
MusicXML import and export use these associations, and braille follows
them when it reorders chord intervals.
Set `NoteElement.tremolo` to the number of tremolo strokes on a repeated
note or chord. Braille adds that count to the flags in the written duration
to determine the subdivision. For example, an eighth note with one stroke
repeats in sixteenths.
Add `LaissezVibrer(noteId)` to `Score.laissezVibrer` for a note or chord
that should ring. Braille uses a let-ring sign after each marked tone.
Add `Pedal(startId, endId)` to `Score.pedals` for a sustain-pedal span
between notes in the same staff voice. An ending and a new start on the
same note produce one MusicXML `change` direction and one combined
braille pedal-change sign.
Use `!nav=segno`, `!nav=dalSegnoAlCoda`, or another `NavigationMark` in
`Score.simple` to add a navigation mark. Braille places targets at the
start of their measure and instructions at its close.
Use `Score.simple(notes: '{d4,e4}f4:q')` for two short grace notes before F.
In the score model, set `NoteElement.graceStyle` to `GraceStyle.appoggiatura`
for a single unslashed grace note and use `graceTiesToMain` to identify
grace pitches tied into the main note by index.

## Lay out notation and export it

Load SMuFL JSON into `SmuflMetadata` for the music font you intend to use.
A layout is expressed in staff spaces. Choose its final scale when you draw
or export. For a self-contained SVG, supply the matching font as a
`data:font/otf;base64,…` URI through `fontFaceDataUri`.

```dart
import 'dart:convert';

import 'package:crisp_notation_core/crisp_notation_core.dart';

String engraveMusicXml(String xml, String smuflJson) {
  final metadata = SmuflMetadata.fromJson(
    jsonDecode(smuflJson) as Map<String, Object?>,
  );
  final document = multiPartScoreFromMusicXml(xml);
  final systems = layoutStaffSystemSystems(
    document.toStaffSystem(),
    LayoutSettings(metadata: metadata),
    maxWidth: 120,
    justifyLast: true,
  );
  return staffSystemSystemsToSvg(systems, staffSpace: 12);
}
```

| Result | Layout and export |
| --- | --- |
| A single staff as SVG | `LayoutEngine.layout` → `scoreToSvg` |
| Wrapped single-staff SVG | `layoutSystems` → `scoreLinesToSvg` using each system's layout |
| Keyboard score on two staves | `layoutGrandStaff` → `grandStaffToSvg`; use `layoutGrandStaffSystems` to wrap a long score |
| Ensemble SVG | `layoutStaffSystemSystems` → `staffSystemSystemsToSvg` |
| Paper PDF | `layoutPages` → `pagedLayoutToPdf`, or `layoutMultiPartPages` → `multiPartPagesToPdf` |
| Tablature | `TabLayoutEngine.layout` → `scoreToSvg` or `scoreLayoutToPdf`; use `layoutNotationTab` for paired staff and tab geometry |
| Square chant or white mensural notation | `layoutChantLines` or `layoutMensuralLines` → `scoreLinesToSvg` or `scoreLinesToPdf` |

For paper, use the same physical staff size in the layout and PDF writer.
This function takes MusicXML, parsed SMuFL metadata, and the matching
music font bytes, and returns a landscape A4 PDF.

```dart
import 'dart:typed_data';

import 'package:crisp_notation_core/crisp_notation_core.dart';

Uint8List printScore(
  String xml,
  SmuflMetadata metadata,
  List<int> fontBytes,
) {
  const spatium = Spatium(1.75);
  final pages = layoutMultiPartPages(
    multiPartScoreFromMusicXml(xml),
    LayoutSettings(metadata: metadata),
    metrics: pageMetricsFor(PaperSize.a4.landscape, spatium),
    justifyLast: true,
  );
  return multiPartPagesToPdf(
    pages,
    musicFont: fontBytes,
    pointsPerSpace: spatium.pixelsPerSpace(72),
  );
}
```

Set custom margins in `pageMetricsFor` and pass a `PdfTextFont` to the
writer if you need an embedded text font for lyrics or markings.
Use `LayoutSettings.fromStyle` to apply the same JSON style sheet in
Dart and the CLI. For a smaller self-contained SVG, run
`subsetSvgFonts` on the exported string.

For tab, provide a preset or custom `Tuning` with open strings in top
tab-line order. Preserve imported string assignments with `TabVoicing`.
The layout reserves valid assignments and holds strings for the duration
of earlier notes before placing unassigned pitches at each onset. A
`NoteElement.tieToNext` connects all matching pitches in the same voice,
including across barlines. Use `withTiedPitches` to tie selected pitches
when other tones reattack. The continuation keeps the earlier string if
its chord and any explicit string assignment permit it.

Tab voices share rhythmic columns at equal onsets and have separate stems
and beams. `layoutNotationTab` keeps the barlines aligned and leaves space
for the rhythm drawn above the tab staff.

## Schedule playback and follow a performance

Use `playbackTimeline` for element IDs, exact start times, and durations
in fractions of a whole note. Expand repeats and navigation for performed
order, or pass `expandRepeats: false` for written order. Use
`pitchesForElements` for the note pitches behind the IDs. The app supplies
audio playback.

Use `playbackSchedule(score)` for a timeline and tempo map derived from the
same repeat and navigation order. Set `Score.tempo` for the opening tempo
and `Measure.tempoChange` for a change at a barline. For a change on beat
three in 4/4, set the measure's `inlineTempos` to
`[InlineTempoChange(Fraction(1, 2), const Tempo(80))]`. MIDI, MusicXML, MEI,
LilyPond, ABC, and MuseScore XML carry these changes through conversion. The
schedule applies them on each visit to the measure. Engraving draws the metronome
mark above the change. Set `Tempo(80, printed: false)` for a playback-only
change. ABC export writes a visible `Q:` field for that change.
Set `expandRepeats: false` for written order. When displaying an ensemble,
use `ensemblePlaybackSchedule(document.parts)` for per-staff timelines on
the first staff's clock. Use
`TempoMap.constant(bpm)` or `secondsFor(time, quarterBpm: bpm)` for fixed
tempo. For a live or recorded performance with measured anchors, use
`SyncPoints` to map from score time to elapsed seconds and back.

For example, find which elements are active at an elapsed time using the
same repeat-aware schedule used for playback.

```dart
import 'package:crisp_notation_core/crisp_notation_core.dart';

Set<String> activeElementIds(Score score, double elapsedSeconds) {
  final (:timeline, :tempoMap) = playbackSchedule(score);
  return {
    for (final event in timeline)
      if (!event.isRest &&
          tempoMap.secondsAt(event.start) <= elapsedSeconds &&
          elapsedSeconds < tempoMap.secondsAt(event.end))
        event.elementId,
  };
}
```

Compute the timeline and mapped event times once per score change when
driving a live cursor.

To deliver a MIDI file, use `scoreToMidi(score)`. It expands the score's
playback order and writes note and tempo events. For an ensemble,
`multiPartScoreToMidi(document)` adds a conductor track based on the first staff
and writes each staff to a separate instrument track. All tracks follow the
conductor through repeats and navigation. For a live cursor,
find the active timeline entries at the current time and pass their
IDs to the Flutter view's highlights.

## Analyze harmony and counterpoint

Build pitches with `Pitch.parse` and pass sounding pitches rather than
engraving primitives to the analysis functions.

```dart
final pitches = ['g3', 'b3', 'd4', 'f4'].map(Pitch.parse).toList();
final chord = identifyChord(pitches);
final function = romanNumeralOf(pitches, Key.major(Pitch.parse('c4')));
```

Use `keyOf` on a collection of pitches for key finding,
`checkVoiceLeading` on successive voiced chords, or
`realizeFiguredBass` to generate pitches above a bass line. The core also
exports pitch-class set operations, twelve-tone transforms, and
neo-Riemannian transforms. These work on musical data without requiring
a layout or Flutter. See the [API contract](CONTRACT.md) for units and
model conventions.
