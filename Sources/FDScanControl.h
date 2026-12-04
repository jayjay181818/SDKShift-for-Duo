#import <Foundation/Foundation.h>
NS_ASSUME_NONNULL_BEGIN
/// Cooperative deadline/cancellation for inventory reads, never database writes.
@interface FDScanControl : NSObject
- (instancetype)initWithTimeout:(NSTimeInterval)timeout
                  cancellation:(BOOL (^)(void))cancellation NS_SWIFT_NAME(init(timeout:cancellation:));
@property (nonatomic, readonly) BOOL cancelled;
@end
NS_ASSUME_NONNULL_END
