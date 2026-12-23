import 'package:hooks/hooks.dart';
import 'package:prebuilt_binaries_hook/src/url_template.dart';
import 'package:test/test.dart';

import 'util.dart';

void main() {
  test('Should replace all placeholders', () {
    expect(
      resolveUrlTemplate('https://example.com/v{version}/{target}-{version}', {
        'version': () => '1.2.3+4',
        'target': () => 'aarch64-apple-darwin',
      }),
      Uri.parse('https://example.com/v1.2.3+4/aarch64-apple-darwin-1.2.3+4'),
    );
  });

  test('Should not evaluate unused placeholders', () {
    expect(
      resolveUrlTemplate('https://example.com/lib', {
        'version': () => fail('must not be evaluated'),
      }),
      Uri.parse('https://example.com/lib'),
    );
  });

  test('Should reject unknown placeholders and name the supported ones', () {
    expect(
      () => resolveUrlTemplate('https://example.com/{typo}', {
        'version': () => '1.2.3',
      }),
      throwsHookError<BuildError>(
        allOf(contains('{typo}'), contains('{version}')),
      ),
    );
  });

  test('Should reject anything but http(s) URLs', () {
    for (final url in ['file:///etc/passwd', 'example.com/lib', 'https://']) {
      expect(
        () => resolveUrlTemplate(url, const {}),
        throwsHookError<BuildError>(contains('not a valid http(s) URL')),
        reason: url,
      );
    }
  });
}
