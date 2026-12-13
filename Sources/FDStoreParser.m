// Record parsing extracted from the inherited engine; see docs/LICENSING.md.
#import "FDStoreParser.h"
#include <fcntl.h>
#include <sys/stat.h>
#include <unistd.h>

// LaunchServices "Bundle" record layouts (CoreServicesStore v2), keyed by record size.
// 604 bytes: iOS 27.3. 592 bytes: iOS 27.1, verified against this Duo's store.
typedef struct {
    uint32_t size;
    NSUInteger identifier, identifier2, kind, sdk, name, name2, signer, bundleName, placeholder;
} FDLayout;
static const FDLayout kLayouts[] = {
    {604, 0x0c, 0x18, 0x1c, 0x48, 0x78, 0x08, 0x88, 0x144, 0x244},
    {592, 0x0c, 0x14, 0x18, 0x44, 0x74, 0x08, 0x84, 0x140, 0x23c},
};
static const FDLayout *layoutForSize(uint32_t size) {
    for (size_t i = 0; i < sizeof(kLayouts) / sizeof(kLayouts[0]); ++i)
        if (kLayouts[i].size == size) return &kLayouts[i];
    return NULL;
}
#pragma mark - Record

@implementation FDAppRecord
- (BOOL)storeSigned {
    return [self.signer isEqualToString:@"Apple iPhone OS Application Signing"] ||
           [self.signer isEqualToString:@"TestFlight Beta Distribution"];
}
@end

#pragma mark - Store parsing

static uint32_t fd_u32(const uint8_t *bytes, NSUInteger offset) {
    uint32_t value;
    memcpy(&value, bytes + offset, sizeof(value));
    return value;
}

static NSDictionary<NSNumber *, NSNumber *> *fdHashTableEntries(NSData *store, NSUInteger unit) {
    const uint8_t *bytes = store.bytes;
    NSUInteger length = store.length;
    if (unit > length || length - unit < 0x50 || fd_u32(bytes, unit + 4) < 0x48) return nil;
    NSUInteger hash = fd_u32(bytes, unit + 0x4c);
    if (!hash || hash > length || length - hash < 4) return nil;
    NSUInteger buckets = fd_u32(bytes, hash);
    if (buckets > (length - hash - 4) / 8) return nil;
    NSMutableDictionary *units = [NSMutableDictionary dictionary];
    for (NSUInteger bucket = 0; bucket < buckets; ++bucket) {
        NSUInteger header = hash + 4 + bucket * 8;
        NSUInteger count = fd_u32(bytes, header);
        if (!count) continue;
        NSUInteger start = fd_u32(bytes, header + 4);
        if (start > length || count > (length - start) / 8) return nil;
        for (NSUInteger index = 0; index < count; ++index) {
            NSUInteger slot = start + index * 8;
            uint32_t key = fd_u32(bytes, slot);
            NSUInteger offset = fd_u32(bytes, slot + 4);
            if (offset == UINT32_MAX) continue;
            if (offset > length || length - offset < 8 || fd_u32(bytes, offset + 4) > length - offset - 8) return nil;
            if (units[@(key)] && ![units[@(key)] isEqual:@(offset)]) return nil;
            units[@(key)] = @(offset);
        }
    }
    return units;
}

static NSString *fdUnitText(NSData *store, NSUInteger unit, NSUInteger maximum) {
    const uint8_t *bytes = store.bytes;
    NSUInteger size = MIN(fd_u32(bytes, unit + 4), maximum);
    while (size && bytes[unit + 8 + size - 1] == 0) --size;
    return [[NSString alloc] initWithBytes:bytes + unit + 8 length:size encoding:NSUTF8StringEncoding];
}

static NSString *fdRecordText(NSData *store, NSDictionary *strings, NSUInteger body, NSUInteger field) {
    uint32_t key = fd_u32(store.bytes, body + field);
    if (key & 1) {
        const char alphabet[] = "\0 abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789";
        char result[5];
        NSUInteger count = 0;
        for (int index = 4; index >= 0; --index) {
            char value = alphabet[(key >> (2 + 6 * index)) & 63];
            if (value) result[count++] = value;
        }
        return [[NSString alloc] initWithBytes:result length:count encoding:NSASCIIStringEncoding];
    }
    NSNumber *unit = strings[@(key)];
    return unit ? fdUnitText(store, unit.unsignedIntegerValue, 512) : nil;
}

