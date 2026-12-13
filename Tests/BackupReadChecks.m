#import "../Sources/FDStoreParser.h"
#include <assert.h>
#include <fcntl.h>
#include <unistd.h>

static void u32(NSMutableData *data, NSUInteger offset, uint32_t value) {
    memcpy((uint8_t *)data.mutableBytes + offset, &value, 4);
}
static NSData *fixture(NSArray<NSString *> *identifiers, uint32_t recordSize, uint64_t major) {
    NSMutableData *data = [NSMutableData dataWithLength:16384];
    memcpy(data.mutableBytes, "bdsl\x02", 5);
    u32(data, 20, 0x40000000); u32(data, 24, 0x48); u32(data, 96, 128);
    u32(data, 128, 1); u32(data, 132, 2); u32(data, 136, 144);
    u32(data, 144, 2); u32(data, 148, 256); u32(data, 152, 4); u32(data, 156, 384);
    u32(data, 260, 0x48); memcpy((uint8_t *)data.mutableBytes + 264, "Bundle", 6); u32(data, 332, 512);
    u32(data, 388, 0x48); memcpy((uint8_t *)data.mutableBytes + 392, "<string>", 8); u32(data, 460, 640);
    u32(data, 512, 1); u32(data, 516, (uint32_t)identifiers.count); u32(data, 520, 528);
    u32(data, 640, 1); u32(data, 644, (uint32_t)identifiers.count * 5); u32(data, 648, 672);
    for (NSUInteger i = 0; i < identifiers.count; ++i) {
        NSUInteger unit = 2048 + i * 768, body = unit + 8;
        u32(data, 528 + i * 8, (uint32_t)(i * 2 + 2)); u32(data, 532 + i * 8, (uint32_t)unit);
        u32(data, unit + 4, recordSize);
        NSArray *strings = @[identifiers[i], @"Sample.app",
            @"/private/var/containers/Bundle/Application/00000000-0000-4000-8000-000000000000/SerializedPlaceholder.ipa",
            @"Sample app", @"Test signer"];
        for (NSUInteger j = 0; j < strings.count; ++j) {
            NSUInteger index = i * 5 + j, stringUnit = 4096 + index * 192;
            NSData *text = [strings[j] dataUsingEncoding:NSUTF8StringEncoding];
            u32(data, 672 + index * 8, (uint32_t)(100 + index * 2));
            u32(data, 676 + index * 8, (uint32_t)stringUnit);
            u32(data, stringUnit + 4, (uint32_t)text.length);
            memcpy((uint8_t *)data.mutableBytes + stringUnit + 8, text.bytes, text.length);
        }
        uint32_t key = (uint32_t)(100 + i * 10);
        BOOL large = recordSize == 604;
        u32(data, body + 0x0c, key); u32(data, body + (large ? 0x18 : 0x14), key);
        u32(data, body + (large ? 0x1c : 0x18), 2);
        u32(data, body + (large ? 0x144 : 0x140), key + 2);
        u32(data, body + (large ? 0x244 : 0x23c), key + 4);
        u32(data, body + (large ? 0x78 : 0x74), key + 6);
        u32(data, body + (large ? 0x88 : 0x84), key + 8);
        uint64_t sdk[3] = {major, 2, 1};
        memcpy((uint8_t *)data.mutableBytes + body + (large ? 0x48 : 0x44), sdk, sizeof(sdk));
    }
    return data;
}

int main(int argc, const char *argv[]) {
    @autoreleasepool {
        NSString *identifier = @"example.backup.app";
        NSData *good = fixture(@[identifier], 592, 26);
        // Optional synthetic fixture export is useful for a simulator-only file-picker check.
        if (argc == 2) {
            assert([fixture(@[@"example.preview.app0"], 592, 26) writeToFile:[NSString stringWithUTF8String:argv[1]] atomically:YES]);
        }
        NSArray *expected = @[@26, @2, @1];
        assert([FDBackupSDKVersion(good, identifier, nil) isEqual:expected]);
        assert(([FDBackupSDKVersion(fixture(@[identifier], 604, 27), identifier, nil) isEqual:@[@27, @2, @1]]));
        assert(!FDBackupSDKVersion(good, @"example.other.app", nil));
        assert(!FDBackupSDKVersion(good, @"", nil));
        assert(!FDBackupSDKVersion(fixture(@[identifier, identifier], 592, 26), identifier, nil));
        assert(!FDBackupSDKVersion(fixture(@[identifier], 500, 26), identifier, nil));
        assert(!FDBackupSDKVersion(fixture(@[identifier], 592, 100), identifier, nil));
        assert(!FDBackupSDKVersion(fixture(@[identifier], 592, 0), identifier, nil));
        assert(!FDBackupSDKVersion([NSData data], identifier, nil));
        for (NSNumber *length in @[@4, @24, @96, @160, @500, @2048, @4096]) {
            assert(!FDBackupSDKVersion([good subdataWithRange:NSMakeRange(0, length.unsignedIntegerValue)], identifier, nil));
        }
        NSMutableData *bad = [good mutableCopy]; u32(bad, 96, UINT32_MAX);
        assert(!FDBackupSDKVersion(bad, identifier, nil));
        bad = [good mutableCopy]; u32(bad, 644, UINT32_MAX);
        assert(!FDBackupSDKVersion(bad, identifier, nil));
        FDScanControl *cancelled = [[FDScanControl alloc] initWithTimeout:0 cancellation:^BOOL { return NO; }];
        assert(!FDParseApps(good, [NSMutableString string], cancelled));
        assert([good isEqual:fixture(@[identifier], 592, 26)]);

        NSURL *folder = [NSURL fileURLWithPath:[NSTemporaryDirectory() stringByAppendingPathComponent:NSUUID.UUID.UUIDString] isDirectory:YES];
        assert([NSFileManager.defaultManager createDirectoryAtURL:folder withIntermediateDirectories:NO attributes:nil error:nil]);
        NSURL *file = [folder URLByAppendingPathComponent:@"baseline.csstore"];
        assert([good writeToURL:file atomically:YES]);
        assert([FDReadBackupSDKVersion(file, identifier, nil) isEqual:expected]);
        assert([good isEqual:[NSData dataWithContentsOfURL:file]]);
        NSURL *link = [folder URLByAppendingPathComponent:@"linked.csstore"];
        assert(symlink(file.fileSystemRepresentation, link.fileSystemRepresentation) == 0);
        assert(!FDReadBackupSDKVersion(link, identifier, nil));
        assert(!FDReadBackupSDKVersion(folder, identifier, nil));
        assert(!FDReadBackupSDKVersion([NSURL URLWithString:@"https://example.invalid/backup"], identifier, nil));
        NSURL *large = [folder URLByAppendingPathComponent:@"large.csstore"];
        int fd = open(large.fileSystemRepresentation, O_CREAT | O_WRONLY | O_EXCL, 0600);
        assert(fd >= 0 && ftruncate(fd, 64 * 1024 * 1024 + 1) == 0); close(fd);
        assert(!FDReadBackupSDKVersion(large, identifier, nil));
        assert([NSFileManager.defaultManager removeItemAtURL:folder error:nil]);
        puts("PASS: backup SDK recovery reads both layouts, exact bundle IDs, bounds, duplicates, corruption, cancellation and safe files without modifying data");
    }
    return 0;
}
