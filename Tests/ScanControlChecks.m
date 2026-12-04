#import "../Sources/FDScanControl.h"
#include <assert.h>
#include <math.h>
int main(void) {
    @autoreleasepool {
        __block BOOL stop = NO;
        FDScanControl *active = [[FDScanControl alloc] initWithTimeout:20 cancellation:^BOOL { return stop; }];
        assert(!active.cancelled);
        stop = YES;
        assert(active.cancelled);
        FDScanControl *expired = [[FDScanControl alloc] initWithTimeout:0 cancellation:^BOOL { return NO; }];
        assert(expired.cancelled);
        FDScanControl *invalid = [[FDScanControl alloc] initWithTimeout:NAN cancellation:^BOOL { return NO; }];
        assert(invalid.cancelled);
        puts("PASS: Objective-C scan cancellation, deadline and invalid timeout handling");
    }
}
