import 'package:hooks/hooks.dart';
import 'package:prebuilt_binaries_hook/src/settings.dart';
import 'package:test/test.dart';

import 'util.dart';

void main() {
  final a = 'a' * 64;
  final b = 'b' * 64;

  /// Parses [value] as the settings of a source called `test`.
  PrebuiltBinarySettings parse(Object? value) =>
      PrebuiltBinarySettings.parse(value, source: 'test');

  group('PrebuiltBinarySettings.parse', () {
    test('Should parse all settings', () {
      final settings = parse({'enabled': true, 'url': 'u', 'sha256': a});

      expect(settings.enabled, isTrue);
      expect(settings.url, 'u');
      expect(settings.sha256!.forTarget('any'), {a});
    });

    test('Should accept an empty map', () {
      final settings = parse(<String, Object?>{});

      expect(settings.enabled, isNull);
      expect(settings.url, isNull);
      expect(settings.sha256, isNull);
    });

    test('Should accept enabled as a string', () {
      expect(parse({'enabled': 'false'}).enabled, isFalse);
      expect(parse({'enabled': 'true'}).enabled, isTrue);
    });

    test('Should reject misspelled settings', () {
      expect(
        () => parse({'url': 'u', 'sha265': a}),
        throwsHookError<BuildError>(contains('unknown settings: sha265')),
      );
    });

    test('Should reject values of the wrong type', () {
      for (final value in [
        'https://example.com',
        {'enabled': 1},
        {'url': 1},
        {'sha256': 'abc'},
        {'sha256': <String>[]},
        {
          'sha256': {'x86_64-apple-darwin': 1},
        },
      ]) {
        expect(
          () => parse(value),
          throwsHookError<BuildError>(startsWith('test')),
          reason: '$value',
        );
      }
    });
  });

  group('PrebuiltBinarySettings.overriddenBy', () {
    test('Should replace only the settings that are specified', () {
      final merged = parse({'enabled': false, 'url': 'u', 'sha256': a})
          .overriddenBy(parse({'enabled': true}));

      expect(merged.enabled, isTrue);
      expect(merged.url, 'u');
      expect(merged.sha256!.forTarget('any'), {a});
    });

    test('Should replace the checksums of the same URL', () {
      final merged = parse({'url': 'u', 'sha256': a})
          .overriddenBy(parse({'sha256': b}));

      expect(merged.url, 'u');
      expect(merged.sha256!.forTarget('any'), {b});
    });

    test('Should drop the checksums of a replaced URL', () {
      final merged = parse({'url': 'u', 'sha256': a})
          .overriddenBy(parse({'url': 'v'}));

      expect(merged.url, 'v');
      expect(merged.sha256, isNull);
    });
  });

  group('Checksums', () {
    test('Should accept the digest format of GitHub and uppercase digits', () {
      final checksums = Checksums.parse([
        'sha256:$a',
        b.toUpperCase(),
      ], source: 'test');

      expect(checksums.forTarget('any'), {a, b});
    });

    test('Should return the checksums of the requested target', () {
      final checksums = Checksums.parse({
        'x86_64-apple-darwin': a,
        'aarch64-apple-darwin': [b],
      }, source: 'test');

      expect(checksums.forTarget('x86_64-apple-darwin'), {a});
      expect(checksums.forTarget('aarch64-apple-darwin'), {b});
    });

    test('Should fail for a target without a checksum', () {
      final checksums = Checksums.parse({
        'x86_64-apple-darwin': a,
      }, source: 'test');

      expect(
        () => checksums.forTarget('aarch64-apple-darwin'),
        throwsHookError<BuildError>(contains('aarch64-apple-darwin')),
      );
    });
  });
}
