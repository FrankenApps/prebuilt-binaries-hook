import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';

import 'util.dart';

void main() {
  final server = setUpServer();

  test('Should fail if the library does not exist', () async {
    final app = await createApp(
      settings: {'url': '${server().url}.does-not-exist'},
    );

    expectFailed(await app.run(), 'HTTP status 404');
  });

  test('Should fail if no checksum matches', () async {
    final app = await createApp(
      settings: {
        'url': server().url,
        'sha256': ['a' * 64, 'b' * 64],
      },
    );

    expectFailed(await app.run(), 'has the SHA-256 checksum');
  });

  test('Should fail if a new workspace member has a TOML file', () async {
    final app = await createApp(inWorkspace: true);
    expectRan(await app.run(), prebuilt: false);

    final member = Directory(p.join(app.root.path, 'member'))..createSync();
    File(p.join(member.path, 'pubspec.yaml')).writeAsStringSync('''
name: member
publish_to: none
resolution: workspace
environment:
  sdk: ^3.13.0
''');
    File(p.join(member.path, p.basename(app.configFile.path))).createSync();
    app.configureWorkspace(['app', 'member']);
    // `dart run` does not notice new members itself.
    expect((await app.dart(['pub', 'get'])).exitCode, 0);

    expectFailed(await app.run(), 'must be placed at the workspace root.');
  });

  test('Should not rerun the hook in an unchanged workspace', () async {
    final app = await createApp(inWorkspace: true);
    expectRan(await app.run(), prebuilt: false);
    final outputs = app.hookOutputs();
    expect(outputs, isNotEmpty);

    expectRan(await app.run(), prebuilt: false);
    expect(app.hookOutputs(), outputs);
  });
}