typedef struct {
    NSDictionary *bundles;
    NSDictionary *strings;
} FDTables;

static BOOL storeTables(NSData *store, FDTables *tables, NSMutableString *log) {
    const uint8_t *bytes = store.bytes;
    if (store.length < 0x64 || memcmp(bytes, "bdsl\x02", 5) != 0 || !(fd_u32(bytes, 20) & 0x40000000)) {
        [log appendString:@"Header: not a v2 CoreServicesStore.\n"];
        return NO;
    }
    NSDictionary *catalog = fdHashTableEntries(store, 20);
    if (!catalog) { [log appendString:@"Catalog table invalid.\n"]; return NO; }
    tables->bundles = nil;
    tables->strings = nil;
    for (NSNumber *entry in catalog.allValues) {
        NSUInteger unit = entry.unsignedIntegerValue;
        NSString *name = fdUnitText(store, unit, 0x30);
        if ([name isEqualToString:@"Bundle"]) tables->bundles = fdHashTableEntries(store, unit);
        if ([name isEqualToString:@"<string>"]) tables->strings = fdHashTableEntries(store, unit);
    }
    if (!tables->bundles.count || !tables->strings.count) {
        [log appendString:@"Bundle/<string> tables missing.\n"];
        return NO;
    }
    return YES;
}

NSArray<FDAppRecord *> *FDParseApps(NSData *store, NSMutableString *log, FDScanControl *control) {
    FDTables tables;
    if (!storeTables(store, &tables, log)) return nil;
    const uint8_t *bytes = store.bytes;
    NSMutableSet *seen = [NSMutableSet set];
    NSMutableArray *apps = [NSMutableArray array];
    NSCountedSet *sizes = [NSCountedSet set];
    for (NSNumber *entry in tables.bundles.allValues) {
        if (control.cancelled) return nil;
        NSUInteger unit = entry.unsignedIntegerValue;
        uint32_t size = fd_u32(bytes, unit + 4);
        [sizes addObject:@(size)];
        const FDLayout *L = layoutForSize(size);
        if (!L) continue;
        NSUInteger body = unit + 8;
        uint32_t key = fd_u32(bytes, body + L->identifier);
        if (fd_u32(bytes, body + L->identifier2) != key || fd_u32(bytes, body + L->kind) != 2) continue;
        NSString *identifier = fdRecordText(store, tables.strings, body, L->identifier);
        if (!identifier.length || [identifier hasSuffix:@".xctrunner"]) continue;
        NSString *bundleName = fdRecordText(store, tables.strings, body, L->bundleName);
        NSString *placeholder = fdRecordText(store, tables.strings, body, L->placeholder);
        NSString *parent = placeholder.stringByDeletingLastPathComponent;
        if (![bundleName hasSuffix:@".app"] ||
            ![placeholder.lastPathComponent isEqualToString:@"SerializedPlaceholder.ipa"] ||
            ![parent.stringByDeletingLastPathComponent isEqualToString:@"/private/var/containers/Bundle/Application"] ||
            ![[NSUUID alloc] initWithUUIDString:parent.lastPathComponent]) continue;
        if ([seen containsObject:identifier]) {
            [log appendFormat:@"Duplicate record for %@; refusing ambiguous store.\n", identifier];
            return nil;
        }
        [seen addObject:identifier];
        NSUInteger offset = body + L->sdk;
        uint64_t sdk[3];
        memcpy(sdk, bytes + offset, sizeof(sdk));
        if (sdk[0] > 99 || sdk[1] > 99 || sdk[2] > 99) {
            [log appendFormat:@"Implausible SDK for %@ (%llu.%llu.%llu); layout mismatch.\n", identifier, sdk[0], sdk[1], sdk[2]];
            return nil;
        }
        NSString *name = fdRecordText(store, tables.strings, body, L->name);
        if (!name.length) name = fdRecordText(store, tables.strings, body, L->name2);
        if (!name.length) name = [bundleName stringByDeletingPathExtension];
        FDAppRecord *app = [FDAppRecord new];
        app.bundleID = identifier;
        app.name = name.length ? name : identifier;
        app.signer = fdRecordText(store, tables.strings, body, L->signer) ?: @"";
        app.containerUUID = parent.lastPathComponent;
        app.bundleName = bundleName;
        app.sdkOffset = offset;
        app.sdkMajor = (NSInteger)sdk[0];
        app.sdkMinor = (NSInteger)sdk[1];
        app.sdkPatch = (NSInteger)sdk[2];
        [apps addObject:app];
    }
    [log appendFormat:@"Bundle units: %lu, record sizes: ", (unsigned long)tables.bundles.count];
    for (NSNumber *size in sizes) [log appendFormat:@"%@×%lu ", size, (unsigned long)[sizes countForObject:size]];
    [log appendFormat:@"\nUser apps parsed: %lu\n", (unsigned long)apps.count];
    return [apps sortedArrayUsingComparator:^NSComparisonResult(FDAppRecord *a, FDAppRecord *b) {
        return [a.name localizedCaseInsensitiveCompare:b.name];
    }];
}

