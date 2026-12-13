#import "FDBackupStore.h"
#import <CommonCrypto/CommonDigest.h>
#include <dirent.h>
#include <errno.h>
#include <fcntl.h>
#include <stdio.h>
#include <sys/stat.h>
#include <unistd.h>

NSErrorDomain const FDBackupErrorDomain = @"FDBackupErrorDomain";
static const NSUInteger MaxBytes = 64 * 1024 * 1024;
static NSString *const Baseline = @"baseline.csstore";
static NSString *const Checksum = @"baseline.sha256";

@interface FDBackupReceipt ()
@property(nonatomic, readwrite) NSURL *baselineURL;
@property(nonatomic, readwrite) NSURL *snapshotURL;
@end
@implementation FDBackupReceipt
@end

static BOOL fail(NSError **error, FDBackupError code) {
    if (error) *error = [NSError errorWithDomain:FDBackupErrorDomain code:code userInfo:nil];
    return NO;
}

static NSData *digest(NSData *data) {
    unsigned char hash[CC_SHA256_DIGEST_LENGTH];
    CC_SHA256(data.bytes, (CC_LONG)data.length, hash);
    char hex[sizeof(hash) * 2 + 1];
    for (size_t i = 0; i < sizeof(hash); i++) snprintf(hex + 2*i, 3, "%02x", hash[i]);
    return [NSData dataWithBytes:hex length:sizeof(hex)-1];
}

static BOOL matches(NSString *name, NSString *pattern) {
    return name.length && [name rangeOfString:pattern options:NSRegularExpressionSearch].location != NSNotFound;
}

static NSString *folderName(NSString *name) {
    if (name.length > 160 || !matches(name, @"\\A[A-Za-z0-9][A-Za-z0-9._-]*\\z")) return nil;
    // Distinguish case variants even on case-insensitive volumes.
    NSString *key = [[NSString alloc] initWithData:digest([name dataUsingEncoding:NSUTF8StringEncoding])
                                         encoding:NSASCIIStringEncoding];
    return [NSString stringWithFormat:@"SDKShift-v1-%@-%@", name, key];
}

static BOOL snapshotName(NSString *name) {
    return matches(name, @"\\Asnapshot-[0-9]{20}-[A-F0-9]{8}-[A-F0-9]{4}-4[A-F0-9]{3}-[89AB][A-F0-9]{3}-[A-F0-9]{12}\\.csstore\\z");
}

static BOOL regular(struct stat st) {
    return S_ISREG(st.st_mode) && st.st_nlink == 1 && st.st_size > 0 && st.st_size <= (off_t)MaxBytes;
}

static int openDirectory(int parent, const char *name) {
    return openat(parent, name, O_DIRECTORY | O_NOFOLLOW | O_RDONLY | O_CLOEXEC);
}

@implementation FDBackupStore {
    NSURL *_root;
}

- (instancetype)initWithDirectoryURL:(NSURL *)directoryURL {
    if ((self = [super init])) _root = [directoryURL copy];
    return self;
}

- (int)openRootCreating:(BOOL)create {
    if (!_root.isFileURL || !_root.lastPathComponent.length) return -1;
    int parent = openDirectory(AT_FDCWD, _root.URLByDeletingLastPathComponent.path.fileSystemRepresentation);
    if (parent < 0) return -1;
    const char *name = _root.lastPathComponent.fileSystemRepresentation;
    int root = -1;
    if (!create || mkdirat(parent, name, 0700) == 0 || errno == EEXIST) {
        if (!create || fsync(parent) == 0) root = openDirectory(parent, name);
    }
    close(parent);
    return root;
}

// Small I/O seams allow deterministic failures without touching the live database.
- (BOOL)syncFile:(int)fd { return fsync(fd) == 0; }

- (BOOL)writeData:(NSData *)data toFile:(int)fd {
    NSUInteger offset = 0;
    while (offset < data.length) {
        ssize_t n = write(fd, (const char *)data.bytes + offset, data.length - offset);
        if (n < 0 && errno == EINTR) continue;
        if (n <= 0) return NO;
        offset += n;
    }
    return YES;
}

