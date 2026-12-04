#include "BuildSDK.h"
#include <mach-o/loader.h>
#include <mach/machine.h>
#include <stdbool.h>
#include <sys/stat.h>
#include <unistd.h>

static bool read_exact(int fd, void *buffer, size_t count, off_t offset) {
    return pread(fd, buffer, count, offset) == (ssize_t)count;
}

uint32_t SDKShiftReadBuildSDK(int fd) {
    struct stat file;
    struct mach_header_64 header;
    if (fstat(fd, &file) != 0 || !S_ISREG(file.st_mode) ||
        !read_exact(fd, &header, sizeof(header), 0) ||
        header.magic != MH_MAGIC_64 || header.cputype != CPU_TYPE_ARM64 ||
        header.filetype != MH_EXECUTE || header.sizeofcmds > 1024 * 1024 ||
        header.ncmds > header.sizeofcmds / sizeof(struct load_command) ||
        file.st_size < (off_t)sizeof(header) + header.sizeofcmds) return 0;
    // Universal binaries and other platforms remain unknown instead of guessing a slice.
    off_t position = sizeof(header), end = position + header.sizeofcmds;
    uint32_t sdk = 0;
    bool found = false;
    for (uint32_t index = 0; index < header.ncmds; ++index) {
        struct load_command command;
        if (end - position < (off_t)sizeof(command) ||
            !read_exact(fd, &command, sizeof(command), position) ||
            command.cmdsize < sizeof(command) || command.cmdsize % 8 != 0 ||
            command.cmdsize > end - position) return 0;
        uint32_t candidate = 0;
        if (command.cmd == LC_BUILD_VERSION) {
            struct build_version_command version;
            if (command.cmdsize < sizeof(version) || !read_exact(fd, &version, sizeof(version), position) ||
                version.platform != PLATFORM_IOS ||
                version.ntools > (command.cmdsize - sizeof(version)) / sizeof(struct build_tool_version)) return 0;
            candidate = version.sdk;
        } else if (command.cmd == LC_VERSION_MIN_IPHONEOS) {
            struct version_min_command version;
            if (command.cmdsize < sizeof(version) || !read_exact(fd, &version, sizeof(version), position)) return 0;
            candidate = version.sdk;
        }
        if (command.cmd == LC_BUILD_VERSION || command.cmd == LC_VERSION_MIN_IPHONEOS) {
            if (found || !(candidate >> 16) || (candidate >> 16) > 99 ||
                ((candidate >> 8) & 255) > 99 || (candidate & 255) > 99) return 0;
            sdk = candidate;
            found = true;
        }
        position += command.cmdsize;
    }
    return position == end ? sdk : 0;
}
