# Command-line workflows

Install the CLI with `dart pub global activate crisp_notation_cli`, or
download a native executable from
[GitHub Releases](https://github.com/CrispStrobe/crisp_notation/releases).
Run `crisp_notation --help` for the argument syntax. From a repository
checkout, run `flutter pub get` at the root and use
`dart run packages/crisp_notation_cli/bin/crisp_notation.dart` in place of
the installed command.

## Inspect a score and its playback

```sh
crisp_notation info score.mxl
crisp_notation info guitar.gp --track 1
crisp_notation timeline score.mxl --bpm 96
crisp_notation timeline score.mxl --no-expand
```

`info` reports the selected score's clef, meter, counts, and expanded
timeline length. For GP, GPX, or GPIF it also prints track names. Track
indices start at zero.

`timeline` emits tab-separated element IDs, exact starts and durations
in whole notes, seconds at the supplied quarter-note tempo, and measure
indices. It expands repeats and navigation by default. Use `--no-expand`
for written order. To map timing to pitches or follow score tempo changes,
use the [Dart timing workflow](DART.md#schedule-playback-and-follow-a-performance).

## Convert files and preserve parts

```sh
crisp_notation convert tune.abc tune.musicxml
crisp_notation convert tune.musicxml tune.mxl
crisp_notation convert tune.musicxml tune.mid
crisp_notation convert guitar.gp5 guitar.musicxml --track 1
crisp_notation convert tune.musicxml tune.brl
crisp_notation convert input.dat output.dat --from mei --to musicxml
```

The extensions select the codecs unless you supply `--from` or `--to`.
`convert`, `info`, and `timeline` operate on a single `Score`. To retain
the parts of an ensemble when converting, use a multipart reader and
writer in [the Dart guide](DART.md#import-and-convert-a-full-score).

| Input format | Input extension or selector | Writable from the CLI |
| --- | --- | --- |
| MusicXML | `.musicxml`, `.xml` or `musicxml`; `.mxl` or `mxl` for compressed MusicXML | `.musicxml`, `.mxl` |
| MEI | `.mei` or `mei` | `.mei` |
| Humdrum `**kern` | `.krn`, `.kern` or `kern` | `.krn` |
| ABC and LilyPond | `.abc` or `abc`; `.ly` or `ly` | `.abc`, `.ly` |
| MIDI | `.mid`, `.midi` or `midi` | `.mid`, `.midi` |
| MuseScore | `.mscx` or `mscx`; `.mscz` or `mscz` | `.mscx`, `.mscz` |
| Guitar Pro | `.gp`, `.gpx`, `.gp5`, `.gp4`, `.gp3`, `.gpif` or the matching selector | `.gp`, `.gpif` |
| GABC or plain-text tab | `.gabc` or `gabc`; `.tab`, `.crd`, `.txt` or `asciitab` | Use a writable score format above |
| Braille music | Export workflow | `.brl` |

For notation exchange, choose a format that represents the information
you need. MIDI carries sounding events and cannot preserve written
enharmonics, slur shapes, or page breaks. For visual delivery, render the
score instead of converting it.

## Render an image or a page

### SVG

```sh
crisp_notation render choir.mxl choir.svg --width 120 --justify-last
crisp_notation render choir.mxl choir.svg \
  --metadata /path/to/bravura_metadata.json --text-font /path/to/lyrics.ttf
```

SVG uses built-in Bravura metrics when it cannot find a metadata file. In
that case, the SVG references the music font by family. To embed Bravura,
use the checkout's `assets/smufl/bravura_metadata.json` with
`assets/fonts/Bravura.otf` in the same asset tree. `--text-font` supplies measurements
and an embedded font for lyrics and markings. `--no-embed-font` leaves font
references in the SVG.

A multipart MusicXML, MEI, kern, ABC, or LilyPond score uses a shared system
width. `--width` measures that width in staff spaces. `--staff-space`
scales the SVG output in pixels. `--hide-empty` drops empty staves on
eligible systems, `--no-system-context` hides instrument labels and
line-start bar numbers, and `--no-title` hides the imported title block.
Use `--single` to render one score and `--justify-last` to stretch the
last system in wrapped multipart SVG output.

### PDF

```sh
crisp_notation render choir.mxl choir.pdf --font /path/to/Bravura.otf \
  --paper a4 --staff-pt 5 --landscape --justify-last
```

PDF embeds the music font. Supply `--font` when you run outside a checkout
or when the font cannot be found from `--metadata`. Choose `a4` or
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

For a single staff, pass plain MusicXML or MIDI. Multipart PNG accepts
MusicXML, MXL, MEI, kern, or ABC when the CLI detects multiple staves.
To render a LilyPond ensemble to PNG, read the full score with
`multiPartFromLilyPond` and write it with `multiPartToMusicXml` first. For
a single score or a selected Guitar Pro track, use CLI `convert` to
MusicXML first. SVG/PDF font and house-style options belong to the vector
renderers. PNG uses the Flutter harness's font setup. Use `--staff-space`
to change image scale, or `--tab --tuning dropD` to rasterize a compatible
single-staff input as tablature. For multipart PNG, `--width` controls
system wrapping, and `--hide-empty`, `--no-system-context`, and
`--no-title` control what appears around the staves.

## Render tablature and historical notation

```sh
crisp_notation render guitar.gp guitar.svg --tab --track 1 --tuning dropD
crisp_notation render riff.tab riff.svg --tab --infer-rhythm
crisp_notation render chant.gabc chant.svg --square
crisp_notation render manuscript.mei manuscript.pdf --mensural --font /path/to/Bravura.otf
```

Tab rendering uses standard guitar, Drop D, or bass tuning through
`--tuning std|dropD|bass`. Plain-text tab defaults to eighth-note durations.
`--infer-rhythm` estimates durations from column spacing. The square and
white mensural paths render GABC and MEI respectively, and write SVG or PDF.

For a house style, save this example as `style.json` and pass
`--style style.json` to an SVG or PDF render.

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
