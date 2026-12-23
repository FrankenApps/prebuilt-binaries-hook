#include <stdint.h>

#ifdef _WIN32
#define EXPORT __declspec(dllexport)
#else
#define EXPORT __attribute__((visibility("default")))
#endif

// Defined when building the binaries that are published as prebuilt.
#ifndef PREBUILT
#define PREBUILT 0
#endif

EXPORT int32_t native_add(int32_t a, int32_t b) { return a + b; }

EXPORT int32_t native_add_is_prebuilt(void) { return PREBUILT; }
