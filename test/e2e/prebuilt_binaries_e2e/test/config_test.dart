import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:prebuilt_binaries_e2e/prebuilt_binaries_e2e.dart';
import 'package:test/test.dart';

import 'util.dart';

void main() {
  final server = setUpServer();

  test('Should build from source if the app does not opt in', () async {
    final app = await createApp();

    expectRan(await app.run(), prebuilt: false);
  });

  test('Should download the library configured in the pubspec', () async {
    final app = await createApp(
      settings: {
        'url': server().url,
        'sha256': {Target.host.triple: server().checksum(Target.host)},
      },
    );

    expectRan(await app.run(), prebuilt: true);
  });

  test('Should download the library configured in the TOML file', () async {
    final app = await createApp();
    app.configFile.writeAsStringSync('''
[prebuilt-binaries.native_add]
url = "${server().url}"
sha256 = "${server().checksum(Target.host)}"
''');

    expectRan(await app.run(), prebuilt: true);
  });

  test('Should only accept the TOML file in the root of a workspace', () async {
    final app = await createApp(inWorkspace: true);
    expectRan(await app.run(), prebuilt: false);

    final settings =
        '[prebuilt-binaries.native_add]\nurl = "${server().url}"\n';
    final memberFile = File(
      p.join(app.directory.path, p.basename(app.configFile.path)),
    )..writeAsStringSync(settings);
    expectFailed(await app.run(), 'must be placed at the workspace root.');

    memberFile.deleteSync();
    app.configFile.writeAsStringSync(settings);
    expectRan(await app.run(), prebuilt: true);
  });
}
