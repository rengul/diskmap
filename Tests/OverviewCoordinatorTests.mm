#define main DiskMapApplicationEntryPoint
#import "../UI.mm"
#undef main

static void check(BOOL condition, NSString *message) { if (!condition) { fprintf(stderr, "FAIL: %s\n", message.UTF8String); exit(1); } }
@interface FakeCleanupController : CleanController
@property(nonatomic) NSInteger calls;
@property(nonatomic) BOOL simulatedBusy;
@end
@implementation FakeCleanupController
- (void)scan:(id)sender { (void)sender; self.calls++; self.simulatedBusy = YES; }
- (NSDictionary *)overviewSnapshot { return @{@"busy":@(self.simulatedBusy), @"scanned":@NO}; }
@end
@interface FakeOverviewDelegate : AppDelegate
@property(nonatomic) NSInteger mapCalls;
@property(nonatomic) BOOL mapWasRevealed;
@end
@implementation FakeOverviewDelegate
- (void)startDiskMapScanRevealing:(BOOL)reveal {
    self.mapCalls++; self.mapWasRevealed = reveal; self.diskScanState = @"scanning";
    self.diskScanPath = self.selectedPath; self.scanTask = [NSTask new];
}
@end
int main() { @autoreleasepool {
    [NSApplication sharedApplication];
    FakeOverviewDelegate *delegate = [FakeOverviewDelegate new]; FakeCleanupController *clean = [FakeCleanupController new];
    delegate.cleanController = clean; delegate.selectedPath = @"/tmp"; delegate.selectedSection = 0;
    [delegate startOverviewScan:nil];
    check(delegate.mapCalls == 1 && clean.calls == 1, @"home starts both existing scans");
    check(!delegate.mapWasRevealed && delegate.selectedSection == 0, @"home remains visible while map scans");
    NSDictionary *snapshot = [delegate combinedOverviewSnapshot];
    check([snapshot[@"busy"] boolValue] && [snapshot[@"mapBusy"] boolValue] && [snapshot[@"cleanupBusy"] boolValue], @"both scan states appear in snapshot");
    check([snapshot[@"mapPath"] isEqualToString:@"/tmp"], @"map scan uses the chosen path");
    [delegate startOverviewScan:nil]; check(delegate.mapCalls == 1 && clean.calls == 1, @"running scans are not restarted");
    delegate.scanTask = nil; clean.simulatedBusy = NO; delegate.diskScanState = @"partial";
    snapshot = [delegate combinedOverviewSnapshot];
    check(![snapshot[@"busy"] boolValue] && [snapshot[@"mapState"] isEqualToString:@"partial"], @"partial map state retained after scans");
    puts("overview coordinated scans: PASS"); return 0;
} }
