import 'package:code_assets/code_assets.dart';
import 'package:hooks/hooks.dart';
import 'package:meta/meta.dart';

/// Names the target of a build the way release assets are usually named.
@internal
extension TargetNames on CodeConfig {
  /// The target triple as used by Rust and, mostly, by LLVM and Zig.
  ///
  /// Throws a [BuildError] for targets without a known triple.
  String get targetTriple => switch ((targetOS, targetArchitecture)) {
    (OS.android, Architecture.arm) => 'armv7-linux-androideabi',
    (OS.android, Architecture.arm64) => 'aarch64-linux-android',
    (OS.android, Architecture.ia32) => 'i686-linux-android',
    (OS.android, Architecture.riscv64) => 'riscv64-linux-android',
    (OS.android, Architecture.x64) => 'x86_64-linux-android',
    (OS.iOS, Architecture.arm64) =>
      _isIOSSimulator ? 'aarch64-apple-ios-sim' : 'aarch64-apple-ios',
    // Only simulators run on x64, so the triple does not mention it.
    (OS.iOS, Architecture.x64) => 'x86_64-apple-ios',
    (OS.linux, Architecture.arm) => 'armv7-unknown-linux-gnueabihf',
    (OS.linux, Architecture.arm64) => 'aarch64-unknown-linux-gnu',
    (OS.linux, Architecture.ia32) => 'i686-unknown-linux-gnu',
    (OS.linux, Architecture.riscv64) => 'riscv64gc-unknown-linux-gnu',
    (OS.linux, Architecture.x64) => 'x86_64-unknown-linux-gnu',
    (OS.macOS, Architecture.arm64) => 'aarch64-apple-darwin',
    (OS.macOS, Architecture.x64) => 'x86_64-apple-darwin',
    (OS.windows, Architecture.arm64) => 'aarch64-pc-windows-msvc',
    (OS.windows, Architecture.ia32) => 'i686-pc-windows-msvc',
    (OS.windows, Architecture.x64) => 'x86_64-pc-windows-msvc',
    _ => throw BuildError(
      message:
          'Prebuilt binaries are not supported for '
          '$targetOS on $targetArchitecture.',
    ),
  };

  /// The name of the operating system, which tells iOS simulators from devices.
  String get osName => _isIOSSimulator ? 'ios-simulator' : targetOS.name;

  /// Whether the build is for an iOS simulator.
  bool get _isIOSSimulator =>
      targetOS == OS.iOS && iOS.targetSdk == IOSSdk.iPhoneSimulator;

  /// The link mode that the SDK asks for.
  LinkMode get preferredLinkMode => switch (linkModePreference) {
    LinkModePreference.static ||
    LinkModePreference.preferStatic => StaticLinking(),
    _ => DynamicLoadingBundled(),
  };
}
