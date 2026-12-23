import 'package:flutter/widgets.dart';

/// The tests live in `integration_test/`; the app only hosts them.
void main() => runApp(
  const Directionality(
    textDirection: TextDirection.ltr,
    child: Center(
      child: Text(
        'prebuilt_binaries_hook end-to-end tests: see test/e2e/README.md',
        style: TextStyle(color: Color(0xFFFFFFFF)),
      ),
    ),
  ),
);
