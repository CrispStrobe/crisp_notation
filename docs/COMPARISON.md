# Compare notation tools

Choose a tool by what you want to do with a score. Each row links to the
code that implements the workflow.

| Tool | Workflow | Implementation |
| --- | --- | --- |
| crisp_notation | Embed score and tab views in Flutter, or use Dart to lay out and convert scores and compute playback timing. The CLI renders SVG and PDF in Dart and uses Flutter for PNG. | [Flutter API](../packages/crisp_notation/lib/crisp_notation.dart), [core API](../packages/crisp_notation_core/lib/crisp_notation_core.dart), [CLI](../packages/crisp_notation_cli/bin/crisp_notation.dart) |
| CometBeat | Enter and drag notes in the score workshop, edit fingering in the tab workshop, and play a score from the app. Its score export paginates music with crisp_notation and writes vector PDF. | [Score workshop](https://github.com/CrispStrobe/cometbeat/blob/3f7680b141f576f377ecc1b4a0fbaca0072036b1/lib/features/workshop/screens/composition_workshop_screen.dart), [tab workshop](https://github.com/CrispStrobe/cometbeat/blob/3f7680b141f576f377ecc1b4a0fbaca0072036b1/lib/features/games/composition/tab_workshop_screen.dart), [PDF export](https://github.com/CrispStrobe/cometbeat/blob/3f7680b141f576f377ecc1b4a0fbaca0072036b1/lib/features/workshop/export/score_pdf.dart#L260) |
| LilyPond | Compile `.ly` scores for engraving and produce PDF or MIDI from the score. | [Compiler entry point](https://github.com/lilypond/lilypond/blob/c6db2df7e735dff31140bac09ebd447aefcf962e/scm/lily.scm#L1114), [PDF output](https://github.com/lilypond/lilypond/blob/c6db2df7e735dff31140bac09ebd447aefcf962e/scm/framework-ps.scm#L876), [MIDI output](https://github.com/lilypond/lilypond/blob/c6db2df7e735dff31140bac09ebd447aefcf962e/lily/midi-stream.cc#L73) |
| MuseScore Studio | Enter notes in a desktop score editor and export the edited score as PDF, MusicXML, or MIDI. | [Note-entry actions](https://github.com/musescore/MuseScore/blob/2554844ee1f72c358dee177d2afc27e5bd822c7b/src/notation/internal/notationactioncontroller.cpp#L278), [export code](https://github.com/musescore/MuseScore/tree/2554844ee1f72c358dee177d2afc27e5bd822c7b/src/importexport) |
| Verovio | Embed a toolkit that reads MEI, MusicXML, or Humdrum and returns engraved SVG, MIDI, or a score timing map. | [Input dispatch](https://github.com/rism-digital/verovio/blob/268a5834793dfe7fa8d62ec8af56ee7bf936ce3b/src/toolkit.cpp#L691), [SVG and timing output](https://github.com/rism-digital/verovio/blob/268a5834793dfe7fa8d62ec8af56ee7bf936ce3b/src/toolkit.cpp#L1830) |
| alphaTab | Load Guitar Pro scores into a web app or generate MIDI that follows tempo automation within a bar. | [Guitar Pro import](https://github.com/CoderLine/alphaTab/blob/9f62c3f8ba0259dbec0f9f65385a525064c8b7e8/packages/alphatab/src/importer/GpifParser.ts#L494), [MIDI tempo events](https://github.com/CoderLine/alphaTab/blob/9f62c3f8ba0259dbec0f9f65385a525064c8b7e8/packages/alphatab/src/midi/MidiFileGenerator.ts#L564) |
| Frescobaldi | Edit LilyPond text with completion, navigate between a score preview and the source, and audition MIDI. | [Completion](https://github.com/frescobaldi/frescobaldi/blob/7008bbbe1d798373c712df639d1a8d028565585c/frescobaldi/completionmodel.py), [preview links](https://github.com/frescobaldi/frescobaldi/blob/7008bbbe1d798373c712df639d1a8d028565585c/frescobaldi/musicview/pointandclick.py), [MIDI player](https://github.com/frescobaldi/frescobaldi/blob/7008bbbe1d798373c712df639d1a8d028565585c/frescobaldi/miditool/player.py) |
| Denemo | Enter music in a graphical editor, including MIDI input, and run LilyPond to produce PDF or SVG. | [Upstream Git repository](https://git.savannah.gnu.org/git/denemo.git), revision `ceed2022`, in `src/audio/midirecord.c` and `src/export/print.c` |
| abcm2ps | Run a command-line engraver for ABC tunes, with PostScript and per-tune or paged SVG output. | [Format dispatch](https://github.com/lewdlime/abcm2ps/blob/4b7651586efbbd70fe757e64fbcff635c3e6530a/abcm2ps.c#L586) |

For interchange, use a format that carries the features you need. MusicXML
is a practical exchange format for a score you want to keep editable. MIDI
carries playback events. PDF and SVG carry the engraved page. See the
[format guide](WORKFLOWS.md#inspect-convert-and-export-files) for which
formats crisp_notation reads and writes and how it handles multiple parts.

CLI `convert` keeps parts together when the input and output both have
multipart codecs. Use `--single` or Guitar Pro's `--track` to export one
staff or track. SVG, PDF, and PNG share the same score readers and staff
selection. [Conversion](../packages/crisp_notation_cli/bin/crisp_notation.dart) · [File readers](../packages/crisp_notation_cli/lib/score_files.dart)

GP5 imports both voices per track for staff notation, tablature, MIDI playback,
and conversion to MusicXML or GPIF. Tablature aligns shared onsets, draws
rhythm separately for each voice, and uses free strings for unassigned notes
when the tuning allows it. Ties connect sustained pitches and carry
their string assignments into the next chord when possible. The legacy
Guitar Pro reader recovers the originating fret for a tie continuation.
MusicXML, MEI, MuseScore, Humdrum `**kern`, LilyPond, ABC, and GPIF preserve
individual chord ties. Enter them in Dart with `Score.simple` using
`c4+e4~:h c4+e4:h`. MIDI sustains the selected pitches.
[GP5 reader](../packages/crisp_notation_core/lib/src/gp/gp_binary_reader.dart) · [Tab layout](../packages/crisp_notation_core/lib/src/layout/tab_layout.dart) · [Automatic fretting](../packages/crisp_notation_core/lib/src/layout/tab_fretting.dart) · [Humdrum conversion](../packages/crisp_notation_core/test/kern_test.dart) · [LilyPond conversion](../packages/crisp_notation_core/test/lilypond_test.dart) · [ABC conversion](../packages/crisp_notation_core/test/abc_test.dart)

For the ABC passage `[CE-]2 | [CE-]2 | [CE]2`, abcjs 6.7.3 sustains E4
and reattacks C4 in MIDI. abc2midi 5.03 sustains C4 and reattacks E4 from the
same input. Convert directly to MIDI when you need the specified playback.

MusicXML export preserves the relative timing of overlapping voices,
including tuplets in secondary voices, whole-bar rests, and harmony
offsets. A secondary voice can begin at the barline with voice 1 empty.
[MusicXML timing tests](../packages/crisp_notation_core/test/musicxml_voice_tuplet_tempo_test.dart)

MusicXML export uses the first measure's clef, key, and meter overrides
as the opening signatures, including the meter used to size a bar rest.
An inline clef at offset zero is written at the barline, and a later
clef keeps its onset even within a sustained note. When MusicXML lists
clefs across voice backups, import applies them in score order.
[MusicXML bar-rest tests](../packages/crisp_notation_core/test/bar_rest_test.dart) · [Inline clef tests](../packages/crisp_notation_core/test/inline_clef_roundtrip_test.dart)

For braille music, crisp_notation writes Unicode cells for voice 1 of each
staff and labels the sections in multipart scores. First-measure key and
meter overrides appear in the opening header. Its tie rules follow the
same distinction as MuseScore's braille writer. A chord tie can hold multiple
shared pitches when they all sustain. If a shared pitch reattacks, each
sustained pitch has its own tie sign.
[crisp_notation braille export](../packages/crisp_notation_core/lib/src/braille/braille_writer.dart) · [MuseScore tie logic](https://github.com/musescore/MuseScore/blob/cd76be8e8ae877d4e2c18da38a7bee68f7e81623/src/braille/internal/braille.cpp#L2704)

crisp_notation places a rest-anchored dynamic at the next note and
positions hairpin endpoints on the affected notes. A group of MusicXML
dynamics keeps its order when exported to braille. Voice labels keep a
dynamic or hairpin with its intended voice when MusicXML interleaves voices.
[crisp_notation expression tests](../packages/crisp_notation_core/test/braille_writer_test.dart) · [Music Braille Code §22.3](https://brailleauthority.org/music/Music_Braille_Code_2015.pdf#page=185)

crisp_notation writes a let-ring sign after each marked note or interval.
The cells match the let-ring sign in MuseScore's braille symbol table.
[crisp_notation braille tests](../packages/crisp_notation_core/test/braille_writer_test.dart) · [MuseScore let-ring cells](https://github.com/musescore/MuseScore/blob/cd76be8e8ae877d4e2c18da38a7bee68f7e81623/src/braille/internal/braillecode.cpp#L543) · [Music Braille Code §13.10.2](https://brailleauthority.org/music/Music_Braille_Code_2015.pdf#page=129)

crisp_notation writes pedal-down, pedal-up, and shared-note pedal changes
from sustain-pedal spans, including imported MusicXML pedal changes.
When a retake lasts one note, MusicXML and braille retain its final release.
MusicXML keeps pedals and octave shifts in their named voices. The
pedal signs match the corresponding entries in MuseScore's braille symbol table.
[crisp_notation pedal tests](../packages/crisp_notation_core/test/braille_writer_test.dart) · [MuseScore pedal cells](https://github.com/musescore/MuseScore/blob/cd76be8e8ae877d4e2c18da38a7bee68f7e81623/src/braille/internal/braillecode.cpp#L696) · [Music Braille Code §29.10.1](https://tobyrush.com/braillemusic/notator/dev/guide/braillemusiccode/29/10_1.html)

crisp_notation writes MIDI sustain controller events for pedal presses,
retakes, and releases on the affected voice's channel. It imports these
events as quantized note-anchored pedal spans.
[MIDI export tests](../packages/crisp_notation_core/test/midi_test.dart) · [MIDI control change reference](https://midi.org/midi-1-0-control-change-messages)

MEI round trips preserve note-anchored pedal events across barlines,
including `bounce` for a release and immediate re-press. Import also
supports pedal controls addressed by staff, layer, and beat timestamp.
[MEI pedal tests](../packages/crisp_notation_core/test/mei_test.dart) · [MEI piano pedal reference](https://music-encoding.org/guidelines/dev/mei-all/content/cmn.html)

MEI preserves glissandos, portamentos, octave brackets, and trill
extensions across measures. Each imported span belongs to the staff
that resolves both of its references.
[MEI span tests](../packages/crisp_notation_core/test/mei_test.dart) · [MEI octave reference](https://music-encoding.org/guidelines/v5/elements/octave.html)

MEI preserves rest anchors for dynamics, text, pedals, and octave brackets.
[MEI rest-anchor tests](../packages/crisp_notation_core/test/mei_test.dart)

MEI keeps note-anchored rehearsal labels distinct from text directions
and preserves the placement of dynamics and hairpins. Import resolves
rehearsal labels, text directions, and dynamics with beat timestamps.
[MEI expression tests](../packages/crisp_notation_core/test/mei_test.dart) · [MEI rehearsal reference](https://music-encoding.org/guidelines/v5/elements/reh.html)

MEI imports timestamped hairpins, slurs, slides, and octave brackets
with endpoints in the same or a later measure, using the meter at each endpoint.
[MEI span tests](../packages/crisp_notation_core/test/mei_test.dart) · [MEI slur reference](https://music-encoding.org/guidelines/v5/elements/slur.html)

MEI trill lines can use beat timestamps and keep their written upper
auxiliary accidental through import, export, and braille conversion.
[MEI trill tests](../packages/crisp_notation_core/test/mei_test.dart) · [MEI trill reference](https://music-encoding.org/guidelines/v5/elements/trill.html)

MEI chord labels preserve beat-timestamped entries on tuplet subdivisions
and in secondary layers. When a chord offset crosses a barline, export
uses the destination measure’s beat unit. Braille uses the resulting
onset to place chords in the transcribed voice.
For an exact tuplet note or rest onset with an exported ID, MEI uses
the event reference if a decimal timestamp would round the onset.
MEI round trips also preserve explicit chord lengths for playback,
including gaps before the next chord. A timestamp can place a chord
after the last event of a short layer within its measure.
MEI also imports chord end beats across barlines and meter changes.
Gestural start and end beats provide timing when the corresponding
written timings are absent.
MEI import preserves the chord spelling when a label splits its
accidental, extension, or bass across styled text. It also recognizes
SMuFL quality signs, accidentals and the altered-bass slash by glyph name
or codepoint. MEI can also turn a local `chordref` into a chord symbol
from a definition’s label, written pitches, or intervals above a named
bass. Local `copyof` references also work for definitions and members.
Fretted chord definitions use the staff’s declared course tuning, a named
MEI guitar or lute preset, or
a legacy tuning list on the definition. MEI applies later tuning changes
to subsequent chord references on the affected staff. The same tuning
resolution converts MEI tablature notes and fret groups to pitches and
written rhythms for standard notation. Tab rendering also uses the
original courses when the rendering tuning matches. MusicXML conversion
carries those courses as per-pitch string assignments, so the converted
score can render the same frets when given the original tuning. The CLI
accepts a list of open pitches in tab line order for custom instruments
and reentrant tunings.
[Tablature conversion test](../packages/crisp_notation_core/test/tab_layout_test.dart)

Referenced MEI fretboard grids can be drawn above the corresponding notes,
including barrés across a defined range of courses. Chord identification uses the
same fret positions implied by the barré. MEI export retains the
referenced grids, finger numbers, and barré endpoints. MusicXML import
and export use chord frames, so MEI to MusicXML conversion also carries
the grid, fingering, and barrés whose endpoint notes are at the barré
fret.
[MEI chord timing tests](../packages/crisp_notation_core/test/mei_test.dart) · [MEI harmony reference](https://music-encoding.org/guidelines/v5/elements/harm.html)
[Fretboard diagram tests](../packages/crisp_notation_core/test/chord_diagram_test.dart) · [MusicXML frame reference](https://www.w3.org/2021/06/musicxml40/musicxml-reference/elements/frame/)

MEI import also resolves timestamped figured bass to its staff and layer,
and MusicXML conversion keeps the resulting stack on the bass note.
The MEI and MusicXML codecs preserve continuation rows and extension
lines following a printed figure.
MEI also reads slashed figures written with `rend` and passes the raised
digits to MusicXML and staff engraving.
Accidental placement around styled MEI figure digits survives
conversion to MusicXML.
[Figured-bass conversion tests](../packages/crisp_notation_core/test/figured_bass_crossformat_test.dart) · [MEI figured-bass reference](https://music-encoding.org/guidelines/v5/elements/fb.html)

MIDI export keeps a separate dynamic level for each voice. A momentary
accent affects one note while a lasting mark continues in its voice.
Hairpins produce a velocity ramp across that voice's note onsets.
[MIDI dynamics tests](../packages/crisp_notation_core/test/midi_test.dart)

Both writers read chord intervals upward in bass and tenor clefs, and
downward in treble and alto clefs. They use octave marks to distinguish wide
intervals and unisons and double the end signs for octaves 0 and 8.
[crisp_notation interval tests](../packages/crisp_notation_core/test/braille_writer_test.dart) · [MuseScore chord direction](https://github.com/musescore/MuseScore/blob/cd76be8e8ae877d4e2c18da38a7bee68f7e81623/src/braille/internal/braille.cpp#L1167) · [MuseScore interval logic](https://github.com/musescore/MuseScore/blob/cd76be8e8ae877d4e2c18da38a7bee68f7e81623/src/braille/internal/braille.cpp#L1898) · [MuseScore octave signs](https://github.com/musescore/MuseScore/blob/cd76be8e8ae877d4e2c18da38a7bee68f7e81623/src/braille/internal/braillecode.cpp#L457)

Both writers emit independent dynamics with the word sign and place the
hairpin closing sign after the final affected note and its ties.
[crisp_notation expression tests](../packages/crisp_notation_core/test/braille_writer_test.dart) · [MuseScore hairpin logic](https://github.com/musescore/MuseScore/blob/cd76be8e8ae877d4e2c18da38a7bee68f7e81623/src/braille/internal/braille.cpp#L2873)

Both writers use the same cells for staccato, staccatissimo, accents,
tenuto, bowing, and upward and downward arpeggios. crisp_notation writes
combined marks in Music Braille Code order and places fermatas and
breath marks after the affected note or chord.
[crisp_notation expression tests](../packages/crisp_notation_core/test/braille_writer_test.dart) · [MuseScore articulation cells](https://github.com/musescore/MuseScore/blob/cd76be8e8ae877d4e2c18da38a7bee68f7e81623/src/braille/internal/braille.cpp#L283) · [MuseScore articulation mapping](https://github.com/musescore/MuseScore/blob/cd76be8e8ae877d4e2c18da38a7bee68f7e81623/src/braille/internal/braille.cpp#L1536) · [Music Braille Code §22](https://brailleauthority.org/music/Music_Braille_Code_2015.pdf#page=184)

Both writers use the same cells for note-attached trills, upper and lower
mordents, and standard and inverted turns. crisp_notation places a trill's
auxiliary accidental before the trill sign, independently of the main note's
accidental. For a MusicXML trill line, crisp_notation also writes the
continuation and termination signs around the span and carries over an
explicit accidental on the upper auxiliary.
[crisp_notation ornament tests](../packages/crisp_notation_core/test/braille_writer_test.dart) · [MuseScore ornament cells](https://github.com/musescore/MuseScore/blob/cd76be8e8ae877d4e2c18da38a7bee68f7e81623/src/braille/internal/braille.cpp#L233) · [Music Braille Code §16.3](https://brailleauthority.org/music/Music_Braille_Code_2015.pdf#page=137)

Both writers use the same general glissando sign after the source note.
crisp_notation uses the sign for MusicXML slides as well and marks both
ends when music intervenes.
[crisp_notation braille tests](../packages/crisp_notation_core/test/braille_writer_test.dart) · [MuseScore glissando writer](https://github.com/musescore/MuseScore/blob/cd76be8e8ae877d4e2c18da38a7bee68f7e81623/src/braille/internal/braille.cpp#L2130) · [Music Braille Code §16.6](https://brailleauthority.org/music/Music_Braille_Code_2015.pdf#page=140)

Both writers use the same braille signs for fingerings 1–5 and open
strings and preserve fingerings attached to individual noteheads.
crisp_notation also accepts complete fingering stacks and distributes
them across the written note and interval signs in clef order.
[crisp_notation fingering tests](../packages/crisp_notation_core/test/braille_writer_test.dart) · [MuseScore fingering writer](https://github.com/musescore/MuseScore/blob/cd76be8e8ae877d4e2c18da38a7bee68f7e81623/src/braille/internal/braille.cpp#L2094) · [Music Braille Code §15](https://brailleauthority.org/music/Music_Braille_Code_2015.pdf#page=132)

Both writers use the same five subdivision signs for repeated-note and
repeated-chord tremolos, from eighths through 128ths.
[crisp_notation tremolo tests](../packages/crisp_notation_core/test/braille_writer_test.dart) · [MuseScore tremolo writer](https://github.com/musescore/MuseScore/blob/cd76be8e8ae877d4e2c18da38a7bee68f7e81623/src/braille/internal/braille.cpp#L2809) · [Music Braille Code §14.2](https://tobyrush.com/braillemusic/notator/dev/guide/braillemusiccode/14/2.html)

Both writers use the same short and long appoggiatura signs. crisp_notation
uses short signs for grouped graces and doubles the opening sign in a group
of four or more. MuseScore's writer chooses a sign for each grace from its
stem slash.
[crisp_notation grace tests](../packages/crisp_notation_core/test/braille_writer_test.dart) · [MuseScore grace writer](https://github.com/musescore/MuseScore/blob/cd76be8e8ae877d4e2c18da38a7bee68f7e81623/src/braille/internal/braille.cpp#L2145) · [Music Braille Code §16.2](https://brailleauthority.org/music/Music_Braille_Code_2015.pdf#page=135)

Both writers use single slur marks for short phrases, bracket marks for
longer phrases, and convergence signs when consecutive phrases meet on a note.
[crisp_notation slur tests](../packages/crisp_notation_core/test/braille_writer_test.dart) · [MuseScore slur logic](https://github.com/musescore/MuseScore/blob/cd76be8e8ae877d4e2c18da38a7bee68f7e81623/src/braille/internal/braille.cpp#L2956)

Braille key changes cancel the outgoing sharps or flats with natural signs,
as in music21's key signature conversion. Within a measure, an accidental
carries at its written octave, and a tied continuation keeps its alteration
through the tie.
[crisp_notation accidental tests](../packages/crisp_notation_core/test/braille_writer_test.dart) · [music21 key signatures](https://github.com/cuthbertLab/music21/blob/564085f367b599afea761a41ebe2e3766aeab8c5/music21/braille/basic.py#L432)

Both braille writers use the same signs for quarter-tone and
three-quarter-tone sharps and flats.
[crisp_notation microtone tests](../packages/crisp_notation_core/test/braille_writer_test.dart) · [MuseScore microtonal accidental mapping](https://github.com/musescore/MuseScore/blob/cd76be8e8ae877d4e2c18da38a7bee68f7e81623/src/braille/internal/braille.cpp#L1483) · [Music Braille Code §6.3](https://tobyrush.com/braillemusic/notator/dev/guide/braillemusiccode/6/3.html)

Both crisp_notation and MuseScore write a compact braille triplet sign
and lower-cell numerals for other tuplet sizes. crisp_notation uses the
full numbered form for nested triplets and for triplets alongside other
group sizes in the same bar.
[crisp_notation tuplet tests](../packages/crisp_notation_core/test/braille_writer_test.dart) · [MuseScore tuplet writer](https://github.com/musescore/MuseScore/blob/cd76be8e8ae877d4e2c18da38a7bee68f7e81623/src/braille/internal/braille.cpp#L2834)

Braille export marks written repeat boundaries and emits numbered endings
from the model's pass numbers. Both crisp_notation and MuseScore reset
octave context at a numbered ending.
[crisp_notation repeat tests](../packages/crisp_notation_core/test/braille_writer_test.dart) · [MuseScore volta writer](https://github.com/musescore/MuseScore/blob/cd76be8e8ae877d4e2c18da38a7bee68f7e81623/src/braille/internal/braille.cpp#L2848)

Both writers use the same braille signs for printed segno and coda marks.
They enclose D.C., D.S., To Coda, and Fine in word signs.
[crisp_notation navigation tests](../packages/crisp_notation_core/test/braille_writer_test.dart) · [MuseScore navigation signs](https://github.com/musescore/MuseScore/blob/cd76be8e8ae877d4e2c18da38a7bee68f7e81623/src/braille/internal/braille.cpp#L268) · [Music Braille Code §20.1](https://tobyrush.com/braillemusic/notator/dev/guide/braillemusiccode/20/1.html)

Both braille writers use repeated whole-rest cells for two or three
measures of silence and a numbered whole-rest cell for longer rest runs.
[crisp_notation rest tests](../packages/crisp_notation_core/test/braille_writer_test.dart) · [MuseScore multi-measure rest writer](https://github.com/musescore/MuseScore/blob/cd76be8e8ae877d4e2c18da38a7bee68f7e81623/src/braille/internal/braille.cpp#L2439)

Both writers distinguish written breve rests from whole rests. For a
pitched breve, crisp_notation uses the compound form and MuseScore uses
the whole-note cell plus a suffix.
[crisp_notation breve tests](../packages/crisp_notation_core/test/braille_writer_test.dart) · [MuseScore note values](https://github.com/musescore/MuseScore/blob/cd76be8e8ae877d4e2c18da38a7bee68f7e81623/src/braille/internal/braille.cpp#L2532) · [Music Braille Code §2.2](https://tobyrush.com/braillemusic/notator/dev/guide/braillemusiccode/2/2.html)

Both writers use the same value sign for 256th notes and rests.
crisp_notation writes it once per passage and uses value signs at
subsequent transitions. MuseScore prefixes each 256th event individually.
[crisp_notation rhythm tests](../packages/crisp_notation_core/test/braille_writer_test.dart) · [MuseScore 256th-note writer](https://github.com/musescore/MuseScore/blob/cd76be8e8ae877d4e2c18da38a7bee68f7e81623/src/braille/internal/braille.cpp#L2547) · [Music Braille Code §2.4](https://brailleauthority.org/music/Music_Braille_Code_2015.pdf#page=74)

crisp_notation uses larger and smaller value signs at ambiguous changes
such as half to 32nd and for short values in pickups and unmetered music.
[crisp_notation rhythm tests](../packages/crisp_notation_core/test/braille_writer_test.dart) · [Music Braille Code §2.4.2](https://tobyrush.com/braillemusic/notator/dev/guide/braillemusiccode/2/4_2.html) · [Music Braille Code §2.4.3](https://tobyrush.com/braillemusic/notator/dev/guide/braillemusiccode/2/4_3.html)

crisp_notation preserves X-shaped and diamond-shaped noteheads with
the standard braille prefixes, including individual tones of MusicXML
chords with mixed noteheads.
[crisp_notation notehead tests](../packages/crisp_notation_core/test/braille_writer_test.dart) · [MusicXML notehead reference](https://www.w3.org/2021/06/musicxml40/musicxml-reference/elements/notehead/) · [Music Braille Code §2.5](https://tobyrush.com/braillemusic/notator/dev/guide/braillemusiccode/2/5.html)

Both braille writers express a metronome beat as a C of the specified
duration, followed by the music equals sign and BPM. crisp_notation
places the initial mark before the signatures and parenthesizes later
changes in the music line. A printed inline mark at offset zero supplies
the mark for that barline.
[crisp_notation tempo tests](../packages/crisp_notation_core/test/braille_writer_test.dart) · [MuseScore metronome writer](https://github.com/musescore/MuseScore/blob/cd76be8e8ae877d4e2c18da38a7bee68f7e81623/src/braille/internal/braille.cpp#L2667) · [Music Braille Code §1.8](https://brailleauthority.org/music/Music_Braille_Code_2015.pdf#page=65)

crisp_notation writes MusicXML text directions at their note or rest
and starts a new braille segment at a rehearsal label. These marks keep
their voice assignment through MusicXML round trips.
[crisp_notation text tests](../packages/crisp_notation_core/test/braille_writer_test.dart) · [Music Braille Code §22.3.8](https://tobyrush.com/braillemusic/notator/dev/guide/braillemusiccode/22/3_8.html) · [Music Braille Code §24.2](https://brailleauthority.org/music/Music_Braille_Code_2015.pdf#page=196)

crisp_notation aligns lead-sheet chord symbols below their notes or rests.
The export preserves the written qualities, altered degrees, and slash
basses. It uses tuplet-adjusted durations to place timed entries across
barlines and marks chords that start partway through a note or rest. MusicXML
round trips keep the staff assignment and the harmony onset even when a
cursor movement intervenes before the written anchor. A trailing harmony
with an offset back into the measure also keeps its onset.
[crisp_notation harmony tests](../packages/crisp_notation_core/test/braille_writer_test.dart) · [Music Braille Code §23](https://www.brailleauthority.org/music/Music_Braille_Code_2015.pdf#page=194) · [Music Braille Code §27](https://www.brailleauthority.org/music/Music_Braille_Code_2015.pdf#page=221)
[crisp_notation MusicXML timing tests](../packages/crisp_notation_core/test/chord_symbol_timing_test.dart)

When a timed chord coincides with the start of a measure repeat or
compressed rest, crisp_notation can align it below the corresponding sign.
[crisp_notation harmony tests](../packages/crisp_notation_core/test/braille_writer_test.dart) · [Music Braille Code §27.1.2](https://www.brailleauthority.org/music/Music_Braille_Code_2015.pdf#page=222)

MusicXML simile bars carry a lookback of one, two, or four measures in the
score model. Braille uses a full-measure repeat for a one-bar lookback and
a backward numeral repeat to name an earlier source.
[MusicXML simile reader](../packages/crisp_notation_core/lib/src/musicxml/musicxml_reader.dart) · [Braille repeat tests](../packages/crisp_notation_core/test/braille_writer_test.dart)

Both braille writers distinguish common and cut time from numeric meters.
crisp_notation also writes additive beat groups and adjacent interchangeable
signatures.
[crisp_notation meter tests](../packages/crisp_notation_core/test/braille_writer_test.dart) · [MuseScore time signature writer](https://github.com/musescore/MuseScore/blob/cd76be8e8ae877d4e2c18da38a7bee68f7e81623/src/braille/internal/braille.cpp#L2756)

## Compare rendered scores

Compare layouts when you need to check staff alignment, spacing, or
pagination after importing a score. Use the same input and paper settings
in each renderer, and compare the bars in question before judging the whole
page.

## Set up the comparison

Render your MusicXML score with a known paper size, staff size, and text
font. Use the font included in the native CLI archive or pass a font path explicitly.

```sh
crisp_notation render score.musicxml score.pdf \
  --paper a4 --staff-pt 5 \
  --font /path/to/Bravura.otf --text-font /path/to/text-font.otf
```

Open the same score in your reference engraver. Match the paper orientation,
margins, staff size, and text font where the reference allows it. Preserve
explicit breaks in the source if you are comparing page flow. For a
browser-based inspection, use SVG and give each renderer the same system
width.

## What to compare

| If you are checking | Look at |
| --- | --- |
| Staff alignment | Simultaneous notes and barlines across staves. Use a reader that keeps the full document. |
| Horizontal spacing | Clefs, accidentals, lyrics, dots, and chord symbols where the line is crowded. |
| Vertical spacing | Slurs and dynamics near adjacent staves, lyric rows, and systems on a page. |
| Line and page breaks | Instrument labels, indented first systems, explicit breaks, and the final system. `--justify-last` lets the final system stretch toward the margin. |
| Follow-along playback | Use `timeline` for element IDs, exact onsets and durations, measure indices, and repeat order. Add `--score-tempo` for elapsed time, including tempo changes between beats imported from MIDI, MusicXML, MEI, LilyPond, ABC, MuseScore, Humdrum, or Guitar Pro. For sounding pitches, match note IDs against the score with `pitchesForElements`. |

In Verovio 6.3.0, the MEI and Humdrum examples with mid-bar changes used
one tempo per measure in the timemap. Use
`crisp_notation timeline score.mei --score-tempo` or convert to MIDI with
crisp_notation when you need the timing of each change inside a bar.
[Verovio timemap documentation](https://book.verovio.org/toolkit-reference/output-formats.html#timemap)

A timing comparison and a visual comparison answer different questions.
Two layouts can show the same notes and timings with different slopes,
spacing, or break choices. If a bar has a different rhythm or voice count,
check the [reader and timing workflow](HARDENING.md#diagnose-a-score-that-looks-or-sounds-wrong)
before comparing the drawings.

The [workflow fixtures](HARDENING.md#check-the-reference-scores) compare a small set of scores against pinned Verovio output in CI. For repeated checks over a larger corpus, use the [validation guide](HARDENING.md).
It links to tests that compare MusicXML onsets with Verovio and LilyPond
input with MIDI produced by LilyPond.
