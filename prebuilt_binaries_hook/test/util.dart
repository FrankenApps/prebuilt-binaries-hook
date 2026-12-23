import 'dart:io';

import 'package:hooks/hooks.dart';
import 'package:test/test.dart';

/// Matches a function that throws an error of type [T] with a matching
/// [message].
Matcher throwsHookError<T extends HookError>(Object message) =>
    throwsA(isA<T>().having((error) => error.message, 'message', message));

/// Creates a directory that is deleted after the current test.
Directory createTempDirectory() {
  // Resolved because of the /var symlink on macOS and short names on Windows.
  final directory = Directory(
    Directory.systemTemp
        .createTempSync('prebuilt_binaries_hook_test')
        .resolveSymbolicLinksSync(),
  );
  addTearDown(() => directory.deleteSync(recursive: true));
  return directory;
}

/// Starts an HTTP server on the loopback interface that answers requests with
/// [handler] and is stopped after the current test. Returns its URL.
Future<Uri> startServer(
  Future<void> Function(HttpRequest request) handler,
) async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  addTearDown(() => server.close(force: true));
  server.listen(handler);
  return Uri(scheme: 'http', host: '127.0.0.1', port: server.port);
}
