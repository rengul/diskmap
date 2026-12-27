#import <AppKit/AppKit.h>
@interface CleanController : NSWindowController <NSTableViewDataSource, NSTableViewDelegate>
@property(copy) void (^overviewDidChange)(NSDictionary *snapshot);
- (NSDictionary *)overviewSnapshot;
- (NSView *)embeddedView;
- (void)showSection:(NSInteger)section;
- (void)showSection:(NSInteger)section startScan:(BOOL)startScan;
- (void)scan:(id)sender;
- (void)scanProjects:(id)sender;
- (void)showHistory:(id)sender;
- (void)selectSafe:(id)sender;
- (void)clearSelection:(id)sender;
@end
