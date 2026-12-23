import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:prebuilt_binaries_e2e/src/target.dart';

/// A command-line app in a temporary directory that depends on the example
/// package and prints `prebuilt: <bool>` and `sum: 3`.
class TestApp {
  /// The root of the project.
  final Directory directory;

  /// The root of the workspace, or [directory] if the app is not in one.
  final Directory root;

  TestApp._(this.directory, this.root);

  /// Creates the app. [settings] are the settings of the example package in the
  /// pubspec. If [inWorkspace], the app is a member of a pub workspace.
  static Future<TestApp> create({
    Map<String, Object?>? settings,
    bool inWorkspace = false,
  }) async {
    final temp = await Directory.systemTemp.createTemp('prebuilt_e2e');
    final root = Directory(await temp.resolveSymbolicLinks());
    final app = TestApp._(
      inWorkspace ? Directory(p.join(root.path, 'app')) : root,
      root,
    );
    if (inWorkspace) {
      app.configureWorkspace(['app']);
    }
    app.configure(settings);
    app._write(p.join('bin', 'app.dart'), '''
import 'package:native_add/native_add.dart';

void main() {
  print('prebuilt: \$isPrebuilt');
  print('sum: \${add(1, 2)}');
}
''');
    return app;
  }

  /// Replaces the settings of the example package in the pubspec of the app.
  void configure(Map<String, Object?>? settings) {
    // JSON is valid YAML.
    _write(
      'pubspec.yaml',
      jsonEncode({
        'name': 'app',
        'publish_to': 'none',
        'environment': {'sdk': '^3.13.0'},
        if (directory != root) 'resolution': 'workspace',
        'dependencies': {
          'native_add': {'path': examplePackage.toFilePath()},
        },
        if (settings != null)
          'hooks': {
            'user_defines': {
              'native_add': {'prebuilt_binaries': settings},
            },
          },
      }),
    );
  }

  /// Replaces the [members] of the workspace.
  void configureWorkspace(List<String> members) =>
      File(p.join(root.path, 'pubspec.yaml')).writeAsStringSync(
        jsonEncode({
          'name': 'workspace',
          'publish_to': 'none',
          'environment': {'sdk': '^3.13.0'},
          'workspace': members,
        }),
      );

  /// The configuration file of `prebuilt_binaries_hook`.
  File get configFile => File(p.join(root.path, 'prebuilt_binaries_hook.toml'));

  /// Returns when each output of the build hook of the example was written.
  Map<String, DateTime> hookOutputs() => {
    for (final file in Directory(
      p.join(root.path, '.dart_tool', 'hooks_runner', 'native_add'),
    ).listSync(recursive: true).whereType<File>())
      if (p.basename(file.path) == 'output.json')
        file.path: file.lastModifiedSync(),
  };

  /// Runs the app, which first runs the build hook if necessary.
  Future<ProcessResult> run() => dart(['run', 'bin/app.dart']);

  /// Runs the `dart` command that runs the tests with [arguments].
  Future<ProcessResult> dart(List<String> arguments) => Process.run(
    Platform.resolvedExecutable,
    arguments,
    workingDirectory: directory.path,
  );

  /// Deletes the project and its workspace.
  Future<void> delete() => root.delete(recursive: true);

  /// Writes [content] into the file at [path], relative to the project.
  void _write(String path, String content) => File(p.join(directory.path, path))
    ..createSync(recursive: true)
    ..writeAsStringSync(content);
}
