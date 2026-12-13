#import <Foundation/Foundation.h>
#import "FDScanControl.h"

NS_ASSUME_NONNULL_BEGIN

@interface FDAppRecord : NSObject
@property (nonatomic, copy) NSString *bundleID;
@property (nonatomic, copy) NSString *name;
@property (nonatomic, copy) NSString *signer;
@property (nonatomic, copy) NSString *containerUUID;
@property (nonatomic, copy) NSString *bundleName;
@property (nonatomic) NSUInteger sdkOffset;
@property (nonatomic) NSInteger sdkMajor;
@property (nonatomic) NSInteger sdkMinor;
@property (nonatomic) NSInteger sdkPatch;
/// Optional evidence from a directly readable installed bundle; no additional sandbox grants.
@property (nonatomic, strong, nullable) NSNumber *buildSDK;
@property (nonatomic, copy, nullable) NSString *appVersion;
@property (nonatomic, copy, nullable) NSString *appBuild;
@property (nonatomic, readonly) BOOL storeSigned;
@end

FOUNDATION_EXPORT NSArray<FDAppRecord *> * _Nullable FDParseApps(NSData *store, NSMutableString *log, FDScanControl * _Nullable control);
/// Read-only recovery evidence; no cache access or system writes.
FOUNDATION_EXPORT NSArray<NSNumber *> * _Nullable FDBackupSDKVersion(NSData *data, NSString *bundleID, NSError **error);
FOUNDATION_EXPORT NSArray<NSNumber *> * _Nullable FDReadBackupSDKVersion(NSURL *url, NSString *bundleID, NSError **error);

NS_ASSUME_NONNULL_END
