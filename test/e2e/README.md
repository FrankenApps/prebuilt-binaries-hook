# End-to-end tests

These tests run real apps that depend on the example package
(`prebuilt_binaries_hook/example`), with the build hooks executed by the Dart or
Flutter SDK. The library of the example knows whether it was compiled as a
prebuilt binary, so a test can tell a download from a build from source.

| Path | Purpose |
|---|---|
| `prebuilt_binaries_e2e/` | Builds prebuilt binaries with `native_toolchain_c`, serves them like a GitHub release (including the redirect), and tests command-line apps on Linux, macOS, and Windows. |
| `prebuilt_binaries_flutter_e2e/` | Flutter app whose integration test checks on Android and iOS that the prebuilt library was bundled and works. |
| `run_mobile.sh` | Serves the prebuilt binaries, boots an emulator or simulator if needed, and runs the Flutter app's test. |

## Running

Desktop, which needs a C compiler:

```shell
cd test/e2e/prebuilt_binaries_e2e && dart test
```

Android emulator, which needs the NDK, or iOS simulator (macOS only):

```shell
test/e2e/run_mobile.sh android
test/e2e/run_mobile.sh ios
```

The script uses a running emulator or simulator. If none is running, it boots
one (`ANDROID_AVD`, `IOS_SIMULATOR`) and shuts it down afterwards. For another
device, set `PREBUILT_E2E_DEVICE`; iOS devices do not work, because the script
only builds binaries for the simulator.

Do not run it for both platforms at the same time: it configures the download in
`prebuilt_binaries_flutter_e2e/prebuilt_binaries_hook.toml`.

If the app was built from source before, the script also tests that Flutter
notices this new file. CI does so on Android.

## Writing tests

Each test creates an app in a temporary directory with `createApp`, configures
it like a user would, and runs it with the `dart` that runs the tests. The apps
are not part of the workspace of this repository, because `user_defines` and
`prebuilt_binaries_hook.toml` are read from the root of a workspace.

Files run concurrently, tests in a file do not, so spread slow tests across
files.
