import 'package:test/test.dart';

import 'util.dart';

void main() {
  final server = setUpServer();

  test('Should apply changed settings without downloading again', () async {
    final app = await createApp(settings: {'url': server().url});
    expectRan(await app.run(), prebuilt: true);

    app.configure(null);
    expectRan(await app.run(), prebuilt: false);

    app.configure({'url': server().url});
    expectRan(await app.run(), prebuilt: true);

    expect(server().downloads, hasLength(1));
  });

  test('Should notice a new TOML file', () async {
    final app = await createApp();
    expectRan(await app.run(), prebuilt: false);

    app.configFile.writeAsStringSync(
      '[prebuilt-binaries.native_add]\nurl = "${server().url}"\n',
    );
    expectRan(await app.run(), prebuilt: true);
  });

  test('Should not rerun the hook while there is no TOML file', () async {
    final app = await createApp();
    expectRan(await app.run(), prebuilt: false);
    final outputs = app.hookOutputs();
    expect(outputs, isNotEmpty);

    final second = await app.run();
    expectRan(second, prebuilt: false);
    expect('${second.stdout}${second.stderr}', isNot(contains('rerun')));
    expect(app.hookOutputs(), outputs);
  });

  test('Should notice changes of the TOML file', () async {
    final app = await createApp();
    app.configFile.writeAsStringSync(
      '[prebuilt-binaries.native_add]\nurl = "${server().url}"\n',
    );
    expectRan(await app.run(), prebuilt: true);

    app.configFile.writeAsStringSync(
      '[prebuilt-binaries.native_add]\nenabled = false\n',
    );
    expectRan(await app.run(), prebuilt: false);

    app.configFile.writeAsStringSync(
      '[prebuilt-binaries.native_add]\nurl = "${server().url}"\n',
    );
    expectRan(await app.run(), prebuilt: true);

    app.configFile.deleteSync();
    expectRan(await app.run(), prebuilt: false);
  });
}
