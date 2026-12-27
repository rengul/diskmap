#import "../CleanController.mm"
static void check(BOOL condition, NSString *message) { if (!condition) { fprintf(stderr, "FAIL: %s\n", message.UTF8String); exit(1); } }
int main() { @autoreleasepool {
    NSArray *running = @[@"google chrome", @"com.openai.codex"];
    check(cacheProcessRunning(@"Chrome", running), @"Chrome recognized");
    check(cacheProcessRunning(@"Codex", running), @"Codex recognized");
    check(!cacheProcessRunning(@"unknown", running), @"unknown cache is not reported running");
    NSDictionary *chrome = cacheMetadata(@"Chrome", YES, NO);
    check([chrome[@"running"] boolValue] && [chrome[@"regenerable"] boolValue] && [chrome[@"risk"] isEqualToString:@"review"], @"running cache needs review");
    NSDictionary *apple = cacheMetadata(@"com.apple.python", NO, NO);
    check(![apple[@"regenerable"] boolValue] && [apple[@"risk"] isEqualToString:@"review"], @"Apple cache needs review");
    check([cacheMetadata(@"thirdparty", NO, NO)[@"risk"] isEqualToString:@"safe"], @"third party cache classification");
    check([cacheMetadata(@"thirdparty", NO, YES)[@"risk"] isEqualToString:@"review"], @"incomplete cache needs review");
    check(isSafeCleanupItem(@{@"risk":@"safe", @"incomplete":@NO}, NO), @"complete safe item can be selected");
    check(!isSafeCleanupItem(@{@"risk":@"safe", @"incomplete":@YES}, NO), @"incomplete item cannot be selected as safe");
    check(!isSafeCleanupItem(@{@"risk":@"safe", @"incomplete":@NO}, YES), @"protected item cannot be selected as safe");
    check(!isSafeCleanupItem(@{@"risk":@"review"}, NO), @"review item cannot be selected as safe");
    BOOL swift = NO; for (NSDictionary *rule in developerCacheRules()) if ([rule[@"path"] isEqualToString:@"Library/Caches/org.swift.swiftpm"]) swift = [rule[@"safe"] boolValue];
    check(swift, @"SwiftPM appears in developer caches");
    check(!shouldShowCandidate(@".DS_Store", kCleanupMinimumBytes * 2, NO, kCleanupMinimumBytes), @"Finder metadata excluded");
    check(!shouldShowCandidate(@"cache", kCleanupMinimumBytes - 1, NO, kCleanupMinimumBytes), @"below 10 MiB excluded");
    check(shouldShowCandidate(@"cache", kCleanupMinimumBytes, NO, kCleanupMinimumBytes), @"10 MiB boundary included");
    check(shouldShowCandidate(@"restricted", 0, YES, kCleanupMinimumBytes), @"incomplete measurement remains visible");
    check(!shouldShowCandidate(@"download.dmg", kLargeDownloadMinimumBytes - 1, NO, kLargeDownloadMinimumBytes), @"download below 25 MiB excluded");
    check(shouldShowCandidate(@"download.dmg", kLargeDownloadMinimumBytes, NO, kLargeDownloadMinimumBytes), @"download 25 MiB boundary included");
    NSFileManager *fm = NSFileManager.defaultManager;
    NSString *root = [NSTemporaryDirectory() stringByAppendingPathComponent:NSUUID.UUID.UUIDString];
    check([fm createDirectoryAtPath:[root stringByAppendingPathComponent:@"nested"] withIntermediateDirectories:YES attributes:nil error:nil], @"create fixture");
    [@"a" writeToFile:[root stringByAppendingPathComponent:@"one"] atomically:YES encoding:NSUTF8StringEncoding error:nil];
    [@"b" writeToFile:[root stringByAppendingPathComponent:@"nested/two"] atomically:YES encoding:NSUTF8StringEncoding error:nil];
    [fm createSymbolicLinkAtPath:[root stringByAppendingPathComponent:@"link"] withDestinationPath:[root stringByAppendingPathComponent:@"nested"] error:nil];
    BOOL incomplete = NO; CleanupFileStats stats; sizeAtURL([NSURL fileURLWithPath:root], &incomplete, &stats);
    check(!incomplete && stats.fileCount == 2 && stats.newest > 0, @"count regular files without following symlinks and report modification time");
    [fm removeItemAtPath:root error:nil];
    puts("cleanup classification and file statistics: PASS"); return 0;
} }
