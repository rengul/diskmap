#import "../OverviewView.mm"
static void check(BOOL condition, NSString *message) { if (!condition) { fprintf(stderr, "FAIL: %s\n", message.UTF8String); exit(1); } }
@interface OverviewTestTarget : NSObject
@property NSInteger scans;
@end
@implementation OverviewTestTarget
- (void)startOverviewScan:(id)sender { (void)sender; self.scans++; }
@end
int main() { @autoreleasepool {
    [NSApplication sharedApplication];
    OverviewScrollView *scroll = [[OverviewScrollView alloc] initWithFrame:NSMakeRect(0, 0, 670, 450)];
    scroll.hasVerticalScroller = YES;
    OverviewView *overview = [[OverviewView alloc] initWithFrame:NSMakeRect(0, 0, 900, 650)];
    scroll.documentView = overview; [scroll tile]; [overview layoutSubtreeIfNeeded];
    check(fabs(NSWidth(overview.frame) - NSWidth(scroll.contentView.bounds)) < 0.1, @"overview fits narrow viewport");
    NSButton *scan = [overview valueForKey:@"scanButton"];
    check(NSMinX(scan.frame) >= 0 && NSMaxX(scan.frame) <= NSWidth(overview.bounds), @"scan button fits narrow viewport");
    [scroll setFrameSize:NSMakeSize(900, 700)]; [scroll tile]; [overview layoutSubtreeIfNeeded];
    check(fabs(NSWidth(overview.frame) - NSWidth(scroll.contentView.bounds)) < 0.1, @"overview fits resized viewport");
    check(NSMaxX(scan.frame) <= NSWidth(overview.bounds), @"scan button fits resized viewport");
    OverviewTestTarget *target = [OverviewTestTarget new]; overview.actionTarget = target;
    overview.snapshot = @{@"busy":@NO, @"scanned":@NO}; [scan performClick:nil];
    check(target.scans == 1, @"home scan button invokes the coordinated scan action");
    overview.snapshot = @{@"busy":@YES, @"scanned":@YES}; [scan performClick:nil];
    check(target.scans == 1 && !scan.enabled, @"home scan button is disabled during scanning");
    puts("overview resize and scan action: PASS"); return 0;
} }
