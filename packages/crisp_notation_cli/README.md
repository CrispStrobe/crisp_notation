# crisp_notation_cli

Inspect, convert, render, and transcribe sheet music from the command line.
Install with Dart or download a native archive or executable from
[GitHub Releases](https://github.com/CrispStrobe/crisp_notation/releases).

```sh
dart pub global activate crisp_notation_cli
crisp_notation --help
```

| Command | Result |
| --- | --- |
| `info score.mxl` | Clef, meter, counts, and expanded timeline length |
| `timeline score.mxl --bpm 96` | Element IDs, musical time, and seconds at a fixed tempo |
| `convert tune.abc tune.musicxml` | An editable file, with parts kept where the codecs support them |
| `render choir.mxl choir.svg` | Engraved notation for the supported parts |
| `render choir.mxl choir.pdf --font /path/to/Bravura.otf` | Paginated vector output with an embedded music font |
| `omr scan.png scan.musicxml --model smt-grandstaff` | Recognized notation from an image, with the native CrispEmbed engine installed |

SVG and PDF support tablature and historical notation. PNG rendering
requires Flutter and a repository checkout. For optical music recognition,
set the CrispEmbed shared library path and choose a recognition model.
For a single-staff export from an ensemble, pass `--single`. The native
archive includes Bravura for embedded SVG and PDF output.

- [Command-line workflows](https://github.com/CrispStrobe/crisp_notation/blob/main/docs/CLI.md) explains file formats, track selection, fonts, and PNG setup.
- [Optical music recognition](https://github.com/CrispStrobe/crisp_notation/blob/main/docs/OMR.md) gives native setup and examples for staff images and full pages.
- [Dart interchange workflows](https://github.com/CrispStrobe/crisp_notation/blob/main/docs/DART.md#import-and-convert-a-full-score) shows how to preserve all parts.

Code is [MIT-licensed](LICENSE).
