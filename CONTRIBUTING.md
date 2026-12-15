# Contributing

Use [Development and releases](docs/DEVELOPMENT.md) to set up the
workspace, build the example, and run tests. Use
[Validate scores and rendering](docs/HARDENING.md) to narrow a report
to the input format, the playback timeline, or the renderer.

## Every change

- `dart format`, and `flutter analyze` at the repo root with zero issues.
- All tests green: `dart test` in `packages/crisp_notation_core` and
  `packages/crisp_notation_cli`, `CI=true flutter test` in
  `packages/crisp_notation`.
- A `CHANGELOG.md` entry under `## Unreleased` in each package you touched.

## Test the engraving rule

State what a reader of the printed page would check.

- **Good:** "a piece that ends on a repeat ends with exactly one closing
  barline, the repeat's", "no notehead overlaps the time signature".
- **Weak:** "the layout has 3 thick lines" — fine as a supporting detail, not
  as the claim. If you write a count, say in the comment *why* that number is
  correct engraving, and check it against a reference (Gould, *Behind Bars*;
  LilyPond's or MuseScore's output of the same music).

Three tools do this for you:

- **`test/support/layout_lint.dart`** (core) — `lintLayout` checks a finished
  `ScoreLayout` against engraving rules: barline groups engravers draw, the
  staff ending on its closing barline, repeat dots beside a repeat barline,
  no notehead on the clef/key/time signature or a barline, no element drawn
  twice. `barlineMismatches` compares the drawn barlines with what the score's
  measures ask for. Run new layout features through both.
- **`test/barline_grid_test.dart`** — every barline style and repeat at the
  first, middle and last bar, on and off a line break, through every layout
  entry point (single line, wrapped, grand staff, staff systems, notation +
  tab). A new barline kind or layout entry point belongs in this grid.
- **`test/live_corpus_test.dart`** — the same rules over ~4,700 real scores
  in six formats, plus the LilyPond MusicXML test suite and the W3C examples
  (opt-in, see the file's header; the corpus is not in the repo). Its ceilings only go down: a
  change that raises one is a regression, a change that lowers one should
  lower the ceiling in the same commit.

## Reference renderings

`packages/crisp_notation/test/goldens_svg/` holds the reference SVG for
each golden scene. Use the
[baseline commands](docs/DEVELOPMENT.md#update-render-baselines) to update
SVG in a portable environment or PNG on macOS. Review the rendered result
of each changed file before committing it.
