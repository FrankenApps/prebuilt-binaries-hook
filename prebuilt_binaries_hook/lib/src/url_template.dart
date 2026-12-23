import 'package:hooks/hooks.dart';
import 'package:meta/meta.dart';

/// Replaces each `{placeholder}` of [template] with its value from
/// [placeholders], which are only evaluated if they are used.
///
/// Throws a [BuildError] for unknown placeholders and if the result is not an
/// HTTP(S) URL.
@internal
Uri resolveUrlTemplate(
  String template,
  Map<String, String Function()> placeholders,
) {
  final resolved = template.replaceAllMapped(RegExp(r'\{([^{}]*)\}'), (match) {
    final value = placeholders[match[1]];
    if (value == null) {
      throw BuildError(
        message:
            'Unknown placeholder ${match[0]} in the URL $template. Supported '
            'are: ${placeholders.keys.map((name) => '{$name}').join(', ')}.',
      );
    }
    return value();
  });
  final url = Uri.tryParse(resolved);
  if (url == null ||
      !(url.isScheme('https') || url.isScheme('http')) ||
      url.host.isEmpty) {
    throw BuildError(
      message:
          'The URL $template of the prebuilt binary resolves to $resolved, '
          'which is not a valid http(s) URL.',
    );
  }
  return url;
}
