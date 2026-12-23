import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:prebuilt_binaries_e2e/src/target.dart';

/// Serves prebuilt binaries of the example package like GitHub serves the
/// assets of a release: through a redirect to another URL.
class PrebuiltServer {
  final HttpServer _server;
  final Map<String, List<int>> _libraries;

  /// The target triples of the libraries that were downloaded, in order.
  final List<String> downloads = [];

  PrebuiltServer._(this._server, this._libraries) {
    _server.listen(_handle);
  }

  /// Builds the libraries for [targets] and starts a server on the loopback
  /// interface.
  static Future<PrebuiltServer> start(Iterable<Target> targets) async {
    // Concurrently, because finding the NDK takes a while if several versions
    // are installed.
    final libraries = await Future.wait([
      for (final target in targets) target.buildLibrary(),
    ]);
    return PrebuiltServer._(
      await HttpServer.bind(InternetAddress.loopbackIPv4, 0),
      Map.fromIterables(targets.map((target) => target.triple), libraries),
    );
  }

  /// The URL template that apps configure to download the libraries.
  String get url =>
      'http://127.0.0.1:${_server.port}'
      '/releases/download/v{version}/native_add-{target}.bin';

  /// Returns the SHA-256 checksum of the library for [target].
  String checksum(Target target) =>
      '${sha256.convert(_libraries[target.triple]!)}';

  /// Stops the server.
  Future<void> stop() => _server.close(force: true);

  /// Redirects requests for release assets and serves the libraries.
  Future<void> _handle(HttpRequest request) async {
    final path = request.uri.path;
    final response = request.response;
    final asset = RegExp(r'^/releases/download/v1\.0\.0/native_add-(.+)\.bin$')
        .firstMatch(path);
    if (asset != null && _libraries.containsKey(asset[1])) {
      await response.redirect(
        request.requestedUri.resolve('/storage/${asset[1]}'),
      );
      return;
    }
    final triple = path.replaceFirst('/storage/', '');
    final library = _libraries[triple];
    if (library == null) {
      response.statusCode = HttpStatus.notFound;
    } else {
      downloads.add(triple);
      response.add(library);
    }
    await response.close();
  }
}
