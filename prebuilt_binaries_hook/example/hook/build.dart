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
