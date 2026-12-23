/// Adds numbers with a native library.
library;

import 'dart:ffi';

/// Returns the sum of [a] and [b].
@Native<Int32 Function(Int32, Int32)>(symbol: 'native_add')
external int add(int a, int b);

/// Whether the library was downloaded instead of built from source.
bool get isPrebuilt => _isPrebuilt() != 0;

@Native<Int32 Function()>(symbol: 'native_add_is_prebuilt')
external int _isPrebuilt();
