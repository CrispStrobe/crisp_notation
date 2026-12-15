# CLI example

Install the command with `dart pub global activate crisp_notation_cli`.
Use a score you can share when reporting a conversion or rendering issue.

```sh
crisp_notation info tune.musicxml
crisp_notation timeline tune.musicxml --bpm 96
crisp_notation convert tune.musicxml tune.mid
crisp_notation render tune.musicxml tune.svg
crisp_notation render tune.musicxml tune.pdf --font /path/to/Bravura.otf
crisp_notation render riff.tab riff.svg --tab --infer-rhythm
```

The [CLI guide](https://github.com/CrispStrobe/crisp_notation/blob/main/docs/CLI.md)
lists the input formats, explains single-score conversion, and shows how to
set up Flutter for PNG output. Use the
[recognition guide](https://github.com/CrispStrobe/crisp_notation/blob/main/docs/OMR.md)
to transcribe staff images or full pages.
