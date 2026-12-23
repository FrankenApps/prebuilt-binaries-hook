import 'dart:async';
import 'dart:io';

import 'package:crypto/crypto.dart' as crypto;
import 'package:hooks/hooks.dart';
import 'package:logging/logging.dart';
import 'package:meta/meta.dart';

/// How long to wait for a connection and between two chunks of a response.
const _timeout = Duration(seconds: 60);

/// Downloads [url] to [destination], unless it is already there.
///
/// If [checksums] is given, the file must match one of them. A cached file that
/// does not is downloaded again. [destination] only ever appears completely
/// written and verified.
///
/// Throws an [InfraError] if the download fails, and a [BuildError] if the
/// downloaded file does not match.
@internal
Future<void> downloadCached(
  Uri url,
  File destination, {
  required Set<String>? checksums,
  required Logger logger,
}) async {
  if (destination.existsSync()) {
    if (checksums == null || checksums.contains(await _sha256Of(destination))) {
      logger.info('Reusing ${destination.path}, downloaded from $url.');
      return;
    }
    logger.info('The checksum of ${destination.path} does not match anymore.');
  }

  // Hooks for several targets can run concurrently, also in other processes.
  final partial = File('${destination.path}.$pid.part');
  try {
    logger.info('Downloading $url to ${destination.path}.');
    await destination.parent.create(recursive: true);
    await _download(url, partial);
    final checksum = await _sha256Of(partial);
    if (checksums == null) {
      logger.warning('Not verified: $url has the SHA-256 checksum $checksum.');
    } else if (!checksums.contains(checksum)) {
      throw BuildError(
        message:
            'The prebuilt binary $url has the SHA-256 checksum $checksum, '
            'but expected was: ${checksums.join(' or ')}. It may have been '
            'tampered with. Only update sha256 if you trust the file.',
      );
    }
    await partial.rename(destination.path);
  } finally {
    if (partial.existsSync()) {
      partial.deleteSync();
    }
  }
}

/// Writes the response of a GET request to [url] into [file], following
/// redirects.
Future<void> _download(Uri url, File file) async {
  // Uses the proxy in HTTP_PROXY, HTTPS_PROXY and NO_PROXY, which the hooks
  // runner passes on.
  final client = HttpClient()..connectionTimeout = _timeout;
  try {
    final request = await client.getUrl(url);
    final response = await request.close().timeout(_timeout);
    if (response.statusCode != HttpStatus.ok) {
      throw InfraError(
        message:
            'Failed to download the prebuilt binary $url: the server responded '
            'with HTTP status ${response.statusCode}. Check the configured URL '
            'and that a binary was published for this version and target.',
      );
    }
    final sink = file.openWrite();
    try {
      await sink.addStream(response.timeout(_timeout));
    } finally {
      // Windows cannot delete the partial file while it is open.
      await sink.close();
    }
  } on Exception catch (error, stackTrace) {
    throw InfraError(
      message: 'Failed to download the prebuilt binary $url: $error',
      wrappedException: error,
      wrappedTrace: stackTrace,
    );
  } finally {
    client.close(force: true);
  }
}

/// Returns the SHA-256 checksum of [file] in lowercase hex digits.
Future<String> _sha256Of(File file) async =>
    '${await crypto.sha256.bind(file.openRead()).first}';
