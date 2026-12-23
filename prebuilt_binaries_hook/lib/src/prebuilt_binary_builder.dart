import 'dart:convert';
import 'dart:io';

import 'package:code_assets/code_assets.dart';
import 'package:crypto/crypto.dart' as crypto;
import 'package:hooks/hooks.dart';
import 'package:logging/logging.dart';
import 'package:prebuilt_binaries_hook/src/app_settings.dart';
import 'package:prebuilt_binaries_hook/src/download.dart';
import 'package:prebuilt_binaries_hook/src/settings.dart';
import 'package:prebuilt_binaries_hook/src/target.dart';
import 'package:prebuilt_binaries_hook/src/url_template.dart';
import 'package:yaml/yaml.dart';

/// Downloads a prebuilt native library and adds it as a code asset.
///
/// Use [tryRun] in the build hook of a package that can also be built from
/// source, so that apps decide whether they want the prebuilt library:
///
/// ```dart
/// void main(List<String> args) async {
///   await build(args, (input, output) async {
///     const prebuilt = PrebuiltBinaryBuilder(assetName: 'src/ffi.g.dart');
///     if (await prebuilt.tryRun(input: input, output: output)) {
///       return;
///     }
///     // Build from source.
///   });
/// }
/// ```
///
/// Apps opt in, and override [url] and [sha256], under
/// `hooks.user_defines.<package>.prebuilt_binaries` in their pubspec or in the
/// table `[prebuilt-binaries.<package>]` of a `prebuilt_binaries_hook.toml`
/// next to it.
final class PrebuiltBinaryBuilder implements Builder {
  /// The name of the code asset, usually the path below `lib/` of the Dart file
  /// with the `@Native` bindings.
  final String assetName;

  /// The name of the library without a prefix or extension, e.g. `foo` for
  /// `libfoo.so`. Defaults to the package name.
  final String? libraryName;

  /// The default template of the download URL, for apps that opt in without
  /// specifying one.
  ///
  /// Supports the placeholders `{version}`, `{target}`, `{os}`, `{arch}` and
  /// `{lib-name}`.
  final String? url;

  /// The SHA-256 checksums, by target triple, of the binaries at [url].
  ///
  /// They do not apply if the app specifies another URL.
  final Map<String, String>? sha256;

  /// Creates a builder that adds the library as the code asset [assetName].
  const PrebuiltBinaryBuilder({
    required this.assetName,
    this.libraryName,
    this.url,
    this.sha256,
  });

  /// Adds the prebuilt library if the app opted in, else returns `false`, in
  /// which case the hook should build the library from source.
  ///
  /// Once an app opted in, there is no silent fallback: a [HookError] fails the
  /// build if the settings are invalid, the download fails, or the checksum
  /// does not match. Logs to the standard output of the hook if there is no
  /// [logger].
  Future<bool> tryRun({
    required BuildInput input,
    required BuildOutputBuilder output,
    Logger? logger,
  }) async {
    if (!input.config.buildCodeAssets) {
      return false;
    }
    logger ??= _createLogger();
    final app = _readAppSettings(input, output);
    if (app == null || app.enabled == false) {
      logger.info('No prebuilt binary is enabled for ${input.packageName}.');
      return false;
    }
    await _addPrebuiltBinary(app, input, output, logger);
    return true;
  }

  /// Adds the prebuilt library whether or not the app opted in, for packages
  /// that cannot be built from source.
  ///
  /// Fails the build like [tryRun], and also if the app disabled prebuilt
  /// binaries for the package.
  @override
  Future<void> run({
    required BuildInput input,
    required BuildOutputBuilder output,
    Logger? logger,
  }) async {
    if (!input.config.buildCodeAssets) {
      return;
    }
    final app = _readAppSettings(input, output);
    if (app?.enabled == false) {
      throw BuildError(
        message:
            'Prebuilt binaries are disabled for ${input.packageName}, but it '
            'cannot be built from source.',
      );
    }
    await _addPrebuiltBinary(app, input, output, logger ?? _createLogger());
  }

  /// Reads the settings of the app and declares the files they came from.
  PrebuiltBinarySettings? _readAppSettings(
    BuildInput input,
    BuildOutputBuilder output,
  ) {
    final (:settings, :dependencies) = readAppSettings(input);
    output.dependencies.addAll(dependencies);
    return settings;
  }

  /// Downloads the library for the target of [input] and adds it to [output].
  Future<void> _addPrebuiltBinary(
    PrebuiltBinarySettings? app,
    BuildInput input,
    BuildOutputBuilder output,
    Logger logger,
  ) async {
    final settings = PrebuiltBinarySettings(
      url: url,
      sha256: switch (sha256) {
        null => null,
        final checksums => Checksums.parse(
          checksums,
          source: 'PrebuiltBinaryBuilder',
        ),
      },
    ).overriddenBy(app ?? const PrebuiltBinarySettings());
    final urlTemplate = settings.url;
    if (urlTemplate == null) {
      throw BuildError(
        message:
            'No url is configured for the prebuilt binary of '
            '${input.packageName}, and the package has no default.',
      );
    }

    final code = input.config.code;
    final linkMode = code.preferredLinkMode;
    final fileName = code.targetOS.libraryFileName(
      libraryName ?? input.packageName,
      linkMode,
    );
    final pubspec = input.packageRoot.resolve('pubspec.yaml');
    final downloadUrl = resolveUrlTemplate(urlTemplate, {
      'version': () => _readVersion(File.fromUri(pubspec)),
      'target': () => code.targetTriple,
      'os': () => code.osName,
      'arch': () => code.targetArchitecture.name,
      'lib-name': () => fileName,
    });
    output.dependencies.add(pubspec);

    // Shortened because of the path length limit on Windows.
    final cacheKey = '${crypto.sha256.convert(utf8.encode('$downloadUrl'))}'
        .substring(0, 16);
    final file = File.fromUri(
      input.outputDirectoryShared.resolve(
        'prebuilt_binaries/$cacheKey/$fileName',
      ),
    );
    await downloadCached(
      downloadUrl,
      file,
      checksums: settings.sha256?.forTarget(code.targetTriple),
      logger: logger,
    );
    output.assets.code.add(
      CodeAsset(
        package: input.packageName,
        name: assetName,
        linkMode: linkMode,
        file: file.uri,
      ),
    );
  }

  /// Reads the version of the package from its [pubspec].
  static String _readVersion(File pubspec) {
    final version = switch (loadYaml(pubspec.readAsStringSync())) {
      {'version': final Object version} => version,
      _ => throw BuildError(
        message: '{version} is used, but ${pubspec.path} has no version.',
      ),
    };
    return '$version';
  }

  /// Creates a logger that prints to the standard output, which the hooks
  /// runner stores in `stdout.txt` next to the output of the hook.
  static Logger _createLogger() =>
      Logger.detached('prebuilt_binaries_hook')
        ..onRecord.listen((record) => print(record.message));
}
