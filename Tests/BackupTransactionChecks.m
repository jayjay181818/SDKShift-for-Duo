#import "../Sources/FDBackedUpWrite.h"
#include <assert.h>

@interface TransactionStore : FDBackupStore
@property BOOL rejectBackup;
@property BOOL rejectPrune;
@property NSUInteger pruningCalls;
@end
@implementation TransactionStore
- (FDBackupReceipt *)prepareBackupOfData:(NSData *)data storeName:(NSString *)storeName error:(NSError **)error {
    if (self.rejectBackup) {
        if (error) *error = [NSError errorWithDomain:FDBackupErrorDomain code:FDBackupWriteError userInfo:nil];
        return nil;
    }
    return [super prepareBackupOfData:data storeName:storeName error:error];
}
- (BOOL)pruneSnapshotsForStoreName:(NSString *)storeName keepingURL:(NSURL *)url error:(NSError **)error {
    self.pruningCalls += 1;
    if (self.rejectPrune) {
        if (error) *error = [NSError errorWithDomain:FDBackupErrorDomain code:FDBackupPruneError userInfo:nil];
        return NO;
    }
    return [super pruneSnapshotsForStoreName:storeName keepingURL:url error:error];
}
@end

int main(void) {
    @autoreleasepool {
        NSURL *folder = [NSURL fileURLWithPath:[NSTemporaryDirectory() stringByAppendingPathComponent:NSUUID.UUID.UUIDString] isDirectory:YES];
        assert([NSFileManager.defaultManager createDirectoryAtURL:folder withIntermediateDirectories:NO attributes:nil error:nil]);
        NSURL *live = [folder URLByAppendingPathComponent:@"test-live-store"];
        NSData *original = [@"original fixture bytes" dataUsingEncoding:NSUTF8StringEncoding];
        NSData *candidate = [@"candidate fixture bytes" dataUsingEncoding:NSUTF8StringEncoding];
        assert([original writeToURL:live atomically:YES]);
        TransactionStore *store = [[TransactionStore alloc] initWithDirectoryURL:[folder URLByAppendingPathComponent:@"Backups"]];
        __block NSUInteger writes = 0;
        BOOL (^write)(FDBackupReceipt *, NSError **) = ^BOOL(FDBackupReceipt *receipt, NSError **error) {
            writes += 1;
            assert([original isEqual:[NSData dataWithContentsOfURL:receipt.snapshotURL]]);
            assert([original isEqual:[NSData dataWithContentsOfURL:receipt.baselineURL]]);
            return [candidate writeToURL:live options:NSDataWritingAtomic error:error];
        };
        NSError *error = nil, *warning = nil;
        store.rejectBackup = YES;
        assert(!FDRunBackedUpWrite(store, original, @"test.csstore", write, &warning, &error));
        assert(writes == 0 && store.pruningCalls == 0 && error && !warning);
        assert([original isEqual:[NSData dataWithContentsOfURL:live]]);
        store.rejectBackup = NO; error = nil;
        assert(!FDRunBackedUpWrite(store, original, @"test.csstore", ^BOOL(FDBackupReceipt *receipt, NSError **writeError) {
            (void)receipt; (void)writeError;
            writes += 1;
            assert([candidate writeToURL:live atomically:YES]);
            assert([original writeToURL:live atomically:YES]);
            return NO; // Simulate a failed verification and rollback.
        }, &warning, &error));
        assert(error && !warning && store.pruningCalls == 0 && writes == 1);
        assert([original isEqual:[NSData dataWithContentsOfURL:live]]);
        error = nil;
        assert(FDRunBackedUpWrite(store, original, @"test.csstore", write, &warning, &error));
        assert(writes == 2 && store.pruningCalls == 1 && !warning);
        assert([candidate isEqual:[NSData dataWithContentsOfURL:live]]);
        assert([original writeToURL:live atomically:YES]);
        store.rejectPrune = YES;
        assert(FDRunBackedUpWrite(store, original, @"test.csstore", write, &warning, &error));
        assert(warning && writes == 3 && store.pruningCalls == 2);
        assert([candidate isEqual:[NSData dataWithContentsOfURL:live]]);
        assert([NSFileManager.defaultManager removeItemAtURL:folder error:nil]);
        puts("PASS: verified backup gates live writes; failed writes never prune; successful writes survive a pruning warning");
    }
    return 0;
}
