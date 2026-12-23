import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:hooks/hooks.dart';
import 'package:meta/meta.dart';
import 'package:path/path.dart' as p;
import 'package:prebuilt_binaries_hook/src/settings.dart';
import 'package:toml/toml.dart';

/// The name of the optional configuration file in the root of the app.
@internal
const configFileName = 'prebuilt_binaries_hook.toml';

/// The table of [configFileName] that holds one table of settings per package.
const _configFileTable = 'prebuilt-binaries';

/// The user-define of a package that holds its settings.
const _userDefine = 'prebuilt_binaries';

/// Reads how the app configured the package that [input] belongs to.
///
/// The settings are `null` if the app does not mention the package, i.e. did
/// not opt in. Those in [configFileName] take precedence over the user-defines
/// in the pubspec, so that an untracked file can override committed settings.
/// The hook must declare the returned dependencies.
///
/// Throws a [BuildError] if a workspace member has a [configFileName].
@internal
({PrebuiltBinarySettings? settings, List<Uri> dependencies}) readAppSettings(
  BuildInput input,
) {
  final userDefine = input.userDefines[_userDefine];
  final fromPubspec = userDefine == null
      ? null
      : PrebuiltBinarySettings.parse(
          userDefine,
          source: 'hooks.user_defines.${input.packageName}.$_userDefine',
        );

  final root = findRootProject(input.outputDirectoryShared.toFilePath());
  if (root == null) {
    return (settings: fromPubspec, dependencies: const []);
  }
  final misplacedFiles = [
    for (final member in _findWorkspaceMembers(root))
      File(p.join(member, configFileName)),
  ];
  if (misplacedFiles.any((file) => file.existsSync())) {
    throw BuildError(
      message: 'The $configFileName file must be placed at the workspace root.',
    );
  }
  final configFile = File(p.join(root, configFileName));
  final exists = configFile.existsSync();
  final dependencies = [
    if (exists) configFile.uri,
    ..._linksToMissing([
      ...misplacedFiles,
      if (!exists) configFile,
    ], input.outputDirectoryShared),
  ];
  if (!exists) {
    return (settings: fromPubspec, dependencies: dependencies);
  }
  final fromFile = _readConfigFile(configFile, input.packageName);
  return (
    settings: fromFile == null
        ? fromPubspec
        : fromPubspec?.overriddenBy(fromFile) ?? fromFile,
    dependencies: dependencies,
  );
}

/// Returns the directory of the app (or pub workspace) being built: the parent
/// of the `.dart_tool` directory that contains [outputDirectory], or `null` if
/// there is none.
@internal
String? findRootProject(String outputDirectory) {
  final segments = p.split(p.normalize(outputDirectory));
  final index = segments.lastIndexOf('.dart_tool');
  return index <= 0 ? null : p.joinAll(segments.take(index));
}

/// Returns the directories of all members of the pub workspace in [root], which
/// are none if it is not a workspace.
List<String> _findWorkspaceMembers(String root) {
  final dartTool = p.join(root, '.dart_tool');
  // Unlike the pubspec, these files have nested members and resolved globs.
  final graph = _readJson(p.join(dartTool, 'package_graph.json'));
  final config = _readJson(p.join(dartTool, 'package_config.json'));
  if ((graph, config) case (
    {'roots': final List<Object?> roots},
    {'packages': final List<Object?> packages},
  )) {
    final base = Directory(dartTool).uri;
    return [
      for (final package in packages)
        if (package
            case {'name': final String name, 'rootUri': final String uri}
            when roots.contains(name))
          p.normalize(base.resolve(uri).toFilePath()),
    ].where((directory) => !p.equals(directory, root)).toList();
  }
  return const [];
}

/// Returns the content of the JSON file at [path], or `null` if there is none.
Object? _readJson(String path) {
  final file = File(path);
  return file.existsSync() ? jsonDecode(file.readAsStringSync()) : null;
}

/// Creates links to [files], which do not exist, and returns those that the
/// hook must depend on to be rerun once one of the files is created.
///
/// The hooks runner regards a missing dependency as modified during the build,
/// which reruns the hook on every build, but it does not do so for links.
List<Uri> _linksToMissing(List<File> files, Uri outputDirectory) {
  final cache = _userCacheDirectory();
  if (cache != null) {
    _deleteStaleLinks(cache);
  }
  return [
    for (final file in files) ...[
      ?_createLink(outputDirectory.toFilePath(), file),
      // Flutter hides files in .dart_tool from Gradle and Xcode, which then do
      // not even start the build of the Dart code, so a link elsewhere is
      // needed.
      if (cache != null) ?_createLink(cache.path, file),
    ],
  ];
}

/// Deletes the links in [cache] of projects that do not exist anymore.
void _deleteStaleLinks(Directory cache) {
  try {
    for (final link in cache.listSync(followLinks: false).whereType<Link>()) {
      if (!Directory(p.dirname(link.targetSync())).existsSync()) {
        link.deleteSync();
      }
    }
  } on FileSystemException {
    // Does not exist yet, or is cleaned up by another hook at the same time.
  }
}

/// Creates a link to [file] in [directory], or returns `null` if that fails.
Uri? _createLink(String directory, File file) {
  final name = '${sha256.convert(utf8.encode(file.path))}'.substring(0, 16);
  final link = Link(p.join(directory, '$name.toml'));
  bool isValid() => link.existsSync() && link.targetSync() == file.path;
  try {
    if (!isValid()) {
      if (link.existsSync()) {
        link.deleteSync();
      }
      link.createSync(file.path, recursive: true);
    }
  } on FileSystemException {
    // Hooks for other targets may have created it concurrently. Otherwise,
    // Windows does not allow links without the developer mode.
    if (!isValid()) {
      return null;
    }
  }
  return link.uri;
}

/// Returns the directory for the links of this package in the cache directory
/// of the user, or `null` if the environment does not tell where that is.
Directory? _userCacheDirectory() {
  final environment = Platform.environment;
  final home = environment['HOME'];
  final cache = switch (Platform.operatingSystem) {
    'windows' => environment['LOCALAPPDATA'],
    'macos' when home != null => p.join(home, 'Library', 'Caches'),
    _ when home != null => p.join(home, '.cache'),
    _ => null,
  };
  return cache == null
      ? null
      : Directory(p.join(cache, 'prebuilt_binaries_hook'));
}

/// Reads the settings of [packageName] from [file], or `null` if it has none.
///
/// Throws a [BuildError] if [file] is invalid or has anything but the table
/// [_configFileTable].
PrebuiltBinarySettings? _readConfigFile(File file, String packageName) {
  final Map<String, dynamic> document;
  try {
    document = TomlDocument.parse(file.readAsStringSync()).toMap();
  } on Exception catch (error, stackTrace) {
    throw BuildError(
      message: 'Failed to read ${file.path}: $error',
      wrappedException: error,
      wrappedTrace: stackTrace,
    );
  }
  // Misspelled tables must not silently disable the settings in them.
  final unknown = document.keys.where((key) => key != _configFileTable);
  if (unknown.isNotEmpty) {
    throw BuildError(
      message:
          '${file.path} has unknown entries: ${unknown.join(', ')}. Settings '
          'belong in the table [$_configFileTable.<package>].',
    );
  }
  final packages = document[_configFileTable];
  if (packages is! Map?) {
    throw BuildError(
      message:
          '$_configFileTable in ${file.path} must be a table, '
          'but was: $packages',
    );
  }
  final settings = packages?[packageName];
  return settings == null
      ? null
      : PrebuiltBinarySettings.parse(
          settings,
          source: '[$_configFileTable.$packageName] in ${file.path}',
        );
}
