#import "FDBackupStore.h"
#include <sys/stat.h>
#include <unistd.h>

#define CHECK(expr) do { if (!(expr)) { fprintf(stderr, "Failed line %d: %s\n", __LINE__, #expr); abort(); } } while (0)

@interface FDBackupStore (Testing)
- (BOOL)writeData:(NSData *)data toFile:(int)fd;
- (BOOL)syncFile:(int)fd;
- (NSData *)readFile:(NSString *)name inDirectory:(int)dir limit:(NSUInteger)limit;
@end

@interface FaultStore : FDBackupStore
@property FDBackupError fault;
@property unsigned long long tick;
@end
@implementation FaultStore
// Freeze the second and force the first two timestamps to coincide.
- (unsigned long long)timestampMicroseconds {
    return 1800000000000000ULL + self.tick;
}
- (BOOL)writeData:(NSData *)data toFile:(int)fd {
    return self.fault != FDBackupWriteError && [super writeData:data toFile:fd];
}
- (BOOL)syncFile:(int)fd {
    return self.fault != FDBackupSyncError && [super syncFile:fd];
}
- (NSData *)readFile:(NSString *)name inDirectory:(int)dir limit:(NSUInteger)limit {
    if (self.fault == FDBackupVerificationError && [name hasPrefix:@".pending-"]) return [NSData data];
    return [super readFile:name inDirectory:dir limit:limit];
}
@end

static NSData *bytes(int value) { return [NSData dataWithBytes:&value length:sizeof(value)]; }
static NSData *readURL(NSURL *url) { return [NSData dataWithContentsOfURL:url]; }
static NSURL *child(NSURL *dir, NSString *name) { return [dir URLByAppendingPathComponent:name isDirectory:NO]; }

static void rejected(FDBackupStore *store, NSData *data, NSString *name, FDBackupError code) {
    NSError *error = nil;
    CHECK(![store prepareBackupOfData:data storeName:name error:&error]);
    CHECK([error.domain isEqual:FDBackupErrorDomain] && error.code == code);
}

static FDBackupReceipt *save(FDBackupStore *store, NSString *name, int value) {
    NSError *error = nil;
    FDBackupReceipt *receipt = [store prepareBackupOfData:bytes(value) storeName:name error:&error];
    if (!receipt) NSLog(@"%@", error);
    CHECK(receipt && [readURL(receipt.snapshotURL) isEqual:bytes(value)]);
    return receipt;
}

