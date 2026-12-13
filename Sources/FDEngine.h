#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import "FDScanControl.h"
#import "FDStoreParser.h"

NS_ASSUME_NONNULL_BEGIN

extern NSString * _Nullable FDAppGroup;  // Resolved at launch from the signed entitlements.
extern NSErrorDomain const FDErrorDomain;

@interface FDEngine : NSObject
@property (class, nonatomic, readonly) FDEngine *shared;
@property (nonatomic, readonly, nullable) NSString *storePath;
@property (nonatomic, readonly) NSString *lastLog;

/// Grants access to the lsd cache with worse_query, reads and parses every user app.
- (nullable NSArray<FDAppRecord *> *)loadApps:(NSError **)error;
/// Background reads use the previously discovered cache path and skip expensive discovery.
- (nullable NSArray<FDAppRecord *> *)loadAppsWithControl:(nullable FDScanControl *)control
                                                error:(NSError **)error NS_SWIFT_NAME(loadApps(control:));

/// bundleID -> @[major, minor, patch]. Writes only the SDK fields of those records
/// (and the store checksum), verifies the result, and returns a human-readable summary.
- (nullable NSString *)applyVersions:(NSDictionary<NSString *, NSArray<NSNumber *> *> *)versions
                              dryRun:(BOOL)dryRun
                               error:(NSError **)error;

/// Read-only: copies the active store into Documents/Diagnostics with a layout report.
- (nullable NSString *)exportDiagnostics:(NSError **)error;

/// Read the selected app's SDK from a user-selected backup without writing the live cache.
- (nullable NSArray<NSNumber *> *)backupSDKAtURL:(NSURL *)url
                                      bundleID:(NSString *)bundleID
                                         error:(NSError **)error NS_SWIFT_NAME(backupSDK(at:bundleID:));

+ (NSString *)deviceModel;
@end

NS_ASSUME_NONNULL_END
