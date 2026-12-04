#include "../Sources/BuildSDK.h"
#include <assert.h>
#include <fcntl.h>
#include <mach-o/loader.h>
#include <mach/machine.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

static uint32_t inspect(const void *data, size_t length) {
    char path[] = "/tmp/sdkshift-build-sdk-XXXXXX";
    int fd = mkstemp(path);
    assert(fd >= 0);
    unlink(path);
    assert(write(fd, data, length) == (ssize_t)length);
    uint32_t sdk = SDKShiftReadBuildSDK(fd);
    close(fd);
    return sdk;
}
int main(void) {
    struct {
        struct mach_header_64 header;
        struct build_version_command build;
    } binary = {0};
    binary.header.magic = MH_MAGIC_64;
    binary.header.cputype = CPU_TYPE_ARM64;
    binary.header.filetype = MH_EXECUTE;
    binary.header.ncmds = 1;
    binary.header.sizeofcmds = sizeof(binary.build);
    binary.build.cmd = LC_BUILD_VERSION;
    binary.build.cmdsize = sizeof(binary.build);
    binary.build.platform = PLATFORM_IOS;
    binary.build.sdk = (27 << 16) | (2 << 8) | 1;
    assert(inspect(&binary, sizeof(binary)) == binary.build.sdk);
    binary.build.platform = PLATFORM_IOSSIMULATOR;
    assert(inspect(&binary, sizeof(binary)) == 0);
    binary.build.platform = PLATFORM_IOS;
    binary.build.cmdsize = UINT32_MAX;
    assert(inspect(&binary, sizeof(binary)) == 0);
    binary.build.cmdsize = sizeof(binary.build);
    binary.build.ntools = 1;
    assert(inspect(&binary, sizeof(binary)) == 0);
    binary.build.ntools = 0;
    binary.build.sdk = (27 << 16) | 255;
    assert(inspect(&binary, sizeof(binary)) == 0);
    binary.build.sdk = 0;
    assert(inspect(&binary, sizeof(binary)) == 0);
    binary.build.sdk = 27 << 16;
    assert(inspect(&binary, sizeof(binary) - 1) == 0);
    binary.header.ncmds = 2;
    assert(inspect(&binary, sizeof(binary)) == 0);
    binary.header.ncmds = 1;
    binary.header.magic = 0;
    assert(inspect(&binary, sizeof(binary)) == 0);
    binary.header.magic = MH_MAGIC_64;
    binary.header.cputype = CPU_TYPE_X86_64;
    assert(inspect(&binary, sizeof(binary)) == 0);
    struct {
        struct mach_header_64 header;
        struct version_min_command version;
    } legacy = {0};
    legacy.header = binary.header;
    legacy.header.cputype = CPU_TYPE_ARM64;
    legacy.header.sizeofcmds = sizeof(legacy.version);
    legacy.version.cmd = LC_VERSION_MIN_IPHONEOS;
    legacy.version.cmdsize = sizeof(legacy.version);
    legacy.version.sdk = (18 << 16) | (1 << 8);
    assert(inspect(&legacy, sizeof(legacy)) == legacy.version.sdk);
    puts("PASS: build-SDK read-only parser, iOS and legacy headers, malformed bounds, platform and unknown handling");
}
