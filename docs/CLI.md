# Command-line workflows

Install the CLI with `dart pub global activate crisp_notation_cli`, or
download and unpack a native CLI archive or get an executable from
[GitHub Releases](https://github.com/CrispStrobe/crisp_notation/releases).
Run `crisp_notation --help` for the argument syntax. From a repository
checkout, run `flutter pub get` at the root and use
`dart run packages/crisp_notation_cli/bin/crisp_notation.dart` in place of
the installed command.

## Inspect a score and its playback

```sh
crisp_notation info score.mxl
crisp_notation info guitar.gp --track 1
crisp_notation timeline score.mxl --score-tempo
crisp_notation timeline score.mxl --bpm 96
crisp_notation timeline score.mxl --no-expand
```

`info` reports the selected score's clef, meter, counts, and expanded
timeline length. For GP, GPX, or GPIF it also prints track names. Track
indices start at zero.

`timeline` emits tab-separated element IDs, exact starts and durations
in whole notes, elapsed seconds, and measure indices. Use `--score-tempo`
to apply the score's tempo changes on each pass or `--bpm` for a fixed practice
tempo. The fixed default is 120 quarter notes per minute. The timeline expands
repeats and navigation by default. Use `--no-expand` for written order.
For pitch lookup use the [Dart timing workflow](DART.md#schedule-playback-and-follow-a-performance).

## Convert files and preserve parts

```sh
crisp_notation convert tune.abc tune.musicxml
crisp_notation convert tune.musicxml tune.mxl
crisp_notation convert tune.musicxml tune.mid --single
crisp_notation convert quartet.mxl quartet.mei
crisp_notation convert quartet.mxl quartet.abc
crisp_notation convert quartet.mxl quartet.mid
crisp_notation convert quartet.mid quartet.musicxml
crisp_notation convert quartet.mid viola.musicxml --track 2
crisp_notation convert quartet.mei quartet.mscz
crisp_notation convert quartet.mxl quartet.krn
crisp_notation timeline quartet.krn --score-tempo
crisp_notation convert guitar.gp5 guitar.musicxml --track 1
crisp_notation timeline guitar.gp5 --score-tempo --track 1
crisp_notation timeline guitar.gp --score-tempo --track 1
crisp_notation convert guitar.gp guitar.mid
crisp_notation convert tune.musicxml tune.brl
crisp_notation convert input.dat output.dat --from mei --to musicxml
```

The extensions select the codecs unless you supply `--from` or `--to`.
`convert` keeps all staves that a multipart reader loads when the target
format has a multipart writer. The multipart outputs are MusicXML/MXL,
MEI, kern, ABC, LilyPond, MuseScore, GP/GPIF, MIDI, and braille. If the destination
requires a single score, conversion reports an error for a multipart input
and leaves the destination alone. Use `--single` for a one-staff import
or `--track N` to pick a Guitar Pro or MIDI track. `info` and `timeline` inspect
one score. MusicXML and LilyPond keep written instrument transpositions.
When an output codec lacks a written-to-sounding pitch offset, the CLI
exports pitches at concert pitch for formats such as MEI, MuseScore, and
MIDI. Use the [Dart guide](DART.md#import-and-convert-a-full-score)
for programmatic import and writing.

MusicXML output preserves timing for tuplets in every voice and for
whole-bar rests in short or irregular measures.
MIDI export writes sustain-pedal spans on the affected voice's MIDI
channel, including pedal retakes and repeated passages.
MIDI dynamics affect note velocities independently in each voice.
Hairpins gradually change note velocities in the affected voice.
MIDI import converts sustain events on each musical track into pedal
spans on the quantized notes for MusicXML and braille export.
MEI round trips keep note-anchored pedal presses, retakes, and releases
across measures. MEI import also resolves pedal controls addressed by
staff, layer, and beat.
MEI keeps note-anchored glissandos, portamentos, octave brackets, and
trill extensions across barlines.
MEI also keeps dynamics, text directions, pedals, and octave brackets
anchored to rests.
MEI keeps note- or rest-anchored rehearsal labels and the above- or
below-staff placement of dynamics and hairpins.
MEI import also resolves beat-timestamped rehearsal labels, text
directions, dynamics, hairpins, slurs, slides, octave brackets, and trill lines.

MEI conversion preserves chord names split across styled text and
reads SMuFL accidentals and chord-quality signs in those names. An
entry without inline text can use a local chord definition's name,
written pitches, or intervals above a named bass, including definitions
that reuse another definition with `copyof`. A fretted chord shape can
become a chord symbol when the staff or chord definition declares its
tuning. The named MEI guitar and lute presets also supply course pitches.
Later tuning changes apply to chord shapes on the affected staff.
Timed entries can
fall between notes, on tuplet subdivisions, or in the silence after a
layer's last event.
A chord offset that crosses a barline exports at the beat in its
destination measure. MEI import uses gestural beats when the file
supplies no written beat and preserves chord lengths given by end beats. Braille places a chord
timed during a note or rest below that event.

MEI-to-MusicXML conversion keeps timestamped figured-bass stacks on
the resolved bass notes, including extension lines, raised digits, and
accidentals before or after a styled digit.

| Input format | Input extension or selector | Writable from the CLI |
| --- | --- | --- |
| MusicXML | `.musicxml`, `.xml` or `musicxml`; `.mxl` or `mxl` for compressed MusicXML | `.musicxml`, `.mxl` |
| MEI | `.mei` or `mei` | `.mei` |
| Humdrum `**kern` | `.krn`, `.kern` or `kern` | `.krn` |
| ABC and LilyPond | `.abc` or `abc`; `.ly` or `ly` | `.abc`, `.ly` |
| MIDI | `.mid`, `.midi` or `midi` | `.mid`, `.midi` |
| MuseScore | `.mscx` or `mscx`; `.mscz` or `mscz` | `.mscx`, `.mscz` |
| Guitar Pro | `.gp`, `.gpx`, `.gp5`, `.gp4`, `.gp3`, `.gpif` or the matching selector | `.gp`, `.gpif` |
| GABC | `.gabc` or `gabc` | `.gabc` (one melody: the first part; rests dropped, a chord keeps its first pitch) |
| Plain-text tab | `.tab`, `.crd`, `.txt` or `asciitab` | Use a writable score format above |
| Braille music | Export workflow | `.brl` |

For notation exchange, choose a format that represents the information
you need. For a multipart export, MIDI writes one track per staff plus a
conductor track, with up to 15 independent pitched voices per MIDI port.
Format-1 MIDI import keeps musical tracks as separate staves and skips
the conductor in track numbering. Use `info` to see the track names and
`--track N` to select one. Use `--single` to combine the MIDI tracks onto one
staff. Import preserves the conductor's meter changes, track labels, stable
track-local instrument programs, and tempo changes inside or between bars.
A meter change inside a bar closes that bar at the nearest sixteenth note
and moves any tempo change from the same MIDI tick to that barline. A single MIDI
track can use up to four notation voices to keep overlapping note lengths.
If a track needs more voices, the importer uses a single-voice approximation.
MIDI export applies meter and tempo changes through repeats and sustains
ties across barlines. MusicXML, MEI, LilyPond, ABC, MuseScore, and Humdrum
files also carry tempos inside a bar. ABC export uses tied fragments to place
a `Q:` change during a held note and puts the shared tempo changes in the first
voice. Humdrum writes `*MM` in quarter notes per minute and adds a `**recip`
timing spine when a change falls between existing rhythmic rows. Guitar Pro
`.gp`, `.gpx`, and `.gpif` import shared tempo automation points, including
hidden marks and changes during held notes. Export to `.gp` or `.gpif`
writes those points as discrete tempo changes. Legacy Guitar Pro
`.gp3`, `.gp4`, and `.gp5` also import the opening tempo and shared changes
placed on beats, including hidden marks from GP 5.1. Use `--score-tempo`
for the timeline or convert to MIDI to hear the changes.
GP5 imports both voices of each track. MusicXML and `.gp` conversion
preserve the voice assignments, and MIDI export plays both voices.
When importing legacy Guitar Pro, ties recover the earlier fret on the same
string. A chord can sustain one pitch and reattack another. Use MusicXML,
MEI, MuseScore, Humdrum `.krn`, LilyPond `.ly`, ABC `.abc`, `.gp`, or `.gpif` to
preserve those ties in editable notation, or MIDI to preserve the sounding
durations.
For playback of individual chord ties in ABC, use abcjs or convert directly
to MIDI. abc2midi 5.03 can sustain the wrong pitch in a chord.
Use a notation format to preserve enharmonic spelling, slurs, and page
breaks. For visual delivery, render the score.

### Export braille music

`crisp_notation convert tune.musicxml tune.brl` writes Unicode braille music.
Each staff contributes its first voice and receives a heading in multipart
output. The writer marks repeats, numbered endings, and navigation directions
such as D.S. al Coda. It writes tuplets, ordinary and let-ring ties, slurs,
dynamic levels such as `mf`, and crescendo and diminuendo hairpins.
Dynamics anchored to rests appear before the next note. Hairpin signs
enclose the notes affected by the wedge, including across barlines.
Multiple MusicXML dynamics on the same note or rest appear in their
written order.
Printed metronome marks retain their beat unit and BPM, including dotted
beats and tempo changes inside a bar.
An inline metronome mark at offset zero is treated as a barline mark.
Key and meter overrides on the first measure appear in the opening header.
MusicXML text directions appear at their note or rest. A rehearsal
label opens a new braille segment on its own line. Braille includes
these directions when their anchor is in the staff's first voice.
MusicXML chord symbols appear on a second line under the notes or rests
they accompany, on the staff that carries the harmony. In a multistaff
part, harmony without a staff number goes on the top staff. Braille keeps
qualities, accidentals, altered degrees, and slash basses. A timed chord
appears under the note or rest sounding at its entry, even across a
barline. A hyphen marks an entry partway through that note or rest.
A chord that starts with a measure-repeat or compressed rest sign can
appear directly beneath that sign.

The export carries over articulations, bowing, arpeggio direction, fermatas, breath marks,
and caesuras. Note-attached trills, mordents, and turns retain their own signs,
including an accidental on a trill's auxiliary note. Wavy trill lines from
MusicXML keep their continuation across notes and barlines and retain an
explicit accidental on the upper auxiliary. Grace pitches and their ties
into the main note appear before it. MusicXML glissandos and slides retain
their endpoints, including across barlines. Braille also writes fingering
digits 1–5, open strings, and left-hand thumb signs. Fingerings attached
to individual MusicXML noteheads stay on those pitches, even in a partly
fingered chord. Repeated-note and repeated-chord tremolos retain their
subdivision. MusicXML sustain-pedal start, stop, and change directions
become pedal signs in the staff that carries them.

Chords read down from
their highest note in treble and alto clefs, and up from their lowest note in
bass and tenor clefs. A clef sign introduces a change in direction.
Octave marks distinguish wide intervals and unisons. Spaces separate
ordinary measures. Measures with chord symbols open a numbered segment.
Written breves have their own note and rest signs. A value sign marks
passages of 256th notes and rests and distinguishes the following rhythm.
Value signs also distinguish adjoining long and short values that share
a cell and clarify short values in pickups and unmetered passages.
X-shaped and diamond-shaped noteheads keep their shape signs, tone by
tone in MusicXML chords with mixed heads.
An accidental applies to its written pitch until the next bar or a
cancellation. This includes quarter-tone and three-quarter-tone accidentals
imported from MusicXML. A tied pitch keeps its alteration through the tie.
Compressed rests keep their measure counts. Multipart MusicXML keeps
silent bars separate to preserve alignment across staves. Use `--single`
to export the first staff with its compressed rests.
Measure-repeat signs from MusicXML become braille repeats that reference
the earlier measure.
Time signatures retain common and cut time symbols, additive beat groups,
and interchangeable meters.

## Render an image or a page

### SVG

```sh
crisp_notation render choir.mxl choir.svg --width 120 --justify-last
crisp_notation render choir.mxl choir.svg \
  --metadata /path/to/bravura_metadata.json --text-font /path/to/lyrics.ttf
```

The native CLI archive includes `Bravura.otf`. Keep it beside the
executable to embed Bravura in SVG and PDF. A checkout can also find Bravura
through its asset tree. When using a separate music font, pass the matching
`--font` and `--metadata` files. An SVG produced with built-in metrics and
no available font file references the music font by family. `--text-font` supplies measurements
and an embedded font for lyrics and markings. `--no-embed-font` leaves font
references in the SVG.

A multipart score uses a shared system width across staves. `--width` measures that width in staff spaces. `--staff-space`
scales the SVG output in pixels. `--hide-empty` drops empty staves on
eligible systems, `--no-system-context` hides instrument labels and
line-start bar numbers, and `--no-title` hides the imported title block.
Use `--single` to render one score and `--justify-last` to stretch the
last system in wrapped multipart SVG output. Rendering places printed
MusicXML metronome marks at their tempo changes, including inside a bar.
Tempo events imported from MIDI affect playback timing.

### PDF

```sh
crisp_notation render choir.mxl choir.pdf --font /path/to/Bravura.otf \
  --paper a4 --staff-pt 5 --landscape --justify-last
```

PDF embeds the music font. Supply `--font` if Bravura is unavailable or
you want to use another music font. Choose `a4` or
`letter`, set the physical staff space with `--staff-pt`, and use
`--landscape` to swap page dimensions. `--justify-last` also applies to a
single-staff notation PDF. Provide `--text-font` for lyrics and labels
outside the default Latin-1 text font. A tab PDF is sized to its tab layout.

### PNG

Install Flutter and run the following from a repository checkout. The
CLI uses the Flutter package's rasterization harness.

```sh
flutter pub get
export CRISP_NOTATION_PACKAGE="$PWD/packages/crisp_notation"
crisp_notation render score.musicxml score.png
```

PNG uses the same score readers and selection options as SVG and PDF.
Pass `--from` to override the file extension, `--single` to use the first
staff, or `--track N` for a Guitar Pro or MIDI track. Use `--staff-space` to change
image scale, or `--tab --tuning dropD` for tablature. For multipart PNG,
`--width` controls system wrapping. The `--justify-last`, `--style`,
`--hide-empty`, `--no-system-context`, and `--no-title` options control
the layout and surrounding text.

## Render tablature and historical notation

Use `crisp_notation convert guitar.mei guitar.musicxml` to turn MEI
tablature with a declared tuning into pitched notation. The MEI reader
uses the written rhythm of each note or simultaneous fret group, and
MusicXML export carries the assigned strings. Render the converted file
with `crisp_notation render guitar.musicxml guitar.svg --tab --tuning std`
for standard guitar tuning. The CLI also offers `dropD` and `bass`.
For a custom tuning, list the open pitches from the top tab line to the
bottom, with an octave for each string. This order also applies to
reentrant tunings, where the bottom string may sound higher than others.
Quote the list if it contains spaces.

```sh
crisp_notation render guitar.musicxml guitar.svg --tab --tuning D4,A3,G3,D3,A2,D2
crisp_notation convert riff.tab riff.musicxml --tuning 'A4, E4, C4, G4'
```

MEI and MusicXML rendering both draw chord grids. Converting MEI to MusicXML
also carries the grids with their frets, fingering, and supported barrés.
In MEI, a barré supplies missing fret positions when converting a tuned
grid to a chord name. Use
`crisp_notation render guitar.mei guitar.svg --tab --tuning std` to
render a standard-tuned MEI tab staff with its imported string choices.

```sh
crisp_notation render guitar.gp guitar.svg --tab --track 1 --tuning dropD
crisp_notation render guitar.gp5 guitar.pdf --tab --track 0
crisp_notation render riff.tab riff.svg --tab --infer-rhythm
crisp_notation render chant.gabc chant.svg --square
crisp_notation render manuscript.mei manuscript.pdf --mensural --font /path/to/Bravura.otf
```

Tablature shows the voices in the selected staff
with separate rhythm stems and beams. Fret numbers at the same onset
share a column. Automatic fretting keeps valid imported string assignments
and prefers strings that are free at each onset. If voices must share a
string, their simultaneous fret digits sit side by side. Ties connect fret
digits within the same voice, including across barlines. Automatic fretting
keeps tied pitches on their original strings where the destination allows it.
Plain-text tab defaults to eighth-note durations.
`--infer-rhythm` estimates durations from column spacing. The square and
white mensural paths render GABC and MEI respectively, and write SVG, PDF, or PNG.

For a house style, save this example as `style.json` and pass
`--style style.json` to a render.

```json
{"base": "spacious", "spacingBase": 3.5}
```

`base` accepts `default`, `engraved`, or `spacious`. The remaining
keys override [layout settings](../packages/crisp_notation_core/lib/src/layout/layout_settings.dart)
in staff spaces. The parser reports unknown keys.

## Transcribe a scan

`crisp_notation omr` converts a scan into score data or rendered notation.
It requires a native CrispEmbed library and a recognition model.
See the [recognition guide](OMR.md) for model selection, full-page scans,
and the reusable Dart API.

## Prepare a bowed-string teaching edition

Start with a single melody. The following commands create editable MusicXML,
then print it and export the paper pages in one SVG.

```sh
crisp_notation teach melody.musicxml lesson.musicxml --instrument cello --auto-key --roman-strings
crisp_notation render lesson.musicxml lesson.pdf --teaching --text-font auto
crisp_notation render lesson.musicxml lesson.svg --teaching --pages --text-font auto
```

For a melody inside a larger score use one-based staff and voice numbers.
For example, `--part 1 --voice 1 --shift -12` extracts the top voice of
the first staff and moves it down an octave. A missing voice in a populated
bar produces an error by default. With `--fill-rests`, a missing or short
voice receives trailing rests up to the longest voice on that staff in the
same bar. This preserves pickups and tuplet timing. It cannot infer an
unmarked entrance inside a bar. A voice absent from the entire staff still
produces an error.

Extraction retains lyrics, tuplets, slurs, dynamics,
hairpins, chord symbols and text tied to the selected elements. It drops
other score-level spans. Choose at most one of
`--shift N`, `--auto-key` and `--key NAME`.

Use `--key D` to keep two sharps and search only for the easiest playable
octave. For example, to prepare the first voice in D major from a major-key
score, run

```sh
crisp_notation teach song.mscz lesson.musicxml --instrument cello --part 1 --voice 1 --key D
```

Name the initial signature by its major key using English pitch names
from `Cb` through `C#` (including `Bb` and `F#`). The mode stays unchanged.
For a minor-key source, `--key D` therefore gives B minor. Later key changes
move with the melody. Custom signatures require a different transposition
option.

Choose violin, viola, cello or bass. The default keeps the written pitches.
With `--auto-key`, dynamic programming compares playable semitone shifts
across the instrument's register. It charges for stopped notes, crossings,
skipped strings and shifts. Equal scores favor the smallest transposition.
Bass pitches use the written octave.

For learners who have not started using the fourth finger, run

```sh
crisp_notation teach melody.musicxml lesson.musicxml --instrument cello --auto-key --max-finger 3 --stats
```

The upper limit applies during the search, including when you specify a
key or preserve existing fingerings. Use 0 for open strings only. The
default is 4. If there is no solution the command leaves the output untouched.

With `--stats`, compare the initial signature, number of strings, string
crossings and attacks per finger. Tied continuations do not count as new
attacks. A string change after a rest is excluded from the crossing count.
The cost still takes repositioning between phrases into account.
The command replaces existing fingering
and string assignments by default. Use `--keep-fingering` to constrain the
solver to existing single finger digits and technical string numbers while
filling the unmarked notes. If those choices conflict, the command fails
before writing its output. Tied continuations share the initial finger.
String cues appear again after rests. Add `--replace-string-labels` for an already annotated
part. This removes above-staff words A, B, C, D, E, G and I through IV, so
check for unrelated text with those labels. Structured rehearsal marks remain.

First position uses a closed hand on cello and a 1–2–4 bass pattern.
`--max-position 2` also tries a whole-tone shift and prints position changes.
`--neutral-open` removes the open-string preference. `--note-names` adds written
pitch labels. `--bowings` suggests alternating strokes, keeping tied or slurred notes
on the same stroke and following explicit bow marks. Review phrasing with a teacher.
The solver handles one voice without chords, microtones or grace notes.
It can decline a melody when the hand patterns cannot cover it.

`--teaching` sets 7 pt print spacing, 14 px SVG spacing, a three-space system
gap, strict source breaks and final-line justification. Explicit sizes override
the preset. Use `--respect-breaks` alone to force imported line breaks in the
document renderer. Page breaks always start a system. With `--pages`, single-staff
SVG uses the paper geometry and gives each stacked page its own group. For
continuous single-staff SVG, `--width` wraps in staff spaces. A single oversized
measure can exceed that target.

`--text-font auto` looks for NotoSans-Regular.ttf beside the executable and
then for common local fonts. For reproducible output pass a specific font
with the needed glyphs. Check its embedding permissions before distributing
the file. The default PDF faces support WinAnsi punctuation, including en
and em dashes. Other scripts require a suitable text font. Supply Bravura
with `--font` when it is absent from the installation.
