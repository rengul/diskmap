#import <AppKit/AppKit.h>

@interface OverviewScrollView : NSScrollView
@end

@interface OverviewView : NSView
@property(nonatomic, copy) NSDictionary *snapshot;
@property(nonatomic, weak) id actionTarget;
- (void)refreshVolume;
@end
