import 'dart:io';

import 'package:prebuilt_binaries_e2e/prebuilt_binaries_e2e.dart';

/// Builds the prebuilt binaries for a mobile platform, prints the URL template
/// to download them with, and serves them until the process is stopped.
void main(List<String> arguments) async {
  final targets = switch (arguments) {
    ['android'] => [Target.androidArm, Target.androidArm64, Target.androidX64],
    // Simulator builds can contain both architectures.
    ['ios'] => [Target.iOSSimulatorArm64, Target.iOSSimulatorX64],
    _ => null,
  };
  if (targets == null) {
    stderr.writeln('Usage: dart tool/serve_prebuilt.dart android|ios');
    exitCode = 64;
    return;
  }
  final server = await PrebuiltServer.start(targets);
  print(server.url);
}