static void checks(NSURL *tmp) {
    NSURL *root = child(tmp, @"Backups");
    FaultStore *store = [[FaultStore alloc] initWithDirectoryURL:root];
    NSString *name = @"com.apple.LaunchServices-123-v2.csstore";
    for (NSString *bad in @[@"", @".", @"..", @"a/b", @"../x", @"/x", @"a\n", @"a\\b"])
        rejected(store, bytes(1), bad, FDBackupInvalidInput);
    rejected(store, NSData.data, name, FDBackupInvalidInput);
    rejected(store, [NSMutableData dataWithLength:64*1024*1024+1], name, FDBackupInvalidInput);

    CHECK([bytes(8) writeToURL:root atomically:NO]);
    rejected(store, bytes(1), name, FDBackupDirectoryError);
    CHECK(unlink(root.fileSystemRepresentation) == 0);
    CHECK(symlink(tmp.fileSystemRepresentation, root.fileSystemRepresentation) == 0);
    rejected(store, bytes(1), name, FDBackupDirectoryError);
    CHECK(unlink(root.fileSystemRepresentation) == 0);
    store.fault = FDBackupSyncError;
    rejected(store, bytes(99), name, FDBackupSyncError);
    store.fault = 0;
    NSURL *legacy = child(root, @"2026-01-01-old.csstore");
    CHECK([bytes(88) writeToURL:legacy atomically:NO]);
    FDBackupReceipt *first = save(store, name, 0);
    NSURL *folder = first.baselineURL.URLByDeletingLastPathComponent;
    NSURL *unknown = child(folder, @"snapshot-unknown.csstore");
    CHECK([bytes(77) writeToURL:unknown atomically:NO]);
    FDBackupReceipt *other = save(store, name.uppercaseString, 33);

    NSMutableArray<NSURL *> *urls = [NSMutableArray arrayWithObject:first.snapshotURL];
    for (int i = 1; i <= 9; i++) {
        store.tick = i - 1;
        FDBackupReceipt *next = save(store, name, i);
        CHECK([next.baselineURL isEqual:first.baselineURL]);
        CHECK([readURL(next.baselineURL) isEqual:bytes(0)]);
        CHECK(![urls containsObject:next.snapshotURL]);
        [urls addObject:next.snapshotURL];
    }
    CHECK([[urls.firstObject.lastPathComponent substringToIndex:29]
           isEqual:[urls[1].lastPathComponent substringToIndex:29]]);
    for (NSNumber *fault in @[@(FDBackupWriteError), @(FDBackupSyncError), @(FDBackupVerificationError)]) {
        store.fault = fault.integerValue;
        rejected(store, bytes(44), name, store.fault);
    }
    store.fault = 0;
    NSError *error = nil;
    CHECK(![store pruneSnapshotsForStoreName:name keepingURL:other.snapshotURL error:&error]);
    for (int i = 0; i < 10; i++) CHECK([readURL(urls[i]) isEqual:bytes(i)]);
    CHECK([store pruneSnapshotsForStoreName:name keepingURL:first.snapshotURL error:&error]);
    for (int i = 0; i < 10; i++) {
        if (i == 0 || i >= 6) CHECK([readURL(urls[i]) isEqual:bytes(i)]);
        else CHECK(!readURL(urls[i]));
    }
    CHECK([readURL(first.baselineURL) isEqual:bytes(0)]);
    CHECK([readURL(other.baselineURL) isEqual:bytes(33)]);
    CHECK([readURL(other.snapshotURL) isEqual:bytes(33)]);
    CHECK([readURL(legacy) isEqual:bytes(88)] && [readURL(unknown) isEqual:bytes(77)]);

    CHECK(symlink(legacy.fileSystemRepresentation, urls[1].fileSystemRepresentation) == 0);
    CHECK(![store pruneSnapshotsForStoreName:name keepingURL:first.snapshotURL error:&error]);
    CHECK([readURL(legacy) isEqual:bytes(88)]);
    if (geteuid() != 0) {
        CHECK(chmod(folder.fileSystemRepresentation, 0500) == 0);
        rejected(store, bytes(1), name, FDBackupWriteError);
        CHECK(chmod(folder.fileSystemRepresentation, 0700) == 0);
    }
    NSURL *sum = child(folder, @"baseline.sha256");
    NSData *original = readURL(sum);
    CHECK(original.length == 64);
    CHECK([[NSMutableData dataWithLength:64] writeToURL:sum atomically:NO]);
    rejected(store, bytes(1), name, FDBackupVerificationError);
    CHECK(unlink(sum.fileSystemRepresentation) == 0);
    rejected(store, bytes(1), name, FDBackupVerificationError);
    NSURL *validSum = child(tmp, @"valid.sha256");
    CHECK([original writeToURL:validSum atomically:NO]);
    CHECK(symlink(validSum.fileSystemRepresentation, sum.fileSystemRepresentation) == 0);
    rejected(store, bytes(1), name, FDBackupVerificationError);
    CHECK(unlink(sum.fileSystemRepresentation) == 0);
    CHECK([original writeToURL:sum atomically:NO]);
    CHECK([bytes(22) writeToURL:first.baselineURL atomically:NO]);
    rejected(store, bytes(1), name, FDBackupVerificationError);
    CHECK([readURL(first.baselineURL) isEqual:bytes(22)]);
    CHECK(unlink(first.baselineURL.fileSystemRepresentation) == 0);
    rejected(store, bytes(1), name, FDBackupVerificationError);
    CHECK(symlink(legacy.fileSystemRepresentation, first.baselineURL.fileSystemRepresentation) == 0);
    rejected(store, bytes(1), name, FDBackupVerificationError);
    CHECK(unlink(first.baselineURL.fileSystemRepresentation) == 0);
    CHECK(mkfifo(first.baselineURL.fileSystemRepresentation, 0600) == 0);
    rejected(store, bytes(1), name, FDBackupVerificationError);
    NSURL *moved = child(tmp, @"moved");
    CHECK(rename(folder.fileSystemRepresentation, moved.fileSystemRepresentation) == 0);
    CHECK(symlink(moved.fileSystemRepresentation, folder.path.fileSystemRepresentation) == 0);
    rejected(store, bytes(1), name, FDBackupDirectoryError);
}

int main(void) {
    @autoreleasepool {
        NSURL *tmp = [NSURL fileURLWithPath:[NSTemporaryDirectory() stringByAppendingPathComponent:NSUUID.UUID.UUIDString]
                                isDirectory:YES];
        NSFileManager *fm = NSFileManager.defaultManager;
        CHECK([fm createDirectoryAtURL:tmp withIntermediateDirectories:NO attributes:nil error:NULL]);
        checks(tmp);
        CHECK([fm removeItemAtURL:tmp error:NULL]);
        puts("BackupStoreChecks passed");
    }
    return 0;
}
