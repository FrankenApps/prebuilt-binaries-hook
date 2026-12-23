# Example

`native_add` is a package with a C library. It builds the library from source, unless the app opts in to download it.

## The build hook

`hook/build.dart` tries the download first:

```dart
import 'package:hooks/hooks.dart';
import 'package:native_toolchain_c/native_toolchain_c.dart';
import 'package:prebuilt_binaries_hook/prebuilt_binaries_hook.dart';

/// Downloads the library if the app opted in, and else builds it from source.
void main(List<String> args) async {
  await build(args, (input, output) async {
    const prebuilt = PrebuiltBinaryBuilder(assetName: 'native_add.dart');
    if (await prebuilt.tryRun(input: input, output: output)) {
      return;
    }
    await CBuilder.library(
      name: 'native_add',
      assetName: 'native_add.dart',
      sources: ['src/native_add.c'],
    ).run(input: input, output: output, logger: null);
  });
}
```

## Opting in

An app that depends on `native_add` enables the download in its `pubspec.yaml`:

```yaml
hooks:
  user_defines:
    native_add:
      prebuilt_binaries:
        url: https://github.com/<owner>/<repo>/releases/download/v{version}/native_add-{target}.bin
        sha256:
          aarch64-apple-darwin: <64 hex digits>
          x86_64-unknown-linux-gnu: <64 hex digits>
```

## Running it

With a C compiler installed, run this in the directory of the example:

```shell
dart run
```

It prints whether the library was downloaded or built from source:

```
1 + 2 = 3
The library was built from source.
```
