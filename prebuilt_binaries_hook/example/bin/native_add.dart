import 'package:native_add/native_add.dart';

/// Calls the native library and prints where it came from.
void main() {
  print('1 + 2 = ${add(1, 2)}');
  print('The library was ${isPrebuilt ? 'downloaded' : 'built from source'}.');
}
