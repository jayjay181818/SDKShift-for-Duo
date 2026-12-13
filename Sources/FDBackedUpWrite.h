#import "FDBackupStore.h"

NS_ASSUME_NONNULL_BEGIN

/// The live-write block is unreachable until backup creation and readback succeed.
/// Rotation happens only after the block reports a verified successful write.
FOUNDATION_EXPORT BOOL FDRunBackedUpWrite(FDBackupStore *store, NSData *original, NSString *storeName,
    BOOL (^writeAndVerify)(FDBackupReceipt *receipt, NSError **error), NSError **pruningWarning, NSError **error);

NS_ASSUME_NONNULL_END
