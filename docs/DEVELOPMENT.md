# Development and releases

## Set up the workspace

Use the Flutter SDK version pinned in [CI](../.github/workflows/ci.yml).
Run `flutter pub get` at the repository root. Pub resolves the core,
Flutter package, CLI, and Flutter example together. Use the Dart executable
from the same Flutter SDK for workspace checks.

```sh
flutter pub get
dart format --output=none --set-exit-if-changed packages/*/lib packages/*/test
flutter analyze
(cd packages/crisp_notation_core && dart test)
(cd packages/crisp_notation_cli && dart test)
(cd packages/crisp_notation && CI=true flutter test)
```

The CLI's PNG tests invoke Flutter. Keep it on `PATH` when testing from
the CLI package. The [validation guide](HARDENING.md) covers external
score fixtures, reference comparisons, and how to diagnose failures.

## Run or build the example

```sh
cd packages/crisp_notation/example
flutter run
```

Open **Gallery** for rendering examples or **Interactive** to place and
select notes. Choose a device with `flutter devices` or `flutter run -d`.
From the same directory, use the relevant build for your target:

| Target | Command |
| --- | --- |
| Browser | `flutter build web`, or `flutter build web --wasm` for the Wasm web build |
| Android demo | `flutter build apk --debug` with the Android SDK and Java configured |
| iOS compile check | `flutter build ios --no-codesign` with Xcode |
| macOS example | `flutter run -d macos` with the macOS Flutter toolchain |

The Android build writes `build/app/outputs/flutter-apk/app-debug.apk`.
Flutter web output is under `build/web`. The
[standalone core Wasm workflow](WORKFLOWS.md#run-the-core-in-a-browser)
compiles the Dart library without Flutter widgets.

## Update render baselines

SVG compares layout geometry in CI. PNG compares pixels on macOS, where
the baselines were generated. Use the command for the baseline you mean to
update, then review the changed images.

```sh
cd packages/crisp_notation
CI=true UPDATE_SVG_GOLDENS=1 flutter test test/golden_test.dart
env -u CI flutter test --update-goldens test/golden_test.dart  # macOS
env -u CI flutter test test/golden_test.dart                    # check local PNGs
```

## Check compatibility with CometBeat

The [source workflow](../.github/workflows/downstream-cometbeat.yml) tests
CometBeat with this repository checked out beside it. Reproduce the
sibling checkout arrangement with `crisp_notation`, `cometbeat`,
`CrispEmbed`, and `onnx_runtime_dart` under the same parent directory.
Use the Flutter SDK version from the source workflow. Run `flutter pub get`
in `cometbeat`, then run the test selection from the workflow. From an
authenticated checkout, you can also dispatch the hosted job with
`gh workflow run downstream-cometbeat.yml --ref main`.

The [published-package workflow](../.github/workflows/published-cometbeat.yml)
replaces CometBeat's notation path dependencies with versions served by
pub.dev. If those tests fail, it also tests the equivalent tagged sources
when available. Use the two results to distinguish a consumer using a
newer API from a published archive that behaves differently from its tag.
Run it on demand with `gh workflow run published-cometbeat.yml --ref main`
and check the versions printed in the job log.

The [Flutter canary](../.github/workflows/flutter-canary.yml) checks the
latest Flutter stable. If it reports a failure, reproduce the failing step
before changing the CI pin. When bumping Flutter, check the release
builds too, including the example's Android Gradle toolchain.

## Publish a release

Update the package versions, dependency constraints, and changelogs
together. Run the workspace checks and then run
`dart pub publish --dry-run` from each package directory. The package tag
workflows publish through pub.dev's GitHub Actions integration. Point all
three package tags at the same release commit.

| Order | Tag | Result |
| --- | --- | --- |
| 1 | `crisp_notation_core-v<version>` | Publishes the core to pub.dev |
| 2 | `crisp_notation_cli-v<version>` | Publishes the CLI that depends on the core |
| 3 | `crisp_notation-v<version>` | Publishes the Flutter package, whose PNG harness uses the CLI as a dev dependency |
| 4 | `v<version>` | Triggers the GitHub release asset build |

After publishing the core and then the CLI, verify each version is available
on pub.dev before pushing the next package tag. From the release commit, create the
GitHub Release and its tag together. Set `version` to the version from the
package pubspecs and supply release notes in the file below.

```sh
gh release create "v$version" --target "$(git rev-parse HEAD)" \
  --title "v$version" --notes-file /path/to/release-notes.md
```

The [release workflow](../.github/workflows/release.yml) attaches the
native CLI binaries and their archives with Bravura, the Android demo APK,
and the Wasm modules.
Check all published packages and the hosted CometBeat run against the new
versions before calling a release complete.
