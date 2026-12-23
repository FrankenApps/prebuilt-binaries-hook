import 'dart:io';
import 'dart:isolate';

import 'package:code_assets/code_assets.dart';
import 'package:hooks/hooks.dart';
import 'package:logging/logging.dart';
import 'package:native_toolchain_c/native_toolchain_c.dart';

/// The directory of the example package `native_add`.
final Uri examplePackage = Isolate.resolvePackageUriSync(
  Uri.parse('package:prebuilt_binaries_e2e/prebuilt_binaries_e2e.dart'),
)!.resolve('../../../../prebuilt_binaries_hook/example/');

/// A target to build a prebuilt binary for.
///
/// The triples are spelled out instead of taken from `prebuilt_binaries_hook`,
/// so that the tests notice if it uses other ones.
enum Target {
  androidArm('armv7-linux-androideabi', OS.android, Architecture.arm),
  androidArm64('aarch64-linux-android', OS.android, Architecture.arm64),
  androidX64('x86_64-linux-android', OS.android, Architecture.x64),
  iOSSimulatorArm64('aarch64-apple-ios-sim', OS.iOS, Architecture.arm64),
  iOSSimulatorX64('x86_64-apple-ios', OS.iOS, Architecture.x64),
  linuxArm64('aarch64-unknown-linux-gnu', OS.linux, Architecture.arm64),
  linuxX64('x86_64-unknown-linux-gnu', OS.linux, Architecture.x64),
  macOSArm64('aarch64-apple-darwin', OS.macOS, Architecture.arm64),
  macOSX64('x86_64-apple-darwin', OS.macOS, Architecture.x64),
  windowsArm64('aarch64-pc-windows-msvc', OS.windows, Architecture.arm64),
  windowsX64('x86_64-pc-windows-msvc', OS.windows, Architecture.x64);

  /// The target triple in the name of the release asset.
  final String triple;

  /// The operating system.
  final OS os;

  /// The processor architecture.
  final Architecture architecture;

  const Target(this.triple, this.os, this.architecture);

  /// The target of the machine that runs the tests.
  static Target get host => values.singleWhere(
    (target) =>
        target.os == OS.current && target.architecture == Architecture.current,
  );

  /// Compiles the C library of the example for this target, marked as prebuilt,
  /// and returns its content.
  Future<List<int>> buildLibrary() async {
    final directory = await Directory.systemTemp.createTemp('native_add');
    try {
      final input =
          (BuildInputBuilder()
                ..setupShared(
                  packageRoot: examplePackage,
                  packageName: 'native_add',
                  outputFile: directory.uri.resolve('output.json'),
                  outputDirectoryShared: directory.uri,
                )
                ..setupBuildInput()
                ..config.setupBuild(linkingEnabled: false)
                ..addExtension(_codeAssets))
              .build();
      final output = BuildOutputBuilder();
      await CBuilder.library(
        name: 'native_add',
        assetName: 'native_add.dart',
        sources: ['src/native_add.c'],
        defines: {'PREBUILT': '1'},
      ).run(
        input: input,
        output: output,
        logger: Logger.detached('native_add'),
      );
      final library = BuildOutput(output.json).assets.code.single;
      return await File.fromUri(library.file!).readAsBytes();
    } finally {
      await directory.delete(recursive: true);
    }
  }

  /// The configuration of a build of a dynamic library for this target.
  CodeAssetExtension get _codeAssets => CodeAssetExtension(
    targetArchitecture: architecture,
    targetOS: os,
    linkModePreference: LinkModePreference.dynamic,
    android: os == OS.android ? AndroidCodeConfig(targetNdkApi: 24) : null,
    iOS: os == OS.iOS
        ? IOSCodeConfig(
            targetSdk: IOSSdk.iPhoneSimulator,
            deploymentVersion: AppleVersion(13),
          )
        : null,
    macOS: os == OS.macOS
        ? MacOSCodeConfig(deploymentVersion: AppleVersion(13))
        : null,
  );
}
