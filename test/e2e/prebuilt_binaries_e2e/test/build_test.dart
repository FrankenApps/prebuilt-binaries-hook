import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';

import 'util.dart';

void main() {
  final server = setUpServer();

  test('Should bundle the library with a compiled app', () async {
    final app = await createApp(settings: {'url': server().url});

    final build = await app.dart(['build', 'cli', '--output', 'out']);
    expect(build.exitCode, 0, reason: '${build.stderr}');

    final name = Platform.isWindows ? 'app.exe' : 'app';
    final executable = p.join(app.directory.path, 'out', 'bundle', 'bin', name);
    expectRan(await Process.run(executable, const []), prebuilt: true);
  });
}