- (NSData *)readFile:(NSString *)name inDirectory:(int)dir limit:(NSUInteger)limit {
    struct stat st;
    const char *path = name.fileSystemRepresentation;
    if (fstatat(dir, path, &st, AT_SYMLINK_NOFOLLOW) || !regular(st)) return nil;
    int fd = openat(dir, path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC);
    if (fd < 0) return nil;
    NSMutableData *result = nil;
    if (!fstat(fd, &st) && regular(st) && st.st_size <= (off_t)limit) {
        result = [NSMutableData dataWithLength:(NSUInteger)st.st_size];
        NSUInteger offset = 0;
        while (offset < result.length) {
            ssize_t n = read(fd, (char *)result.mutableBytes + offset, result.length - offset);
            if (n < 0 && errno == EINTR) continue;
            if (n <= 0) break;
            offset += n;
        }
        char extra;
        if (offset != result.length || read(fd, &extra, 1) != 0) result = nil;
    }
    close(fd);
    return result;
}

- (BOOL)verifyFile:(NSString *)name data:(NSData *)data inDirectory:(int)dir {
    @autoreleasepool {
        return [[self readFile:name inDirectory:dir limit:data.length] isEqualToData:data];
    }
}

- (BOOL)verifyBaseline:(int)dir {
    @autoreleasepool {
        NSData *base = [self readFile:Baseline inDirectory:dir limit:MaxBytes];
        NSData *sum = [self readFile:Checksum inDirectory:dir limit:64];
        return base && [sum isEqualToData:digest(base)];
    }
}

- (unsigned long long)timestampMicroseconds {
    return (unsigned long long)(NSDate.date.timeIntervalSince1970 * 1e6);
}

- (BOOL)create:(NSString *)name data:(NSData *)data inDirectory:(int)dir error:(NSError **)error {
    int fd = openat(dir, name.fileSystemRepresentation, O_CREAT | O_EXCL | O_NOFOLLOW | O_WRONLY | O_CLOEXEC, 0600);
    if (fd < 0) return fail(error, FDBackupWriteError);
    BOOL ok = [self writeData:data toFile:fd] || fail(error, FDBackupWriteError);
    if (ok && ![self syncFile:fd]) ok = fail(error, FDBackupSyncError);
    if (close(fd) && ok) ok = fail(error, FDBackupWriteError);
    if (ok && ![self verifyFile:name data:data inDirectory:dir])
        ok = fail(error, FDBackupVerificationError);
    if (!ok) unlinkat(dir, name.fileSystemRepresentation, 0);
    return ok;
}

- (BOOL)initializeFolder:(NSString *)folder root:(int)root data:(NSData *)data error:(NSError **)error {
    NSString *stage = [@".pending-" stringByAppendingString:NSUUID.UUID.UUIDString];
    const char *path = stage.fileSystemRepresentation;
    if (mkdirat(root, path, 0700)) return fail(error, FDBackupDirectoryError);
    int dir = openDirectory(root, path);
    if (dir < 0) return fail(error, FDBackupDirectoryError);
    BOOL ok = [self create:Baseline data:data inDirectory:dir error:error] &&
              [self create:Checksum data:digest(data) inDirectory:dir error:error];
    if (ok && fsync(dir)) ok = fail(error, FDBackupSyncError);
    if (ok && renameatx_np(root, path, root, folder.fileSystemRepresentation, RENAME_EXCL))
        ok = fail(error, FDBackupWriteError);
    if (!ok) {
        unlinkat(dir, Baseline.fileSystemRepresentation, 0);
        unlinkat(dir, Checksum.fileSystemRepresentation, 0);
        unlinkat(root, path, AT_REMOVEDIR);
    }
    close(dir);
    return ok;
}

