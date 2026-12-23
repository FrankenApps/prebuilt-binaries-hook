# prebuilt_binaries_hook

[![pub package](https://img.shields.io/pub/v/prebuilt_binaries_hook.svg)](https://pub.dev/packages/prebuilt_binaries_hook)
[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](https://opensource.org/licenses/MIT)

Download prebuilt native libraries, e.g. from GitHub releases, in a Dart [build hook](https://dart.dev/tools/hooks) instead of building them from source.

Packages with native code usually compile it on the machine of every user, who needs the toolchain, disk space, and time for that.
With this package, a build hook can offer a download as an alternative:

- Works with any language: Rust, C, C++, Zig, Go, ...
- Opt-in: nothing is downloaded unless the developer of the **app** asks for it
- Verifies SHA-256 checksums
- Downloads each library once per version and target, also after changing the settings
- Fails the build with a clear message instead of silently falling back to building from source

> **Security:** a prebuilt library runs with all privileges of your app, and nobody can tell from the outside whether it was built from the source code it claims.
> Prefer building from source. Otherwise, only download from sources you trust, ideally binaries that you built yourself, and configure checksums.

## Table of Contents

- [For package authors](#for-package-authors)
  - [Offer prebuilt binaries](#-offer-prebuilt-binaries)
  - [Provide defaults](#-provide-defaults)
  - [Packages without source build](#-packages-without-source-build)
  - [Publish binaries with GitHub releases](#-publish-binaries-with-github-releases)
- [For app developers](#for-app-developers)
  - [Opt in](#-opt-in)
  - [Settings](#-settings)
  - [Placeholders](#-placeholders)
  - [Checksums](#-checksums)
  - [Precedence](#-precedence)
  - [Build from source in CI](#-build-from-source-in-ci)
- [Troubleshooting](#troubleshooting)
- [Supported Dart versions](#supported-dart-versions)

## For package authors

### ➤ Offer prebuilt binaries

Add `prebuilt_binaries_hook` to the `dependencies` (not the `dev_dependencies`) and call `tryRun` in `hook/build.dart` before building from source.
It returns `false` if the app did not opt in:

```dart
import 'package:hooks/hooks.dart';
import 'package:native_toolchain_rust/native_toolchain_rust.dart';
import 'package:prebuilt_binaries_hook/prebuilt_binaries_hook.dart';

void main(List<String> args) async {
  await build(args, (input, output) async {
    const prebuilt = PrebuiltBinaryBuilder(
      assetName: 'src/ffi.g.dart', // The same as for the source build.
      libraryName: 'my_crate', // Defaults to the package name.
    );
    if (await prebuilt.tryRun(input: input, output: output)) {
      return;
    }
    await const RustBuilder(
      assetName: 'src/ffi.g.dart',
    ).run(input: input, output: output);
  });
}
```

See [example](https://github.com/FrankenApps/prebuilt-binaries-hook/tree/main/prebuilt_binaries_hook/example) for a complete package with a C library.

### ➤ Provide defaults

If you publish binaries yourself, set `url` and `sha256`, so that apps only need to set `enabled: true`.
Checksums that ship with your package protect its users even if someone replaces the files of a release:

```dart
const prebuilt = PrebuiltBinaryBuilder(
  assetName: 'src/ffi.g.dart',
  url: 'https://github.com/<owner>/<repo>/releases/download/v{version}/my_crate-{target}.bin',
  sha256: {
    'aarch64-apple-darwin': '<64 hex digits>',
    'x86_64-unknown-linux-gnu': '<64 hex digits>',
  },
);
```

### ➤ Packages without source build

If your package cannot be built from source, call `run` instead of `tryRun`. It downloads the library whether or not the app opted in.

### ➤ Publish binaries with GitHub releases

Upload one shared library per target to a release. A download URL looks like this:

```
https://github.com/<owner>/<repo>/releases/download/<tag>/<file name>
```

For example, for a Rust crate in `rust/`:

```yaml
on:
  release:
    types: [ published ]

jobs:
  prebuilt-binaries:
    strategy:
      matrix:
        include:
          - { os: macos-latest, target: aarch64-apple-darwin, file: libmy_crate.dylib }
          - { os: ubuntu-latest, target: x86_64-unknown-linux-gnu, file: libmy_crate.so }
          - { os: windows-latest, target: x86_64-pc-windows-msvc, file: my_crate.dll }
          # ... and all other targets that you support.
    runs-on: ${{ matrix.os }}
    permissions:
      contents: write
    defaults:
      run:
        shell: bash
        working-directory: rust
    steps:
      - uses: actions/checkout@v7
      - run: rustup target add ${{ matrix.target }}
      - run: cargo build --release --target ${{ matrix.target }}
        env:
          # Dart changes the install name of the library, which needs space for it.
          CARGO_TARGET_AARCH64_APPLE_DARWIN_RUSTFLAGS: -C link-arg=-Wl,-headerpad_max_install_names
      # The name of the file becomes the name in the download URL.
      - run: cp "target/${{ matrix.target }}/release/${{ matrix.file }}" "my_crate-${{ matrix.target }}.bin"
      - run: gh release upload "${{ github.event.release.tag_name }}" "my_crate-${{ matrix.target }}.bin"
        env:
          GH_TOKEN: ${{ github.token }}
```

Link libraries for macOS and iOS with `-headerpad_max_install_names`, whatever language they are written in.
Otherwise, [the build of an app can fail](#troubleshooting).

GitHub shows the SHA-256 checksum of each file on the release page. To list all of them:

```shell
gh release view <tag> --json assets --jq '.assets[] | "\(.name) \(.digest)"'
```

## For app developers

### ➤ Opt in

If a package supports it, configure the download in the `pubspec.yaml` of your app:

```yaml
hooks:
  user_defines:
    some_package:
      prebuilt_binaries:
        url: https://github.com/<owner>/<repo>/releases/download/v{version}/my_crate-{target}.bin
        sha256:
          aarch64-apple-darwin: <64 hex digits>
          x86_64-unknown-linux-gnu: <64 hex digits>
```

Or in a file `prebuilt_binaries_hook.toml` next to it:

```toml
[prebuilt-binaries.some_package]
url = "https://github.com/<owner>/<repo>/releases/download/v{version}/my_crate-{target}.bin"

[prebuilt-binaries.some_package.sha256]
aarch64-apple-darwin = "<64 hex digits>"
x86_64-unknown-linux-gnu = "<64 hex digits>"
```

In a [pub workspace](https://dart.dev/tools/pub/workspaces), both belong in the root of the workspace and apply to all of its apps.
The build fails if a member of the workspace has a `prebuilt_binaries_hook.toml`.
However, Dart **ignores** `hooks` in the `pubspec.yaml` of a member without a warning.

### ➤ Settings

Both places support the same settings:

| Setting | Description |
|---|---|
| `enabled` | Whether to download the library. Defaults to `true` if there are any settings for the package, even empty ones. |
| `url` | The `http` or `https` URL of the library, with [placeholders](#-placeholders). Required, unless the package has a default. |
| `sha256` | The accepted checksums: a single one, a list of which one must match, or a map from target triples to either. A map must contain every target that you build for. Without checksums, the library is **not verified**. |

### ➤ Placeholders

| Placeholder | Description | Example |
|---|---|---|
| `{version}` | The version of the package | `1.2.3` |
| `{target}` | The Rust target triple | `aarch64-apple-darwin`, `aarch64-apple-ios-sim`, `armv7-linux-androideabi` |
| `{os}` | The operating system | `android`, `ios`, `ios-simulator`, `linux`, `macos`, `windows` |
| `{arch}` | The architecture as named by Dart | `arm`, `arm64`, `ia32`, `riscv64`, `x64` |
| `{lib-name}` | The file name of the library on the target platform | `libmy_crate.so`, `libmy_crate.dylib`, `my_crate.dll` |

The name of the downloaded file does not matter; it is renamed to `{lib-name}`.
It must be the library itself: archives are not supported.

Use a URL that changes with every version, e.g. with `{version}`.
Libraries are cached by URL, so without checksums, a URL like `https://github.com/<owner>/<repo>/releases/latest/download/<file name>` keeps using the library that was downloaded first, even after an update of the package.

### ➤ Checksums

Each downloaded library must match one of the checksums in `sha256`.
If you do not want to list them by target, use a list with the checksums of all targets:

```toml
[prebuilt-binaries.some_package]
url = "https://github.com/<owner>/<repo>/releases/download/v{version}/my_crate-{target}.bin"
sha256 = [
  "<64 hex digits>",
  "<64 hex digits>",
]
```

If none matches, the library is discarded and the build fails with its actual checksum.
Either the checksums are outdated, e.g. after an update of the package, or someone replaced the file, so only update them if you trust it.
To build from source instead, set `enabled = false`.

### ➤ Precedence

Settings in `prebuilt_binaries_hook.toml` override those in the pubspec, which override the defaults of the package.
Checksums belong to a URL: if you override `url`, the checksums of the overridden URL no longer apply.

### ➤ Build from source in CI

Add `prebuilt_binaries_hook.toml` to your `.gitignore` to download the libraries on your machine only.
The CI does not have the file and builds from source.

## Troubleshooting

- **The library is still built from source after creating `prebuilt_binaries_hook.toml`.**
  This can only happen on Windows without the [developer mode](https://learn.microsoft.com/windows/apps/get-started/enable-your-device-for-development), which Flutter also needs for plugins.
  Enable it, or run `flutter clean` once (delete `.dart_tool/hooks_runner` if your app does not use Flutter).
  The reason is that the hook creates symbolic links to the missing file, in `.dart_tool` and in `prebuilt_binaries_hook` in the cache directory of your user, to make Dart and Flutter watch for it.
- **The library is built from source although the pubspec has settings for it.**
  If your app is part of a workspace, [move them to the pubspec of the root](#-opt-in).
- **The library is built from source although `prebuilt_binaries_hook.toml` has settings for it.**
  Check the name of the package in `[prebuilt-binaries.<package>]`: settings for packages that do not use this hook are ignored.
- **The build fails on macOS because `larger updated load commands do not fit`.**
  Dart and Flutter change the install name of the library, but it has no space for a longer one.
  The library must be linked again with `-headerpad_max_install_names`, e.g. with `-Wl,-headerpad_max_install_names` as an argument of `clang`, so report this to whoever published it.
- **What did the hook do?** Its log is in `.dart_tool/hooks_runner/<package>/<hash>/stdout.txt`.
  It contains the checksum of every library that was downloaded without verification.
- **The network requires a proxy.** Set the environment variables `HTTP_PROXY`, `HTTPS_PROXY`, and `NO_PROXY`.
- **The release is private.** This is not supported, because Dart does not pass credentials in environment variables on to build hooks.

## Supported Dart versions

The Dart SDKs shipped with the **current** and the **previous minor** stable Flutter release are supported, and both are tested in CI.
Currently, these are **Dart 3.14** (Flutter 3.50) and **Dart 3.13** (Flutter 3.47).
