## Unreleased

- Document that libraries for macOS and iOS must be linked with `-headerpad_max_install_names`.

## 0.1.0

- Initial version: `PrebuiltBinaryBuilder` downloads a prebuilt native library in a build hook, if the app opts in through its pubspec or a `prebuilt_binaries_hook.toml`.