- (FDBackupReceipt *)prepareBackupOfData:(NSData *)data storeName:(NSString *)storeName error:(NSError **)error {
    NSString *folder = folderName(storeName);
    if (!folder || !data.length || data.length > MaxBytes) {
        fail(error, FDBackupInvalidInput);
        return nil;
    }
    data = [data copy];
    int root = [self openRootCreating:YES];
    int dir = -1;
    @try {
        if (root < 0) { fail(error, FDBackupDirectoryError); return nil; }
        dir = openDirectory(root, folder.fileSystemRepresentation);
        if (dir < 0 && errno == ENOENT) {
            if (![self initializeFolder:folder root:root data:data error:error]) return nil;
            dir = openDirectory(root, folder.fileSystemRepresentation);
        }
        if (dir < 0) { fail(error, FDBackupDirectoryError); return nil; }
        if (fsync(root)) { fail(error, FDBackupSyncError); return nil; }
        if (![self verifyBaseline:dir]) {
            fail(error, FDBackupVerificationError);
            return nil;
        }
        NSString *uuid = NSUUID.UUID.UUIDString;
        NSString *temp = [@".pending-" stringByAppendingString:uuid];
        NSString *name = [NSString stringWithFormat:@"snapshot-%020llu-%@.csstore",
                          [self timestampMicroseconds], uuid];
        if (![self create:temp data:data inDirectory:dir error:error]) return nil;
        if (renameatx_np(dir, temp.fileSystemRepresentation, dir, name.fileSystemRepresentation, RENAME_EXCL)) {
            unlinkat(dir, temp.fileSystemRepresentation, 0);
            fail(error, FDBackupWriteError);
            return nil;
        }
        if (fsync(dir)) { fail(error, FDBackupSyncError); return nil; }
        if (![self verifyFile:name data:data inDirectory:dir]) {
            fail(error, FDBackupVerificationError);
            return nil;
        }
        NSURL *url = [_root URLByAppendingPathComponent:folder isDirectory:YES];
        FDBackupReceipt *receipt = [FDBackupReceipt new];
        receipt.baselineURL = [url URLByAppendingPathComponent:Baseline isDirectory:NO];
        receipt.snapshotURL = [url URLByAppendingPathComponent:name isDirectory:NO];
        return receipt;
    } @finally {
        if (dir >= 0) close(dir);
        if (root >= 0) close(root);
    }
}

- (BOOL)pruneSnapshotsForStoreName:(NSString *)storeName keepingURL:(NSURL *)snapshotURL error:(NSError **)error {
    NSString *folder = folderName(storeName);
    NSString *keep = snapshotURL.lastPathComponent;
    if (!folder || !snapshotName(keep) ||
        ![snapshotURL.URLByDeletingLastPathComponent isEqual:[_root URLByAppendingPathComponent:folder isDirectory:YES]])
        return fail(error, FDBackupInvalidInput);
    int root = [self openRootCreating:NO];
    if (root < 0) return fail(error, FDBackupDirectoryError);
    int dir = openDirectory(root, folder.fileSystemRepresentation);
    close(root);
    if (dir < 0) return fail(error, FDBackupDirectoryError);
    DIR *entries = fdopendir(dir);
    if (!entries) { close(dir); return fail(error, FDBackupPruneError); }
    @try {
        if (![self verifyBaseline:dir]) return fail(error, FDBackupVerificationError);
        NSMutableArray<NSString *> *names = [NSMutableArray array];
        while (YES) {
            errno = 0;
            struct dirent *entry = readdir(entries);
            if (!entry) {
                if (errno) return fail(error, FDBackupPruneError);
                break;
            }
            NSString *name = [NSString stringWithUTF8String:entry->d_name];
            if (!snapshotName(name)) continue;
            struct stat st;
            if (fstatat(dir, entry->d_name, &st, AT_SYMLINK_NOFOLLOW) || !regular(st))
                return fail(error, FDBackupPruneError);
            [names addObject:name];
        }
        if (![names containsObject:keep]) return fail(error, FDBackupPruneError);
        [names removeObject:keep];
        [names sortUsingSelector:@selector(compare:)];
        for (NSUInteger i = 0; i + 4 < names.count; i++) {
            if (unlinkat(dir, names[i].fileSystemRepresentation, 0)) return fail(error, FDBackupPruneError);
        }
        return fsync(dir) == 0 || fail(error, FDBackupSyncError);
    } @finally {
        closedir(entries);
    }
}
@end
