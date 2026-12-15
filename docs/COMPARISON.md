# Compare notation tools

Choose a tool by the workflow you need. The table covers how you enter or
load scores and what each tool is designed to produce.

| Tool | Workflow | Reference |
| --- | --- | --- |
| crisp_notation | Add notation to a Flutter app or process score files in Dart. The library provides score models, hit regions, playback timing, and engraving. The CLI handles conversion and SVG, PDF, and PNG export. | [crisp_notation workflows](WORKFLOWS.md) |
| CometBeat | Practice music or edit a score with a touch interface. Its score and tablature workshops build on crisp_notation and provide app-level playback and editing. | [CometBeat](https://github.com/CrispStrobe/cometbeat) |
| LilyPond | Compile text-based scores into engraved pages and optionally generate MIDI from the same source. | [LilyPond manuals](https://lilypond.org/manuals) |
| MuseScore Studio | Enter and edit notation in a desktop score editor, then export to print, image, interchange, or playback formats. | [Note entry](https://handbook.musescore.org/basics/entering-notes-and-rests) and [file export](https://handbook.musescore.org/file-management/file-export) |
| Verovio | Embed engraving from MEI and other score formats using a toolkit with SVG, MIDI, and a timing map. | [Verovio toolkit options](https://book.verovio.org/toolkit-reference/toolkit-options.html) |
| Frescobaldi | Edit LilyPond source with completion, a score preview with point-and-click navigation, and MIDI audition. | [Frescobaldi features](https://www.frescobaldi.org/) |
| Denemo | Enter notation with a graphical editor, computer keyboard, or MIDI controller and typeset it through LilyPond. | [Denemo](https://www.denemo.org/) |
| abcm2ps | Typeset ABC tunebooks from the command line as SVG or PostScript. | [abcm2ps manual](https://github.com/lewdlime/abcm2ps/blob/master/abcm2ps.rst) |

For interchange, use a format that carries the features you need. MusicXML
is a practical exchange format for a score you want to keep editable. MIDI
carries playback events. PDF and SVG carry the engraved page. See the
[format guide](WORKFLOWS.md#inspect-convert-and-export-files) for which
formats crisp_notation reads and writes and how it handles multiple parts.

## Compare rendered scores

Compare layouts when you need to check staff alignment, spacing, or
pagination after importing a score. Use the same input and paper settings
in each renderer, and compare the bars in question before judging the whole
page.

## Set up the comparison

Render your MusicXML score with a known paper size, staff size, and text
font. Supply the music font separately so the command works outside a
repository checkout.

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
| Follow-along playback | Note pitch, onset, duration, and the order of repeat passes. Use `timeline` for this check. |

A timing comparison and a visual comparison answer different questions.
Two layouts can show the same notes and timings with different slopes,
spacing, or break choices. If a bar has a different rhythm or voice count,
check the [reader and timing workflow](HARDENING.md#diagnose-a-score-that-looks-or-sounds-wrong)
before comparing the drawings.

For repeated checks over a corpus, use the [validation guide](HARDENING.md).
It links to tests that compare MusicXML onsets with Verovio and LilyPond
input with MIDI produced by LilyPond.
