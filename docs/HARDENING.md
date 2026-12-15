# Validate scores and rendering

Use these checks to tell whether a difference comes from reading a score,
calculating playback, or laying it out. A round trip checks what survives a
conversion. An independent reference checks whether the source was read
correctly in the first place.

| Check | What it covers |
| --- | --- |
| [Codec round trips](../packages/crisp_notation_core/test/roundtrip_fidelity_test.dart) | Shared model data through a write and read cycle. MIDI checks focus on sounding events. |
| [Barline grid](../packages/crisp_notation_core/test/barline_grid_test.dart) and [layout lint](../packages/crisp_notation_core/test/support/layout_lint.dart) | Staff endings, barline styles, alignment, and note or stem collisions in laid-out scores. |
| [Live corpus](../packages/crisp_notation_core/test/live_corpus_test.dart) | Layout and fidelity over real third-party scores. |
| [LilyPond timing comparison](../packages/crisp_notation_core/test/lilypond_oracle_test.dart) and [Verovio comparison](../packages/crisp_notation_core/test/verovio_oracle_test.dart) | Independent timing and notation comparisons on opt-in corpora. |
| [Reader robustness](../packages/crisp_notation_core/test/reader_robustness_test.dart) and [Guitar Pro fuzzing](../packages/crisp_notation_cli/test/gp_binary_fuzz_test.dart) | Safe handling of malformed or mutated inputs. |
| [Golden scenes](../packages/crisp_notation/test/golden_test.dart) | Portable SVG geometry and macOS PNG baselines for visual regressions. |

Run the checked-in suites with the commands in [Development and releases](DEVELOPMENT.md#set-up-the-workspace).
To run the live corpus locally, resolve the workspace, then point the test
at a directory of source scores. The third-party corpus stays outside the
repository. See each reference test's header for its fixture requirements.

```sh
cd packages/crisp_notation_core
CRISP_NOTATION_CORPUS=/path/to/scores dart test test/live_corpus_test.dart
```

## Check the reference scores

The [workflow fixtures](../packages/crisp_notation_core/test/data/reference)
are small MusicXML scores for a transposing quartet, cross-staff piano,
repeats with two tempos, and lyrics. CI compares written pitches and playback
onsets with saved Verovio 6.3.0 results. The layout tests check aligned
barlines, lyric spacing, and the quartet's explicit page break. Run them
from the core package.

```sh
dart test test/reference_workflows_test.dart
```

To regenerate the reference data, use Python with `verovio==6.3.0`
installed and run the [generator](../packages/crisp_notation_core/tool/verovio_oracle/make_workflow_reference.py).

```sh
python3 tool/verovio_oracle/make_workflow_reference.py
```

## Diagnose a score that looks or sounds wrong

1. Inspect the part and its measure with `crisp_notation info` or the matching
   core reader. Use a multi-part reader if the passage relies on more than one
   staff.
2. Run `crisp_notation timeline` when onsets, durations, or repeat order differ.
   Try `--no-expand` to check document order before repeats and jumps are
   applied. Check the pitches on the model elements identified by the timeline.
3. Render to SVG or PDF to inspect the engraved output. If timing agrees and
   the drawing differs, check the text font, available system width, and any
   explicit breaks in the source.
4. To report a problem, include a score you can share, the command or API call,
   the part and measure, and the expected and actual output. A small excerpt
   makes a good regression fixture.

See [Compare rendered scores](COMPARISON.md#compare-rendered-scores) for a
side-by-side workflow.
