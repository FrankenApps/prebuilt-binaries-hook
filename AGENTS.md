# AGENTS.md

Guidance for coding agents working in this repository.

## What this is

A Dart package for build hooks (`hook/build.dart`) that downloads prebuilt native libraries, mostly
from GitHub releases, instead of building them from source. It is independent of the language the
library is written in. It started as a pull request for
[native_toolchain_rust](https://github.com/GregoryConrad/native_toolchain_rust/pull/86).

Two principles guide its behaviour:

- **The app decides.** With `tryRun`, nothing is downloaded unless the developer of the app opted in.
- **No silent fallback.** Once opted in, every problem (settings, network, checksum) fails the build.

## Repository layout

A Dart pub workspace (root `pubspec.yaml`, SDK `^3.13.0`):

| Path | Purpose |
|---|---|
| `prebuilt_binaries_hook/` | The package (workspace member). |
| `prebuilt_binaries_hook/example/` | Example package `native_add` with a C library, also the fixture of the end-to-end tests. Not a member. |
| `test/e2e/prebuilt_binaries_e2e/` | Desktop end-to-end tests and the server with prebuilt binaries (workspace member). |
| `test/e2e/prebuilt_binaries_flutter_e2e/` | Flutter app for the Android and iOS end-to-end test. Not a member. |

The example and the Flutter app are not members because hooks are configured in the root of a
workspace, and they need their own configuration.

The root `README.md` is a symlink to `prebuilt_binaries_hook/README.md`, the user-facing documentation.

## Architecture

All in `prebuilt_binaries_hook/lib`:

- `prebuilt_binaries_hook.dart`: the public export list. New public types must be added here explicitly.
- `src/prebuilt_binary_builder.dart`: `PrebuiltBinaryBuilder`, the only public type. `tryRun` (opt-in,
  returns whether the library was added) and `run` (always downloads) merge the settings, resolve the
  URL, download, and add the `CodeAsset`.
- `src/app_settings.dart`: finds and reads the settings of the app: the user-define
  `prebuilt_binaries` in the pubspec and `prebuilt_binaries_hook.toml` in the root project. Fails if a
  workspace member has that file.
- `src/settings.dart`: `PrebuiltBinarySettings` (parsing, validation, precedence) and `Checksums`. The
  only place that knows the names of the settings, so both sources always support the same ones.
- `src/target.dart`: target triples and other names of the target for placeholders.
- `src/url_template.dart`: replaces the placeholders in URLs.
- `src/download.dart`: downloads into the cache in `outputDirectoryShared`, keyed by URL, and
  verifies checksums.

## Commands

Run from the repository root unless noted.

```shell
flutter pub get                                                   # workspace dependencies
(cd test/e2e/prebuilt_binaries_flutter_e2e && flutter pub get)    # not a workspace member
dart format --set-exit-if-changed prebuilt_binaries_hook test/e2e
flutter analyze prebuilt_binaries_hook test/e2e/prebuilt_binaries_e2e test/e2e/prebuilt_binaries_flutter_e2e
(cd prebuilt_binaries_hook && dart test)
(cd test/e2e/prebuilt_binaries_e2e && dart test)                  # end-to-end, needs a C compiler
test/e2e/run_mobile.sh android                                    # or ios: end-to-end on an emulator or simulator
```

CI (`.github/workflows/ci.yml`) runs the commands above on the newest supported Flutter. On the oldest
one (Flutter 3.47.0 / Dart 3.13), it runs the desktop end-to-end tests, and the package tests after
`flutter pub downgrade`. Keep dependency lower bounds honest.

## Tests

- `prebuilt_binaries_hook/test/`: tests of the package without running hooks. They use a real local
  HTTP server and temporary directories instead of mocks.
- `test/e2e/`: apps built by the real SDK, see its README. Behaviour that depends on the hooks
  runner (caching, reruns, bundling) belongs here.
- Test names read as sentences: `test('Should ...', ...)`.

## Conventions

### Documentation (required)

- **Every function and method gets a short, descriptive doc comment**, including private ones and
  test helpers. Types, fields and enum values that are not self-explanatory are documented too.
- Keep doc comments (`///`) to one or two sentences that say what it does and anything a caller must
  know (preconditions, errors, side effects). Do not restate the signature.
- Reference identifiers with `[name]`.
- Test cases are described by their name and need no doc comment; test helpers do.
- Private constructors that only assign fields need no doc comment.

### Source comments (sparse)

- Comment only what the code cannot say: a non-obvious reason, an invariant, a workaround with its
  upstream issue link. One short, precise line is the norm.
- No comments that narrate what the next line does, no commented-out code, no changelog-style
  remarks.

### Code style

- `dart format` and the recommended set of `package:lints`. Use `package:prebuilt_binaries_hook/src/...`
  imports inside the package. Mark cross-file helpers that are not public API with `@internal`.
- Report errors with the types of `package:hooks`: `InfraError` if the download fails, `BuildError`
  for everything else. The message must say what to fix, because the hooks runner prints it to
  the user.
- Public API and settings are documented in `prebuilt_binaries_hook/README.md`.

### Changes and commits

- Add an entry under `## Unreleased` in `prebuilt_binaries_hook/CHANGELOG.md`. Prefix breaking changes
  with `**BREAKING**:`.
- Commit messages follow Conventional Commits: `feat:`, `fix(toml):`, `chore:`, `test:`, `ci:`.

## Gotchas

- Never declare a missing file as a dependency of the hook: the hooks runner then reruns the hook on
  every build and logs an error. It does not do so for a link to a missing file, which is how a new
  `prebuilt_binaries_hook.toml` is noticed (`_linksToMissing` in `app_settings.dart`).
- One of these links must be outside of `.dart_tool`: Flutter does not report files in there to Gradle
  and Xcode, which then skip the build. The desktop tests cannot detect this, only `run_mobile.sh
  android` after a build from source can.
- The hooks runner strips most environment variables, so settings cannot come from them.
- Hooks for several targets share `outputDirectoryShared` and can run concurrently: files there
  must appear atomically.
- The file name of a library must be the same for all targets of a platform, or Flutter cannot
  create frameworks for Apple platforms.
- Unknown settings are errors on purpose: a misspelled `sha256` must not disable the verification.
