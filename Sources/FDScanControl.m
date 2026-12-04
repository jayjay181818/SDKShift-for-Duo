#import "FDScanControl.h"
#include <math.h>

@implementation FDScanControl {
    NSTimeInterval _deadline;
    BOOL (^_cancellation)(void);
}
- (instancetype)initWithTimeout:(NSTimeInterval)timeout cancellation:(BOOL (^)(void))cancellation {
    if ((self = [super init])) {
        _deadline = NSProcessInfo.processInfo.systemUptime + (isfinite(timeout) ? MAX(0, MIN(timeout, 25)) : 0);
        _cancellation = [cancellation copy];
    }
    return self;
}
- (BOOL)cancelled {
    return NSProcessInfo.processInfo.systemUptime >= _deadline || (_cancellation && _cancellation());
}
@end
