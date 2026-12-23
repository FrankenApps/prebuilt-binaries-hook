import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:hooks/hooks.dart';
import 'package:logging/logging.dart';
import 'package:path/path.dart' as p;
import 'package:prebuilt_binaries_hook/src/download.dart';
import 'package:test/test.dart';

import 'util.dart';

void main() {
  const content = [1, 2, 3, 4];
  final checksum = '${sha256.convert(content)}';
  final otherChecksum = 'a' * 64;

  late Uri server;
  late File destination;
  late List<String> requests;
  late List<LogRecord> logs;

  setUp(() async {
    destination = File(p.join(createTempDirectory().path, 'nested', 'lib.so'));
    requests = [];
    logs = [];
    server = await startServer((request) async {
      requests.add(request.uri.path);
      final response = request.response;
      switch (request.uri.path) {
        case '/lib':
          response.add(content);
        case '/redirect':
          await response.redirect(request.requestedUri.resolve('/lib'));
          return;
        case '/interrupted':
          final socket = await response.detachSocket(writeHeaders: false);
          socket.write('HTTP/1.1 200 OK\r\ncontent-length: 100\r\n\r\nabc');
          await socket.flush();
          socket.destroy();
          return;
        default:
          response.statusCode = HttpStatus.notFound;
      }
      await response.close();
    });
  });

  /// Downloads [path] from the server, collecting the logs.
  Future<void> download(String path, {Set<String>? checksums}) {
    final logger = Logger.detached('test')..onRecord.listen(logs.add);
    return downloadCached(
      server.resolve(path),
      destination,
      checksums: checksums,
      logger: logger,
    );
  }

  /// Expects that neither the file nor a part of it exists.
  void expectNothingLeftBehind() {
    expect(destination.parent.listSync(), isEmpty);
  }

  test('Should follow redirects', () async {
    await download('/redirect', checksums: {checksum});

    expect(destination.readAsBytesSync(), content);
    expect(requests, ['/redirect', '/lib']);
  });

  test('Should log the checksum of a file that is not verified', () async {
    await download('/lib');

    expect(
      logs.where((record) => record.level == Level.WARNING).single.message,
      contains(checksum),
    );
  });

  test('Should download only once', () async {
    await download('/lib');
    await download('/lib', checksums: {checksum});

    expect(requests, ['/lib']);
  });

  test('Should replace a cached file that does not match', () async {
    destination.parent.createSync(recursive: true);
    destination.writeAsBytesSync([0]);

    await download('/lib', checksums: {checksum});

    expect(destination.readAsBytesSync(), content);
  });

  test('Should accept any of several checksums', () async {
    await download('/lib', checksums: {otherChecksum, checksum});

    expect(destination.existsSync(), isTrue);
  });

  test('Should discard a file with the wrong checksum', () async {
    await expectLater(
      download('/lib', checksums: {otherChecksum}),
      throwsHookError<BuildError>(
        allOf(contains(checksum), contains(otherChecksum)),
      ),
    );
    expectNothingLeftBehind();
  });

  test('Should fail if the file does not exist', () async {
    await expectLater(
      download('/missing'),
      throwsHookError<InfraError>(contains('HTTP status 404')),
    );
    expectNothingLeftBehind();
  });

  test('Should discard an interrupted download', () async {
    await expectLater(
      download('/interrupted'),
      throwsHookError<InfraError>(contains('/interrupted')),
    );
    expectNothingLeftBehind();
  });

  test('Should fail if the server is unreachable', () async {
    final unused = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    server = server.replace(port: unused.port);
    await unused.close();

    await expectLater(
      download('/lib'),
      throwsHookError<InfraError>(contains('/lib')),
    );
  });
}
