import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:native_add/native_add.dart';

/// Runs against an app that `run_mobile.sh` configured to use the prebuilt
/// binary of the example package.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  test('Should load the prebuilt library', () {
    expect(isPrebuilt, isTrue);
    expect(add(1, 2), 3);
  });
}
