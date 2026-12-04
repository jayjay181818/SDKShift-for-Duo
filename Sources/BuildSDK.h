#ifndef SDKSHIFT_BUILD_SDK_H
#define SDKSHIFT_BUILD_SDK_H
#include <stdint.h>

/// Best-effort, read-only inspection of a thin arm64 iOS executable's load commands.
/// Returns a packed SDK (major << 16 | minor << 8 | patch), or zero if unverified.
uint32_t SDKShiftReadBuildSDK(int fd);
#endif
