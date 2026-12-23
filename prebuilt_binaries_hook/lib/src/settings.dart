import 'package:hooks/hooks.dart';
import 'package:meta/meta.dart';

/// The settings of one package, read from a single source or merged from
/// several ones.
@internal
final class PrebuiltBinarySettings {
  /// Whether to download the binary; `null` if the source does not say so.
  final bool? enabled;

  /// The template of the download URL.
  final String? url;

  /// The checksums the binary is verified against.
  final Checksums? sha256;

  /// Creates settings from values that are already validated.
  const PrebuiltBinarySettings({this.enabled, this.url, this.sha256});

  /// Parses the settings [value] found at [source], a description of the
  /// location for error messages.
  ///
  /// Throws a [BuildError] for unknown settings and values of the wrong type.
  factory PrebuiltBinarySettings.parse(
    Object? value, {
    required String source,
  }) {
    if (value is! Map) {
      throw BuildError(
        message: '$source must be a map of settings, but was: $value',
      );
    }
    // A misspelled `sha256` must not silently disable the verification.
    const known = {'enabled', 'url', 'sha256'};
    final unknown = value.keys.where((key) => !known.contains(key));
    if (unknown.isNotEmpty) {
      throw BuildError(
        message:
            '$source has unknown settings: ${unknown.join(', ')}. '
            'Supported are: ${known.join(', ')}.',
      );
    }
    final url = value['url'];
    if (url is! String?) {
      throw BuildError(message: '$source: url must be a string, but was: $url');
    }
    final sha256 = value['sha256'];
    return PrebuiltBinarySettings(
      enabled: _parseEnabled(value['enabled'], source: source),
      url: url,
      sha256: sha256 == null ? null : Checksums.parse(sha256, source: source),
    );
  }

  /// Returns these settings with those that [other] specifies replaced.
  ///
  /// Checksums belong to the binaries of a URL, so if [other] has a URL, its
  /// checksums are used even if it has none.
  PrebuiltBinarySettings overriddenBy(PrebuiltBinarySettings other) =>
      PrebuiltBinarySettings(
        enabled: other.enabled ?? enabled,
        url: other.url ?? url,
        sha256: other.url == null ? other.sha256 ?? sha256 : other.sha256,
      );

  /// Parses the `enabled` setting, also accepting `'true'` and `'false'`.
  static bool? _parseEnabled(Object? value, {required String source}) =>
      switch (value) {
        null => null,
        true || 'true' => true,
        false || 'false' => false,
        _ => throw BuildError(
          message: '$source: enabled must be true or false, but was: $value',
        ),
      };
}

/// The accepted SHA-256 checksums, for all targets together or per target.
@internal
final class Checksums {
  final Set<String>? _anyTarget;
  final Map<String, Set<String>> _byTarget;

  Checksums._anyTarget(this._anyTarget) : _byTarget = const {};

  Checksums._byTarget(this._byTarget) : _anyTarget = null;

  /// Parses a checksum, a list of checksums, or a map of either by target
  /// triple.
  ///
  /// Throws a [BuildError] if [value], found at [source], has another form.
  factory Checksums.parse(Object value, {required String source}) =>
      value is Map
      ? Checksums._byTarget({
          for (final MapEntry(:key, :value) in value.entries)
            '$key': _parseChecksums(value, source: '$source: sha256.$key'),
        })
      : Checksums._anyTarget(_parseChecksums(value, source: '$source: sha256'));

  /// Returns the checksums accepted for the target triple [target].
  ///
  /// Throws a [BuildError] if checksums are listed per target, but not for
  /// [target].
  Set<String> forTarget(String target) =>
      _anyTarget ??
      _byTarget[target] ??
      (throw BuildError(
        message:
            'No sha256 checksum is configured for the target $target, only '
            'for: ${_byTarget.keys.join(', ')}.',
      ));

  static final _checksumPattern = RegExp(r'^[0-9a-f]{64}$');

  /// Parses a checksum or a non-empty list of them into lowercase hex digits.
  static Set<String> _parseChecksums(Object? value, {required String source}) {
    final values = value is List ? value : [value];
    if (values.isEmpty) {
      throw BuildError(message: '$source must not be empty.');
    }
    return {
      for (final value in values)
        // GitHub displays the digests of release assets with this prefix.
        switch ('$value'.toLowerCase().replaceFirst('sha256:', '')) {
          final checksum when _checksumPattern.hasMatch(checksum) => checksum,
          _ => throw BuildError(
            message:
                '$source must be a SHA-256 checksum of 64 hex digits, '
                'but was: $value',
          ),
        },
    };
  }
}
