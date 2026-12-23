import 'dart:io';

import 'package:prebuilt_binaries_e2e/prebuilt_binaries_e2e.dart';
import 'package:test/test.dart';

/// Starts a server with the library for this machine for all tests of a file.
PrebuiltServer Function() setUpServer() {
  late PrebuiltServer server;
  setUpAll(() async => server = await PrebuiltServer.start([Target.host]));
  tearDownAll(() => server.stop());
  return () => server;
}

/// Creates an app that is deleted after the current test.
Future<TestApp> createApp({
  Map<String, Object?>? settings,
  bool inWorkspace = false,
}) async {
  final app = await TestApp.create(
    settings: settings,
    inWorkspace: inWorkspace,
  );
  addTearDown(app.delete);
  return app;
}

/// Expects that the app ran and used a library that was downloaded, or built
/// from source if not [prebuilt].
void expectRan(ProcessResult result, {required bool prebuilt}) {
  expect(result.exitCode, 0, reason: '${result.stderr}');
  expect(
    result.stdout,
    allOf(contains('prebuilt: $prebuilt'), contains('sum: 3')),
  );
}

/// Expects that the build failed with an error that contains [message].
void expectFailed(ProcessResult result, String message) {
  expect(result.exitCode, isNot(0));
  expect('${result.stdout}${result.stderr}', contains(message));
  expect(result.stdout, isNot(contains('sum: 3')));
}
