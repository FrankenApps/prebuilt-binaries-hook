import 'dart:convert';
import 'dart:io';

import 'package:code_assets/code_assets.dart';
import 'package:crypto/crypto.dart' as crypto;
import 'package:hooks/hooks.dart';
import 'package:path/path.dart' as p;
import 'package:prebuilt_binaries_hook/prebuilt_binaries_hook.dart';
import 'package:prebuilt_binaries_hook/src/app_settings.dart';
import 'package:test/test.dart';

import 'util.dart';

void main() {
  late Directory app;
  late Directory package;
  late BuildOutputBuilder output;

  /// The server, which responds with the requested path.
  late Uri server;

  setUp(() async {
    app = createTempDirectory();
    package = createTempDirectory();
    File(
      p.join(package.path, 'pubspec.yaml'),
    ).writeAsStringSync('name: foo\nversion: 1.2.3 # The current version.\n');
    output = BuildOutputBuilder();
    server = await startServer((request) async {
      request.response.write(request.uri.path);
      await request.response.close();
    });
  });

  /// Returns the input of the build hook of the package `foo` in [app], whose
  /// pubspec has the user-define `prebuilt_binaries` with the value [define].
  BuildInput createInput({
    Object? define,
    OS targetOS = OS.linux,
    Architecture architecture = Architecture.x64,
    IOSSdk iOSSdk = IOSSdk.iPhoneOS,
    LinkModePreference linkMode = LinkModePreference.dynamic,
    bool codeAssets = true,
  }) {
    final shared = Directory(
      p.join(app.path, '.dart_tool', 'hooks_runner', 'shared', 'foo'),
    )..createSync(recursive: true);
    final builder = BuildInputBuilder()
      ..setupShared(
        packageRoot: Directory(package.path).uri,
        packageName: 'foo',
        outputFile: shared.uri.resolve('output.json'),
        outputDirectoryShared: shared.uri,
        userDefines: PackageUserDefines(
          workspacePubspec: PackageUserDefinesSource(
            defines: {'prebuilt_binaries': ?define},
            basePath: app.uri,
          ),
        ),
      )
      ..setupBuildInput()
      ..config.setupBuild(linkingEnabled: false);
    if (codeAssets) {
      builder.addExtension(
        CodeAssetExtension(
          targetArchitecture: architecture,
          targetOS: targetOS,
          linkModePreference: linkMode,
          android: targetOS == OS.android
              ? AndroidCodeConfig(targetNdkApi: 24)
              : null,
          iOS: targetOS == OS.iOS
              ? IOSCodeConfig(
                  targetSdk: iOSSdk,
                  deploymentVersion: AppleVersion(13),
                )
              : null,
          macOS: targetOS == OS.macOS
              ? MacOSCodeConfig(deploymentVersion: AppleVersion(13))
              : null,
        ),
      );
    }
    return builder.build();
  }

  /// Writes the configuration file into [app] and returns it.
  File writeConfigFile(String content) =>
      File(p.join(app.path, configFileName))..writeAsStringSync(content);

  /// Makes [app] the root of a pub workspace with the member `packages/bar`,
  /// which depends on the package `foo`.
  void writeWorkspace() {
    final files = {
      'package_graph.json': {
        'roots': ['app', 'bar'],
      },
      'package_config.json': {
        'packages': [
          {'name': 'app', 'rootUri': '../'},
          {'name': 'bar', 'rootUri': '../packages/bar'},
          {'name': 'foo', 'rootUri': '${package.uri}'},
        ],
      },
    };
    for (final MapEntry(:key, :value) in files.entries) {
      File(p.join(app.path, '.dart_tool', key))
        ..createSync(recursive: true)
        ..writeAsStringSync(jsonEncode(value));
    }
  }

  /// Returns the only code asset in [output].
  CodeAsset addedAsset() => BuildOutput(output.json).assets.code.single;

  /// Returns the path that the only added library was downloaded from.
  String downloadedPath() =>
      File.fromUri(addedAsset().file!).readAsStringSync();

  /// Returns the checksum of the library that the server has at [path].
  String checksumOf(String path) =>
      '${crypto.sha256.convert(utf8.encode(path))}';

  group('tryRun', () {
    const builder = PrebuiltBinaryBuilder(assetName: 'foo.dart');

    test('Should do nothing if the app does not opt in', () async {
      final builder = PrebuiltBinaryBuilder(
        assetName: 'foo.dart',
        url: '$server/lib',
      );

      expect(await builder.tryRun(input: createInput(), output: output), false);
      expect(BuildOutput(output.json).assets.code, isEmpty);
    });

    test('Should depend on links to a missing TOML file', () async {
      final expected = p.join(app.path, configFileName);

      // The second run finds the links of the first one, the third one links to
      // another project, as if the project was moved.
      for (var run = 0; run < 3; run++) {
        output = BuildOutputBuilder();
        await builder.tryRun(input: createInput(), output: output);

        final links = [
          for (final uri in BuildOutput(output.json).dependencies)
            Link.fromUri(uri),
        ];
        expect(links.map((link) => link.targetSync()), [expected, expected]);
        expect(
          links.where((link) => !p.split(link.path).contains('.dart_tool')),
          hasLength(1),
          reason: 'Flutter ignores files in .dart_tool',
        );
        if (run == 1) {
          for (final link in links) {
            link
              ..deleteSync()
              ..createSync(p.join(package.path, configFileName));
          }
        }
      }
    });

    test('Should fail for a TOML file in a workspace member', () async {
      writeWorkspace();
      final file = File(p.join(app.path, 'packages', 'bar', configFileName))
        ..createSync(recursive: true);

      // Also if the root has the file, too.
      for (var run = 0; run < 2; run++) {
        await expectLater(
          builder.tryRun(input: createInput(), output: output),
          throwsHookError<BuildError>(
            'The prebuilt_binaries_hook.toml file must be placed at the '
            'workspace root.',
          ),
        );
        writeConfigFile('');
      }

      file.deleteSync();
      expect(await builder.tryRun(input: createInput(), output: output), false);
    });

    test('Should depend on links to missing TOML files of members', () async {
      writeWorkspace();
      final file = writeConfigFile('');

      await builder.tryRun(input: createInput(), output: output);

      final dependencies = BuildOutput(output.json).dependencies;
      expect(dependencies.first, file.uri);
      final expected = p.join(app.path, 'packages', 'bar', configFileName);
      expect(
        dependencies.skip(1).map((uri) => Link.fromUri(uri).targetSync()),
        [expected, expected],
      );
    });

    test('Should delete links of projects that do not exist', () async {
      final input = createInput();
      await builder.tryRun(input: input, output: output);
      final cache = Link.fromUri(BuildOutput(output.json).dependencies.last)
          .parent;
      final stale = Link(p.join(cache.path, 'stale-$pid.toml'))
        ..createSync(p.join(app.path, 'deleted', configFileName));

      await builder.tryRun(input: input, output: output);

      expect(stale.existsSync(), isFalse);
    });

    test('Should do nothing if no code assets are requested', () async {
      final input = createInput(
        define: {'url': '$server/lib'},
        codeAssets: false,
      );

      expect(await builder.tryRun(input: input, output: output), false);
    });

    test('Should add the library configured in the pubspec', () async {
      final input = createInput(define: {'url': '$server/v{version}/{target}'});

      expect(await builder.tryRun(input: input, output: output), true);
      expect(addedAsset().id, 'package:foo/foo.dart');
      expect(addedAsset().linkMode, DynamicLoadingBundled());
      expect(p.basename(addedAsset().file!.toFilePath()), 'libfoo.so');
      expect(downloadedPath(), '/v1.2.3/x86_64-unknown-linux-gnu');
      expect(
        BuildOutput(output.json).dependencies,
        contains(package.uri.resolve('pubspec.yaml')),
      );
    });

    test('Should add the library configured in the TOML file', () async {
      final file = writeConfigFile('''
[prebuilt-binaries.foo]
url = "$server/{lib-name}"
sha256 = { x86_64-unknown-linux-gnu = "${checksumOf('/libfoo.so')}" }
''');

      expect(await builder.tryRun(input: createInput(), output: output), true);
      expect(downloadedPath(), '/libfoo.so');
      expect(BuildOutput(output.json).dependencies, contains(file.uri));
    });

    test('Should depend on a TOML file without the package', () async {
      final file = writeConfigFile('[prebuilt-binaries.bar]\nurl = "u"\n');

      expect(await builder.tryRun(input: createInput(), output: output), false);
      expect(BuildOutput(output.json).dependencies, [file.uri]);
    });

    test('Should prefer the TOML file over the pubspec', () async {
      writeConfigFile('[prebuilt-binaries.foo]\nurl = "$server/toml"\n');
      final input = createInput(define: {'url': '$server/pubspec'});

      await builder.tryRun(input: input, output: output);

      expect(downloadedPath(), '/toml');
    });

    test('Should let the TOML file disable the download', () async {
      writeConfigFile('[prebuilt-binaries.foo]\nenabled = false\n');
      final input = createInput(define: {'url': '$server/pubspec'});

      expect(await builder.tryRun(input: input, output: output), false);
    });

    test('Should use the defaults of the package once enabled', () async {
      final builder = PrebuiltBinaryBuilder(
        assetName: 'foo.dart',
        url: '$server/default',
        sha256: {'x86_64-unknown-linux-gnu': checksumOf('/default')},
      );
      final input = createInput(define: {'enabled': true});

      expect(await builder.tryRun(input: input, output: output), true);
      expect(downloadedPath(), '/default');
    });

    test('Should fail if no checksum matches', () async {
      final builder = PrebuiltBinaryBuilder(
        assetName: 'foo.dart',
        url: '$server/default',
        sha256: {'x86_64-unknown-linux-gnu': checksumOf('/other')},
      );

      // The defaults of the package, and a list that the app overrides them
      // with.
      for (final (checksums, expected) in [
        (null, checksumOf('/other')),
        (['a' * 64, 'b' * 64], '${'a' * 64} or ${'b' * 64}'),
      ]) {
        final input = createInput(
          define: {'enabled': true, 'sha256': ?checksums},
        );
        await expectLater(
          builder.tryRun(input: input, output: output),
          throwsHookError<BuildError>(contains(expected)),
        );
      }
      expect(BuildOutput(output.json).assets.code, isEmpty);
    });

    test('Should fail if there is no URL', () async {
      final input = createInput(define: {'enabled': true});

      await expectLater(
        builder.tryRun(input: input, output: output),
        throwsHookError<BuildError>(contains('No url is configured')),
      );
    });

    test('Should fail for an invalid TOML file', () async {
      for (final content in ['not [toml', 'prebuilt-binaries = 1']) {
        writeConfigFile(content);

        await expectLater(
          builder.tryRun(input: createInput(), output: output),
          throwsHookError<BuildError>(contains(configFileName)),
          reason: content,
        );
      }
    });

    test('Should fail for misspelled tables in the TOML file', () async {
      final input = createInput(define: {'url': '$server/pubspec'});
      for (final table in ['prebuilt_binaries.foo', 'foo']) {
        writeConfigFile('[$table]\nenabled = false\n');

        await expectLater(
          builder.tryRun(input: input, output: output),
          throwsHookError<BuildError>(
            allOf(
              contains('unknown entries: ${table.split('.').first}.'),
              contains('[prebuilt-binaries.<package>]'),
            ),
          ),
          reason: table,
        );
      }
      expect(BuildOutput(output.json).assets.code, isEmpty);
    });

    test('Should name libraries and targets like the platform does', () async {
      final template = '$server/{os}/{arch}/{target}/{lib-name}';
      for (final (os, architecture, sdk, expected) in [
        (
          OS.android,
          Architecture.arm64,
          IOSSdk.iPhoneOS,
          '/android/arm64/aarch64-linux-android/libbar.so',
        ),
        (
          OS.iOS,
          Architecture.arm64,
          IOSSdk.iPhoneOS,
          '/ios/arm64/aarch64-apple-ios/libbar.dylib',
        ),
        (
          OS.iOS,
          Architecture.arm64,
          IOSSdk.iPhoneSimulator,
          '/ios-simulator/arm64/aarch64-apple-ios-sim/libbar.dylib',
        ),
        (
          OS.macOS,
          Architecture.x64,
          IOSSdk.iPhoneOS,
          '/macos/x64/x86_64-apple-darwin/libbar.dylib',
        ),
        (
          OS.windows,
          Architecture.arm64,
          IOSSdk.iPhoneOS,
          '/windows/arm64/aarch64-pc-windows-msvc/bar.dll',
        ),
      ]) {
        output = BuildOutputBuilder();
        await const PrebuiltBinaryBuilder(
          assetName: 'foo.dart',
          libraryName: 'bar',
        ).tryRun(
          input: createInput(
            define: {'url': template},
            targetOS: os,
            architecture: architecture,
            iOSSdk: sdk,
          ),
          output: output,
        );
        expect(downloadedPath(), expected);
      }
    });

    test('Should add a static library if one is requested', () async {
      final input = createInput(
        define: {'url': '$server/{lib-name}'},
        linkMode: LinkModePreference.static,
      );

      await builder.tryRun(input: input, output: output);

      expect(addedAsset().linkMode, StaticLinking());
      expect(downloadedPath(), '/libfoo.a');
    });
  });

  group('run', () {
    test('Should download without an opt-in', () async {
      final builder = PrebuiltBinaryBuilder(
        assetName: 'foo.dart',
        url: '$server/default',
      );

      await builder.run(input: createInput(), output: output);

      expect(downloadedPath(), '/default');
    });

    test('Should fail if the app disables the download', () async {
      final builder = PrebuiltBinaryBuilder(
        assetName: 'foo.dart',
        url: '$server/default',
      );

      await expectLater(
        builder.run(
          input: createInput(define: {'enabled': false}),
          output: output,
        ),
        throwsHookError<BuildError>(contains('cannot be built from source')),
      );
    });
  });

  test('Should find the root project of an output directory', () {
    final root = p.absolute('home', 'app');

    expect(
      findRootProject(p.join(root, '.dart_tool', 'hooks_runner', 'shared')),
      root,
    );
    expect(findRootProject(p.absolute('home', 'elsewhere')), isNull);
  });
}