static NSError *backupReadError(void) {
    return [NSError errorWithDomain:@"SDKShift.BackupRead" code:1
                          userInfo:@{NSLocalizedDescriptionKey: @"The selected backup could not be read or does not contain a supported SDK record for this app."}];
}

NSArray<NSNumber *> *FDBackupSDKVersion(NSData *data, NSString *bundleID, NSError **error) {
    if (!bundleID.length || data.length < 0x64 || data.length > 64 * 1024 * 1024) {
        if (error) *error = backupReadError();
        return nil;
    }
    NSArray<FDAppRecord *> *apps = FDParseApps(data, [NSMutableString string], nil);
    for (FDAppRecord *app in apps) {
        if ([app.bundleID isEqualToString:bundleID] && app.sdkMajor >= 1) {
            return @[@(app.sdkMajor), @(app.sdkMinor), @(app.sdkPatch)];
        }
    }
    if (error) *error = backupReadError();
    return nil;
}

NSArray<NSNumber *> *FDReadBackupSDKVersion(NSURL *url, NSString *bundleID, NSError **error) {
    if (!url.isFileURL || !bundleID.length) {
        if (error) *error = backupReadError();
        return nil;
    }
    BOOL scoped = [url startAccessingSecurityScopedResource];
    __block NSArray<NSNumber *> *version = nil;
    @try {
        struct stat selected;
        if (lstat(url.fileSystemRepresentation, &selected) == 0 && S_ISLNK(selected.st_mode)) {
            if (error) *error = backupReadError();
            return nil;
        }
        // File Provider URLs are coordinated; never read directories, pipes or a leaf symlink.
        NSFileCoordinator *coordinator = [[NSFileCoordinator alloc] initWithFilePresenter:nil];
        [coordinator coordinateReadingItemAtURL:url options:NSFileCoordinatorReadingWithoutChanges error:nil byAccessor:^(NSURL *readingURL) {
            int fd = open(readingURL.fileSystemRepresentation, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC);
            if (fd < 0) return;
            struct stat st;
            if (fstat(fd, &st) != 0 || !S_ISREG(st.st_mode) || st.st_size < 0x64 || st.st_size > 64 * 1024 * 1024) {
                close(fd);
                return;
            }
            NSMutableData *data = [NSMutableData dataWithLength:(NSUInteger)st.st_size];
            NSUInteger offset = 0;
            while (offset < data.length) {
                ssize_t count = pread(fd, (uint8_t *)data.mutableBytes + offset, data.length - offset, (off_t)offset);
                if (count < 0 && errno == EINTR) continue;
                if (count <= 0) break;
                offset += (NSUInteger)count;
            }
            close(fd);
            if (offset == data.length) version = FDBackupSDKVersion(data, bundleID, nil);
        }];
    } @finally {
        if (scoped) [url stopAccessingSecurityScopedResource];
    }
    if (!version && error) *error = backupReadError();
    return version;
}

