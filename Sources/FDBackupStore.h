#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

FOUNDATION_EXPORT NSErrorDomain const FDBackupErrorDomain;
typedef NS_ERROR_ENUM(FDBackupErrorDomain, FDBackupError) {
    FDBackupInvalidInput = 1,
    FDBackupDirectoryError,
    FDBackupWriteError,
    FDBackupSyncError,
    FDBackupVerificationError,
    FDBackupPruneError,
};

@interface FDBackupReceipt : NSObject
@property(nonatomic, readonly) NSURL *baselineURL;
@property(nonatomic, readonly) NSURL *snapshotURL;
@end

@interface FDBackupStore : NSObject
- (instancetype)initWithDirectoryURL:(NSURL *)directoryURL;
/// Baseline means first verified bytes seen by this store, not necessarily original SDK data.
- (nullable FDBackupReceipt *)prepareBackupOfData:(NSData *)data storeName:(NSString *)storeName error:(NSError **)error;
/// Call only after the live write has been verified. The protected snapshot counts toward five.
- (BOOL)pruneSnapshotsForStoreName:(NSString *)storeName keepingURL:(NSURL *)snapshotURL error:(NSError **)error;
@end

NS_ASSUME_NONNULL_END
