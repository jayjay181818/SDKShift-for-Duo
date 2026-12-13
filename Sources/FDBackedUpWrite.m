#import "FDBackedUpWrite.h"

BOOL FDRunBackedUpWrite(FDBackupStore *store, NSData *original, NSString *storeName,
    BOOL (^writeAndVerify)(FDBackupReceipt *, NSError **), NSError **pruningWarning, NSError **error) {
    if (pruningWarning) *pruningWarning = nil;
    NSError *failure = nil;
    FDBackupReceipt *receipt = [store prepareBackupOfData:original storeName:storeName error:&failure];
    if (!receipt) {
        if (error) *error = failure ?: [NSError errorWithDomain:@"SDKShift.BackupWrite" code:1 userInfo:nil];
        return NO;
    }
    failure = nil;
    if (!writeAndVerify(receipt, &failure)) {
        if (error) *error = failure ?: [NSError errorWithDomain:@"SDKShift.BackupWrite" code:1
                                                    userInfo:@{NSLocalizedDescriptionKey: @"The write could not be verified."}];
        return NO;
    }
    NSError *warning = nil;
    if (![store pruneSnapshotsForStoreName:storeName keepingURL:receipt.snapshotURL error:&warning] && pruningWarning) {
        *pruningWarning = warning ?: [NSError errorWithDomain:@"SDKShift.BackupWrite" code:2 userInfo:nil];
    }
    return YES;
}
