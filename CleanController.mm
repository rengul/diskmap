#import "CleanController.h"
#import <sys/stat.h>

static NSString *L(NSString *en, NSString *it) {
    return [[NSLocale preferredLanguages].firstObject hasPrefix:@"it"] ? it : en;
}

@interface CleanupPathButton : NSButton
@property(copy) NSString *itemPath;
@end
@implementation CleanupPathButton
@end

static NSView *CleanupBadge(NSString *text, NSColor *color, CGFloat x, CGFloat y) {
    NSDictionary *attributes = @{NSFontAttributeName:[NSFont systemFontOfSize:9 weight:NSFontWeightBold]};
    CGFloat width = ceil([text sizeWithAttributes:attributes].width) + 14;
    NSView *badge = [[NSView alloc] initWithFrame:NSMakeRect(x, y, width, 16)]; badge.wantsLayer = YES; badge.layer.cornerRadius = 8; badge.layer.backgroundColor = [color colorWithAlphaComponent:0.16].CGColor; badge.layer.borderColor = [color colorWithAlphaComponent:0.3].CGColor; badge.layer.borderWidth = 0.6;
    NSTextField *label = [NSTextField labelWithString:text]; label.font = attributes[NSFontAttributeName]; label.textColor = color; label.alignment = NSTextAlignmentCenter; label.frame = NSMakeRect(0, 2, width, 12); [badge addSubview:label]; return badge;
}

@interface CleanupTrashButton : NSButton
@end
@implementation CleanupTrashButton
- (void)drawRect:(NSRect)dirtyRect {
    if (self.enabled) { [super drawRect:dirtyRect]; return; }
    NSBezierPath *shape = [NSBezierPath bezierPathWithRoundedRect:NSInsetRect(self.bounds, 0.5, 1.5) xRadius:8 yRadius:8];
    [[NSColor colorWithRed:0.13 green:0.17 blue:0.19 alpha:1] setFill]; [shape fill];
    [[NSColor colorWithRed:0.24 green:0.31 blue:0.32 alpha:1] setStroke]; shape.lineWidth = 1; [shape stroke];
    NSDictionary *attributes = @{NSFontAttributeName: [NSFont systemFontOfSize:12 weight:NSFontWeightSemibold], NSForegroundColorAttributeName:[NSColor colorWithRed:0.56 green:0.63 blue:0.64 alpha:1]};
    NSSize size = [self.title sizeWithAttributes:attributes];
    [self.title drawAtPoint:NSMakePoint((NSWidth(self.bounds)-size.width)/2, (NSHeight(self.bounds)-size.height)/2) withAttributes:attributes];
}
@end

@interface CleanController ()
@property NSTableView *table;
@property NSSearchField *search;
@property NSTextField *selectionLabel;
@property NSMutableArray<NSDictionary *> *displayRows;
@property NSMutableSet<NSString *> *selectedPaths;
@property NSTextField *status;
@property NSButton *scanButton;
@property NSButton *selectSafeButton;
@property NSButton *clearSelectionButton;
@property NSButton *trashButton;
@property NSMutableArray<NSDictionary *> *items;
@property NSMutableArray<NSDictionary *> *visibleItems;
@property NSInteger filterIndex;
@property NSArray<NSButton *> *categoryButtons;
@property NSStackView *categoryStack;
@property NSTextField *emptyLabel;
@property NSTextField *pageTitle;
@property NSTextField *pageSubtitle;
@property NSButton *globalButton;
@property NSButton *installButton;
@property NSMutableSet<NSString *> *keptPaths;
@property BOOL busy;
@property BOOL didScan;
@end

static BOOL CleanupPathIsKept(NSString *path, NSSet<NSString *> *keptPaths) {
    for (NSString *kept in keptPaths) if ([path isEqualToString:kept] || [path hasPrefix:[kept stringByAppendingString:@"/"]] || [kept hasPrefix:[path stringByAppendingString:@"/"]]) return YES;
    return NO;
}
static NSDictionary *CleanupOverviewSnapshot(NSArray<NSDictionary *> *items, NSSet<NSString *> *keptPaths, NSArray<NSDictionary *> *history, BOOL scanned, BOOL busy) {
    unsigned long long safe = 0, review = 0, protectedBytes = 0, moved = 0;
    NSMutableDictionary *categories = [NSMutableDictionary dictionary];
    for (NSDictionary *item in items) {
        unsigned long long bytes = [item[@"bytes"] unsignedLongLongValue]; NSString *path = item[@"path"] ?: @"";
        if (CleanupPathIsKept(path, keptPaths)) { protectedBytes += bytes; continue; }
        if ([item[@"risk"] isEqualToString:@"safe"] && ![item[@"incomplete"] boolValue]) safe += bytes; else review += bytes;
        NSString *category = item[@"category"] ?: @""; NSString *key = @"other";
        if ([category isEqualToString:L(@"App caches", @"Cache applicazioni")] || [category isEqualToString:L(@"Logs", @"Log")]) key = @"cache";
        else if ([category isEqualToString:L(@"Developer artifacts", @"File di sviluppo")] || [category isEqualToString:L(@"Archives — review", @"Archivi — da verificare")]) key = @"dev";
        else if ([category isEqualToString:L(@"Project artifacts", @"File di progetto")]) key = @"project";
        else if ([item[@"fvm"] boolValue]) key = @"flutter";
        else if ([category isEqualToString:L(@"Virtual machines — review", @"Macchine virtuali — verifica")] || [category isEqualToString:L(@"Simulators — review", @"Simulatori — verifica")]) key = @"vm";
        else if ([category isEqualToString:L(@"Downloads", @"Download")]) key = @"downloads";
        NSDictionary *old = categories[key] ?: @{}; categories[key] = @{@"bytes":@([old[@"bytes"] unsignedLongLongValue] + bytes), @"count":@([old[@"count"] unsignedIntegerValue] + 1)};
    }
    for (NSDictionary *entry in history) moved += [entry[@"bytes"] unsignedLongLongValue];
    return @{@"safe":@(safe), @"review":@(review), @"protected":@(protectedBytes), @"history":@(moved), @"categories":categories, @"scanned":@(scanned), @"busy":@(busy)};
}

@implementation CleanController
- (instancetype)init {
    self = [super initWithWindow:[[NSWindow alloc] initWithContentRect:NSMakeRect(0,0,850,500) styleMask:NSWindowStyleMaskTitled|NSWindowStyleMaskClosable|NSWindowStyleMaskResizable backing:NSBackingStoreBuffered defer:NO]];
    if (!self) return nil;
    self.window.title = L(@"Cleanup and Flutter versions", @"Pulizia e versioni Flutter");
    self.window.minSize = NSMakeSize(780, 420);
    [self.window center];
    NSView *view = self.window.contentView;
    NSTextField *title = [NSTextField labelWithString:L(@"Smart Cleanup", @"Pulizia intelligente")];
    self.pageTitle = title;
    title.font = [NSFont systemFontOfSize:24 weight:NSFontWeightBold];
    NSTextField *subtitle = [NSTextField labelWithString:L(@"Review items before moving them to the Trash.", @"Controlla gli elementi prima di spostarli nel Cestino.")];
    self.pageSubtitle = subtitle;
    subtitle.textColor = NSColor.secondaryLabelColor; subtitle.font = [NSFont systemFontOfSize:12];
    self.search = [NSSearchField new]; self.search.placeholderString = L(@"Filter by name or path…", @"Cerca nome o percorso…");
    self.search.target = self; self.search.action = @selector(applyFilter:); self.search.sendsSearchStringImmediately = YES;
    self.scanButton = [NSButton buttonWithTitle:L(@"Scan", @"Analizza") target:self action:@selector(scan:)];
    self.trashButton = [CleanupTrashButton new]; self.trashButton.title = L(@"Move to Trash…", @"Sposta nel Cestino…"); self.trashButton.target = self; self.trashButton.action = @selector(trash:); self.trashButton.bezelStyle = NSBezelStyleRounded;
    self.trashButton.bezelColor = NSColor.systemTealColor;
    self.status = [NSTextField labelWithString:L(@"Review each item before removing it.", @"Controlla ogni elemento prima di rimuoverlo.")];
    self.status.textColor = NSColor.secondaryLabelColor; self.status.font = [NSFont systemFontOfSize:11]; self.status.lineBreakMode = NSLineBreakByTruncatingTail;
    self.selectionLabel = [NSTextField labelWithString:@""]; self.selectionLabel.font = [NSFont systemFontOfSize:12 weight:NSFontWeightSemibold];
    NSScrollView *categoryScroll = [NSScrollView new]; categoryScroll.drawsBackground = NO; categoryScroll.hasHorizontalScroller = YES; categoryScroll.autohidesScrollers = YES; categoryScroll.borderType = NSNoBorder;
    NSStackView *categoryStack = [NSStackView new]; categoryStack.orientation = NSUserInterfaceLayoutOrientationHorizontal; categoryStack.spacing = 6; categoryStack.edgeInsets = NSEdgeInsetsMake(1, 0, 1, 0);
    NSArray *names = @[L(@"All", @"Tutti"), @"Flutter", L(@"Downloads", @"Download"), L(@"Protected", @"Protetti"), L(@"Caches", @"Cache"), L(@"Developer", @"Sviluppo"), L(@"Projects", @"Progetti"), L(@"VMs", @"VM"), L(@"Safe", @"Sicuri"), L(@"Review", @"Verifica")];
    NSMutableArray *buttons = [NSMutableArray array];
    for (NSNumber *number in @[@0, @4, @5, @6, @1, @7, @2, @3, @8, @9]) { NSInteger i = number.integerValue; NSButton *button = [NSButton buttonWithTitle:names[i] target:self action:@selector(selectCategory:)]; button.tag = i; button.bordered = NO; button.wantsLayer = YES; button.layer.cornerRadius = 13; button.font = [NSFont systemFontOfSize:11 weight:NSFontWeightSemibold]; [button setContentHuggingPriority:NSLayoutPriorityRequired forOrientation:NSLayoutConstraintOrientationHorizontal]; [categoryStack addArrangedSubview:button]; [button.widthAnchor constraintGreaterThanOrEqualToConstant:62].active = YES; [button.heightAnchor constraintEqualToConstant:27].active = YES; [buttons addObject:button]; }
    self.categoryButtons = buttons; self.categoryStack = categoryStack; categoryScroll.documentView = categoryStack;
    [categoryStack.heightAnchor constraintEqualToConstant:29].active = YES;
    self.selectSafeButton = [NSButton buttonWithTitle:L(@"Select all safe", @"Seleziona tutti i sicuri") target:self action:@selector(selectSafe:)];
    self.selectSafeButton.bordered = NO; self.selectSafeButton.font = [NSFont systemFontOfSize:11 weight:NSFontWeightSemibold]; self.selectSafeButton.contentTintColor = [NSColor colorWithRed:0.14 green:0.77 blue:0.61 alpha:1];
    self.selectSafeButton.toolTip = L(@"Select safe items in all categories, including those hidden by filters.", @"Seleziona gli elementi sicuri in tutte le categorie, anche se nascosti dai filtri.");
    self.clearSelectionButton = [NSButton buttonWithTitle:L(@"Clear selection", @"Deseleziona") target:self action:@selector(clearSelection:)];
    self.clearSelectionButton.bordered = NO; self.clearSelectionButton.font = [NSFont systemFontOfSize:11 weight:NSFontWeightSemibold]; self.clearSelectionButton.contentTintColor = NSColor.secondaryLabelColor;
    NSStackView *selectionActions = [NSStackView stackViewWithViews:@[self.selectSafeButton, self.clearSelectionButton]];
    selectionActions.orientation = NSUserInterfaceLayoutOrientationHorizontal; selectionActions.spacing = 14; selectionActions.alignment = NSLayoutAttributeCenterY;
    self.globalButton = [NSButton buttonWithTitle:L(@"Set FVM global", @"Imposta FVM globale") target:self action:@selector(setGlobal:)];
    self.installButton = [NSButton buttonWithTitle:L(@"Install Flutter…", @"Installa Flutter…") target:self action:@selector(installVersion:)];
    NSStackView *actions = [NSStackView stackViewWithViews:@[self.globalButton, self.installButton]];
    actions.orientation = NSUserInterfaceLayoutOrientationHorizontal; actions.spacing = 8; actions.alignment = NSLayoutAttributeCenterY;
    self.globalButton.hidden = YES; self.installButton.hidden = YES;
    NSScrollView *scroll = [NSScrollView new]; scroll.hasVerticalScroller = YES; scroll.drawsBackground = NO; scroll.borderType = NSNoBorder;
    self.table = [NSTableView new]; self.table.delegate = self; self.table.dataSource = self; self.table.headerView = nil;
    self.table.backgroundColor = NSColor.clearColor; self.table.selectionHighlightStyle = NSTableViewSelectionHighlightStyleNone;
    self.table.intercellSpacing = NSMakeSize(0, 0); self.table.columnAutoresizingStyle = NSTableViewUniformColumnAutoresizingStyle;
    NSTableColumn *column = [[NSTableColumn alloc] initWithIdentifier:@"card"]; column.resizingMask = NSTableColumnAutoresizingMask; [self.table addTableColumn:column];
    scroll.documentView = self.table;
    NSView *footer = [NSView new]; footer.wantsLayer = YES; footer.layer.cornerRadius = 10;
    footer.layer.backgroundColor = [NSColor colorWithRed:0.075 green:0.09 blue:0.105 alpha:1].CGColor;
    footer.layer.borderColor = [NSColor colorWithRed:0.16 green:0.19 blue:0.21 alpha:1].CGColor; footer.layer.borderWidth = 1;
    for (NSView *child in @[self.status, self.selectionLabel, self.trashButton]) { child.translatesAutoresizingMaskIntoConstraints = NO; [footer addSubview:child]; }
    self.emptyLabel = [NSTextField labelWithString:@""]; self.emptyLabel.alignment = NSTextAlignmentCenter; self.emptyLabel.textColor = NSColor.secondaryLabelColor; self.emptyLabel.font = [NSFont systemFontOfSize:13]; self.emptyLabel.hidden = YES; self.emptyLabel.translatesAutoresizingMaskIntoConstraints = NO; [view addSubview:self.emptyLabel positioned:NSWindowAbove relativeTo:nil];
    for (NSView *v in @[title, subtitle, self.search, footer, categoryScroll, selectionActions, actions, scroll]) { v.translatesAutoresizingMaskIntoConstraints = NO; [view addSubview:v]; }
    [view addSubview:self.emptyLabel positioned:NSWindowAbove relativeTo:scroll];
    [NSLayoutConstraint activateConstraints:@[
        [title.leadingAnchor constraintEqualToAnchor:view.leadingAnchor constant:24], [title.topAnchor constraintEqualToAnchor:view.topAnchor constant:16],
        [subtitle.leadingAnchor constraintEqualToAnchor:title.leadingAnchor], [subtitle.topAnchor constraintEqualToAnchor:title.bottomAnchor constant:3],
        [self.search.trailingAnchor constraintEqualToAnchor:view.trailingAnchor constant:-24], [self.search.centerYAnchor constraintEqualToAnchor:title.centerYAnchor], [self.search.widthAnchor constraintEqualToConstant:200],
        [categoryScroll.leadingAnchor constraintEqualToAnchor:title.leadingAnchor], [categoryScroll.trailingAnchor constraintEqualToAnchor:view.trailingAnchor constant:-24], [categoryScroll.topAnchor constraintEqualToAnchor:subtitle.bottomAnchor constant:12], [categoryScroll.heightAnchor constraintEqualToConstant:32],
        [selectionActions.leadingAnchor constraintEqualToAnchor:title.leadingAnchor], [selectionActions.topAnchor constraintEqualToAnchor:categoryScroll.bottomAnchor constant:8],
        [actions.leadingAnchor constraintEqualToAnchor:title.leadingAnchor], [actions.topAnchor constraintEqualToAnchor:selectionActions.bottomAnchor constant:8],
        [actions.trailingAnchor constraintLessThanOrEqualToAnchor:view.trailingAnchor constant:-24],
        [self.emptyLabel.centerXAnchor constraintEqualToAnchor:scroll.centerXAnchor], [self.emptyLabel.centerYAnchor constraintEqualToAnchor:scroll.centerYAnchor],
        [scroll.leadingAnchor constraintEqualToAnchor:title.leadingAnchor], [scroll.trailingAnchor constraintEqualToAnchor:view.trailingAnchor constant:-24], [scroll.topAnchor constraintEqualToAnchor:actions.bottomAnchor constant:12],
        [footer.leadingAnchor constraintEqualToAnchor:title.leadingAnchor], [footer.trailingAnchor constraintEqualToAnchor:view.trailingAnchor constant:-24], [footer.bottomAnchor constraintEqualToAnchor:view.bottomAnchor constant:-14], [footer.heightAnchor constraintEqualToConstant:62],
        [scroll.bottomAnchor constraintEqualToAnchor:footer.topAnchor constant:-10],
        [self.selectionLabel.leadingAnchor constraintEqualToAnchor:footer.leadingAnchor constant:16], [self.selectionLabel.topAnchor constraintEqualToAnchor:footer.topAnchor constant:11],
        [self.selectionLabel.trailingAnchor constraintLessThanOrEqualToAnchor:self.trashButton.leadingAnchor constant:-12],
        [self.status.leadingAnchor constraintEqualToAnchor:self.selectionLabel.leadingAnchor], [self.status.topAnchor constraintEqualToAnchor:self.selectionLabel.bottomAnchor constant:4], [self.status.trailingAnchor constraintLessThanOrEqualToAnchor:self.trashButton.leadingAnchor constant:-12],
        [self.trashButton.trailingAnchor constraintEqualToAnchor:footer.trailingAnchor constant:-12], [self.trashButton.centerYAnchor constraintEqualToAnchor:footer.centerYAnchor], [self.trashButton.widthAnchor constraintGreaterThanOrEqualToConstant:165], [self.trashButton.heightAnchor constraintEqualToConstant:32]
    ]];
    self.items = [NSMutableArray array]; self.visibleItems = [NSMutableArray array]; self.displayRows = [NSMutableArray array]; self.selectedPaths = [NSMutableSet set];
    self.keptPaths = [NSMutableSet setWithArray:[[NSUserDefaults standardUserDefaults] arrayForKey:@"cleanupKeptPaths"] ?: @[]];
    return self;
}
- (NSView *)embeddedView {
    NSView *view = self.window.contentView;
    self.window.contentView = [NSView new];
    return view;
}
- (void)showSection:(NSInteger)section { [self showSection:section startScan:YES]; }
- (void)showSection:(NSInteger)section startScan:(BOOL)startScan {
    BOOL flutter = section == 1;
    self.globalButton.hidden = !flutter; self.installButton.hidden = !flutter;
    self.pageTitle.stringValue = flutter ? @"Flutter / FVM" : (section == 3 ? L(@"Protected items", @"Elementi protetti") : L(@"Smart Cleanup", @"Pulizia intelligente"));
    self.pageSubtitle.stringValue = flutter ? L(@"Review and manage installed Flutter versions.", @"Controlla e gestisci le versioni Flutter installate.") : L(@"Review items before moving them to the Trash.", @"Controlla gli elementi prima di spostarli nel Cestino.");
    self.filterIndex = section;
    [self applyFilter:nil];
    if (startScan && !self.didScan && !self.busy) { self.didScan = YES; [self scan:nil]; }
}

// Symlinks are never traversed, including candidate roots. Incomplete sizes are marked.
struct CleanupFileStats { unsigned long long fileCount = 0; time_t newest = 0; };
static unsigned long long sizeAtURL(NSURL *url, BOOL *incomplete, CleanupFileStats *stats = nullptr) {
    NSFileManager *fm = NSFileManager.defaultManager;
    struct stat root;
    if (lstat(url.fileSystemRepresentation, &root) != 0 || S_ISLNK(root.st_mode)) { *incomplete = YES; return 0; }
    if (stats) { stats->newest = root.st_mtime; if (S_ISREG(root.st_mode)) stats->fileCount++; }
    unsigned long long size = (unsigned long long)root.st_blocks * 512;
    if (!S_ISDIR(root.st_mode)) return size;
    NSDirectoryEnumerator *enumerator = [fm enumeratorAtURL:url includingPropertiesForKeys:nil options:0 errorHandler:^BOOL(NSURL *u, NSError *e) { (void)u; (void)e; *incomplete = YES; return YES; }];
    if (!enumerator) { *incomplete = YES; return size; }
    for (NSURL *child in enumerator) {
        struct stat st; if (lstat(child.fileSystemRepresentation, &st) != 0) { *incomplete = YES; continue; }
        size += (unsigned long long)st.st_blocks * 512;
        if (stats && !S_ISLNK(st.st_mode)) { if (S_ISREG(st.st_mode)) stats->fileCount++; if (st.st_mtime > stats->newest) stats->newest = st.st_mtime; }
    }
    return size;
}
// Risk is advisory: a cache can contain data an app has not yet recreated.
static BOOL cacheProcessRunning(NSString *cacheName, NSArray<NSString *> *runningNames) {
    NSString *key = cacheName.lowercaseString;
    NSArray *needles = nil;
    if ([key containsString:@"chrome"]) needles = @[@"google chrome", @"com.google.chrome"];
    else if ([key containsString:@"codex"]) needles = @[@"codex", @"com.openai.codex"];
    else if ([key containsString:@"spotify"]) needles = @[@"spotify"];
    else if ([key containsString:@"jetbrains"]) needles = @[@"pycharm", @"intellij", @"webstorm", @"goland", @"clion", @"rider"];
    else if ([key containsString:@"gemini"]) needles = @[@"gemini"];
    else if ([key containsString:@"opencode"]) needles = @[@"opencode"];
    else if ([key isEqualToString:@"code"] || [key containsString:@"vscode"]) needles = @[@"visual studio code", @"com.microsoft.vscode"];
    for (NSString *running in runningNames) for (NSString *needle in needles) if ([running.lowercaseString containsString:needle]) return YES;
    return NO;
}
static NSDictionary *cacheMetadata(NSString *name, BOOL running, BOOL incomplete) {
    BOOL apple = [name hasPrefix:@"com.apple."] || [name isEqualToString:@"GeoServices"] || [name isEqualToString:@"CloudKit"];
    BOOL review = apple || running || incomplete;
    NSString *reason = incomplete ? L(@"Some files could not be read; review the item.", @"Alcuni file non sono leggibili; verifica l'elemento.") : (running ? L(@"Associated app appears to be running; close it before cleaning.", @"L'app associata sembra in esecuzione; chiudila prima della pulizia.") : (apple ? L(@"macOS manages this system cache; review before removing it.", @"Cache di sistema gestita da macOS; verifica prima di rimuoverla.") : L(@"App cache that may be recreated by the application.", @"Cache dell'app che potrebbe essere ricreata dall'applicazione.")));
    return @{@"risk":review ? @"review" : @"safe", @"regenerable":@(!apple), @"running":@(running), @"reason":reason};
}
static BOOL isSafeCleanupItem(NSDictionary *item, BOOL kept) {
    return [item[@"risk"] isEqualToString:@"safe"] && ![item[@"incomplete"] boolValue] && !kept;
}
static NSArray<NSDictionary *> *developerCacheRules(void) {
    return @[
      @{@"path":@"Library/Caches/Homebrew", @"title":@"Homebrew Cache", @"safe":@YES},
      @{@"path":@"Library/Caches/org.swift.swiftpm", @"title":@"SwiftPM Cache", @"safe":@YES},
      @{@"path":@"Library/Caches/pip", @"title":@"pip Cache", @"safe":@YES},
      @{@"path":@"Library/Caches/node-gyp", @"title":@"node-gyp Cache", @"safe":@YES},
      @{@"path":@"Library/Caches/typescript", @"title":@"TypeScript Cache", @"safe":@YES},
      @{@"path":@"Library/Caches/CocoaPods", @"title":@"CocoaPods Cache", @"safe":@YES},
      @{@"path":@"Library/Caches/JetBrains", @"title":@"JetBrains Cache", @"safe":@YES},
      @{@"path":@"Library/Caches/colima", @"title":@"Colima Cache", @"safe":@YES},
      @{@"path":@"Library/Caches/Yarn", @"title":@"Yarn Cache", @"safe":@YES},
      @{@"path":@".npm/_cacache", @"title":@"npm Cache", @"safe":@YES},
      @{@"path":@".npm/_npx", @"title":@"npx Cache", @"safe":@YES},
      @{@"path":@".npm/_prebuilds", @"title":@"npm Prebuilds", @"safe":@YES},
      @{@"path":@".bun/install/cache", @"title":@"Bun Cache", @"safe":@YES},
      @{@"path":@".pnpm-store", @"title":@"pnpm Store", @"safe":@NO},
      @{@"path":@".gradle/caches", @"title":@"Gradle Build Cache", @"safe":@YES},
      @{@"path":@".gradle/wrapper", @"title":@"Gradle Distributions", @"safe":@NO},
      @{@"path":@".m2/repository", @"title":@"Maven Repository", @"safe":@NO},
      @{@"path":@".cargo/registry", @"title":@"Cargo Registry", @"safe":@NO},
      @{@"path":@"Library/Developer/Xcode/DerivedData", @"title":@"Xcode DerivedData", @"safe":@YES},
      @{@"path":@"Library/Developer/Xcode/iOS DeviceSupport", @"title":@"Xcode DeviceSupport", @"safe":@NO}
    ];
}
static constexpr unsigned long long kCleanupMinimumBytes = 10ULL * 1024 * 1024;
static constexpr unsigned long long kLargeDownloadMinimumBytes = 25ULL * 1024 * 1024;
static BOOL shouldShowCandidate(NSString *name, unsigned long long bytes, BOOL incomplete, unsigned long long minimum) {
    if ([name isEqualToString:@".DS_Store"]) return NO;
    return bytes >= minimum || incomplete;
}
// A project marker is required before suggesting a generated directory.
static void findProjectArtifacts(NSString *root, void (^add)(NSDictionary *), BOOL *incomplete) {
    NSFileManager *fm = NSFileManager.defaultManager; struct stat rootStat;
    if (lstat(root.fileSystemRepresentation, &rootStat) != 0 || !S_ISDIR(rootStat.st_mode)) return;
    NSDirectoryEnumerator *enumerator = [fm enumeratorAtURL:[NSURL fileURLWithPath:root] includingPropertiesForKeys:nil options:0 errorHandler:^BOOL(NSURL *url, NSError *error) { (void)url; (void)error; *incomplete = YES; return YES; }];
    if (!enumerator) { *incomplete = YES; return; }
    for (NSURL *url in enumerator) {
        struct stat st; if (lstat(url.fileSystemRepresentation, &st) != 0) { *incomplete = YES; continue; }
        if (!S_ISDIR(st.st_mode)) continue;
        NSString *name = url.lastPathComponent; NSString *parent = url.URLByDeletingLastPathComponent.path;
        BOOL npm = [name isEqualToString:@"node_modules"] && [fm fileExistsAtPath:[parent stringByAppendingPathComponent:@"package.json"]];
        BOOL flutter = ( [name isEqualToString:@"build"] || [name isEqualToString:@".dart_tool"] ) && [fm fileExistsAtPath:[parent stringByAppendingPathComponent:@"pubspec.yaml"]];
        if (npm || flutter) {
            [enumerator skipDescendants]; BOOL partial = NO; CleanupFileStats stats; unsigned long long bytes = sizeAtURL(url, &partial, &stats);
            if (!shouldShowCandidate(name, bytes, partial, kCleanupMinimumBytes)) continue;
            NSString *title = [NSString stringWithFormat:@"%@ / %@", parent.lastPathComponent, name];
            add(@{@"category":L(@"Project artifacts", @"File di progetto"), @"name":title, @"path":url.path, @"bytes":@(bytes), @"incomplete":@(partial), @"fvm":@NO, @"global":@NO, @"regenerable":@YES, @"fileCount":@(stats.fileCount), @"modified":@(stats.newest)});
        } else if ([name hasPrefix:@"."] || [name isEqualToString:@"node_modules"] || [name isEqualToString:@"Pods"] || [name isEqualToString:@"build"]) [enumerator skipDescendants];
    }
}
- (void)scan:(id)sender {
    (void)sender; if (self.busy) return; self.didScan = YES; self.busy = YES; self.scanButton.enabled = NO; self.trashButton.enabled = NO; self.selectSafeButton.enabled = NO; self.globalButton.enabled = NO; self.installButton.enabled = NO; self.emptyLabel.hidden = YES;
    self.status.stringValue = L(@"Scanning local candidates…", @"Analisi degli elementi locali…"); [self publishOverview];
    NSMutableArray *runningNames = [NSMutableArray array];
    for (NSRunningApplication *app in NSWorkspace.sharedWorkspace.runningApplications) { if (app.localizedName.length) [runningNames addObject:app.localizedName.lowercaseString]; if (app.bundleIdentifier.length) [runningNames addObject:app.bundleIdentifier.lowercaseString]; }
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        NSFileManager *fm = NSFileManager.defaultManager; NSString *home = NSHomeDirectory();
        NSMutableArray *results = [NSMutableArray array]; NSMutableSet *seen = [NSMutableSet set];
        NSString *projectsRoot = [home stringByAppendingPathComponent:@"Projects"];
        BOOL projectsIncomplete = NO;
        findProjectArtifacts(projectsRoot, ^(NSDictionary *item) {
            [results addObject:item]; [seen addObject:item[@"path"]];
            NSArray *partial = [results copy]; dispatch_async(dispatch_get_main_queue(), ^{ self.items = [partial mutableCopy]; [self applyFilter:nil]; self.status.stringValue = [NSString stringWithFormat:L(@"Scanning projects… %lu found", @"Analisi progetti… %lu trovati"), (unsigned long)partial.count]; });
        }, &projectsIncomplete);
        NSSet *devNames = [NSSet setWithArray:@[@"Homebrew", @"org.swift.swiftpm", @"pip", @"node-gyp", @"typescript", @"CocoaPods", @"JetBrains", @"colima", @"Yarn"]];
        for (NSDictionary *rule in developerCacheRules()) {
            NSString *path = [[home stringByAppendingPathComponent:rule[@"path"]] stringByStandardizingPath]; struct stat st;
            if (lstat(path.fileSystemRepresentation, &st) != 0 || S_ISLNK(st.st_mode)) continue;
            BOOL incomplete = NO; CleanupFileStats stats; unsigned long long bytes = sizeAtURL([NSURL fileURLWithPath:path], &incomplete, &stats);
            if (!shouldShowCandidate(path.lastPathComponent, bytes, incomplete, kCleanupMinimumBytes)) continue;
            BOOL running = cacheProcessRunning(rule[@"title"], runningNames); BOOL safe = [rule[@"safe"] boolValue] && !running && !incomplete;
            NSString *reason = running ? L(@"Associated app appears to be running; close it before cleaning.", @"L'app associata sembra in esecuzione; chiudila prima della pulizia.") : L(@"Developer cache; it may be rebuilt or downloaded again.", @"Cache di sviluppo; potrebbe essere ricreata o scaricata nuovamente.");
            [seen addObject:path]; [results addObject:@{@"category":L(@"Developer artifacts", @"File di sviluppo"), @"name":rule[@"title"], @"path":path, @"bytes":@(bytes), @"incomplete":@(incomplete), @"fvm":@NO, @"global":@NO, @"risk":safe ? @"safe" : @"review", @"running":@(running), @"regenerable":@YES, @"reason":reason, @"fileCount":@(stats.fileCount), @"modified":@(stats.newest)}];
        }
        NSMutableArray *groups = [NSMutableArray array];
        for (NSArray *root in @[@[@"Library/Caches", L(@"App caches", @"Cache applicazioni")], @[@"Library/Logs", L(@"Logs", @"Log")], @[@"Library/Developer/Xcode/Archives", L(@"Archives — review", @"Archivi — da verificare")]]) [groups addObject:@[[home stringByAppendingPathComponent:root[0]], root[1]]];
        NSString *custom = NSProcessInfo.processInfo.environment[@"FVM_CACHE_PATH"];
        if (custom.isAbsolutePath) [groups addObject:@[[custom stringByAppendingPathComponent:@"versions"], @"Flutter / FVM"]];
        for (NSString *path in @[@"fvm/versions", @".fvm/versions"]) [groups addObject:@[[home stringByAppendingPathComponent:path], @"Flutter / FVM"]];
        for (NSArray *entry in @[@[@"Library/Developer/CoreSimulator/Devices", L(@"Simulators — review", @"Simulatori — verifica")], @[@"Downloads", L(@"Downloads", @"Download")], @[@"Virtual Machines.localized", L(@"Virtual machines — review", @"Macchine virtuali — verifica")], @[@"Documents/Virtual Machines.localized", L(@"Virtual machines — review", @"Macchine virtuali — verifica")], @[@"Parallels", L(@"Virtual machines — review", @"Macchine virtuali — verifica")]]) [groups addObject:@[[home stringByAppendingPathComponent:entry[0]], entry[1]]];
        for (NSArray *group in groups) {
            NSString *dir = group[0]; struct stat st;
            if (lstat(dir.fileSystemRepresentation, &st) != 0 || !S_ISDIR(st.st_mode)) continue;
            NSArray<NSString *> *names = [fm contentsOfDirectoryAtPath:dir error:nil];
            for (NSString *name in names) {
                NSString *path = [[dir stringByAppendingPathComponent:name] stringByStandardizingPath];
                BOOL appCache = [group[1] isEqualToString:L(@"App caches", @"Cache applicazioni")];
                BOOL downloads = [group[1] isEqualToString:L(@"Downloads", @"Download")];
                if ([name isEqualToString:@".DS_Store"] || ((appCache || downloads) && [name hasPrefix:@"."])) continue;
                if (appCache && [devNames containsObject:name]) continue;
                if (appCache && [name isEqualToString:@"Google"]) {
                    struct stat googleStat;
                    if (lstat(path.fileSystemRepresentation, &googleStat) == 0 && S_ISDIR(googleStat.st_mode)) {
                        for (NSString *sub in [fm contentsOfDirectoryAtPath:path error:nil]) {
                            NSString *subPath = [path stringByAppendingPathComponent:sub]; struct stat subStat;
                            if (lstat(subPath.fileSystemRepresentation, &subStat) != 0 || S_ISLNK(subStat.st_mode)) continue;
                            BOOL partial = NO; CleanupFileStats stats; unsigned long long bytes = sizeAtURL([NSURL fileURLWithPath:subPath], &partial, &stats); if (!shouldShowCandidate(sub, bytes, partial, kCleanupMinimumBytes)) continue;
                            BOOL running = cacheProcessRunning(sub, runningNames); NSMutableDictionary *item = [cacheMetadata(sub, running, partial) mutableCopy];
                            [item addEntriesFromDictionary:@{@"category":group[1], @"name":[NSString stringWithFormat:@"Google %@ Cache", sub], @"path":subPath, @"bytes":@(bytes), @"incomplete":@(partial), @"fvm":@NO, @"global":@NO, @"fileCount":@(stats.fileCount), @"modified":@(stats.newest)}]; [seen addObject:subPath]; [results addObject:item];
                        }
                    }
                    continue;
                }
                if ([seen containsObject:path] || lstat(path.fileSystemRepresentation, &st) != 0 || S_ISLNK(st.st_mode)) continue;
                if (downloads && !S_ISREG(st.st_mode)) continue;
                if ([group[1] isEqualToString:L(@"Virtual machines — review", @"Macchine virtuali — verifica")] && ![@[@"utm", @"pvm", @"vmwarevm"] containsObject:path.pathExtension.lowercaseString]) continue;
                [seen addObject:path]; BOOL incomplete = NO; CleanupFileStats stats; unsigned long long size = sizeAtURL([NSURL fileURLWithPath:path], &incomplete, &stats);
                BOOL fvm = [group[1] isEqualToString:@"Flutter / FVM"];
                unsigned long long threshold = downloads ? kLargeDownloadMinimumBytes : kCleanupMinimumBytes;
                if (!fvm && !shouldShowCandidate(name, size, incomplete, threshold)) continue;
                NSString *base = [dir stringByDeletingLastPathComponent];
                NSString *globalPath = [[[base stringByAppendingPathComponent:@"default"] stringByResolvingSymlinksInPath] stringByStandardizingPath];
                BOOL global = fvm && [globalPath isEqualToString:[path stringByResolvingSymlinksInPath]];
                NSMutableDictionary *item = appCache ? [cacheMetadata(name, cacheProcessRunning(name, runningNames), incomplete) mutableCopy] : [NSMutableDictionary dictionary];
                [item addEntriesFromDictionary:@{@"category":group[1], @"name":name, @"path":path, @"bytes":@(size), @"incomplete":@(incomplete), @"fvm":@(fvm), @"global":@(global), @"fileCount":@(stats.fileCount), @"modified":@(stats.newest)}]; [results addObject:item];
                if (results.count == 1 || results.count % 12 == 0) {
                    NSArray *partial = [results copy];
                    dispatch_async(dispatch_get_main_queue(), ^{
                        self.items = [partial mutableCopy]; [self applyFilter:nil];
                        self.status.stringValue = [NSString stringWithFormat:L(@"Scanning… %lu items found", @"Analisi in corso… %lu elementi trovati"), (unsigned long)partial.count];
                    });
                }
            }
        }
        [results sortUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) { return [b[@"bytes"] compare:a[@"bytes"]]; }];
        dispatch_async(dispatch_get_main_queue(), ^{ self.items = results; NSMutableSet *valid = [NSMutableSet set]; for (NSDictionary *item in results) [valid addObject:item[@"path"]]; [self.selectedPaths intersectSet:valid]; self.busy = NO; self.scanButton.enabled = YES; self.trashButton.enabled = YES; self.globalButton.enabled = YES; self.installButton.enabled = YES; [self applyFilter:nil]; if (projectsIncomplete) self.status.stringValue = L(@"Some project folders could not be read.", @"Alcune cartelle di progetto non sono leggibili."); });
    });
}
- (NSInteger)numberOfRowsInTableView:(NSTableView *)tableView { (void)tableView; return self.displayRows.count; }
- (CGFloat)tableView:(NSTableView *)tableView heightOfRow:(NSInteger)row { (void)tableView; return self.displayRows[row][@"header"] ? 38 : 76; }
- (BOOL)tableView:(NSTableView *)tableView shouldSelectRow:(NSInteger)row { (void)tableView; (void)row; return NO; }
- (NSView *)tableView:(NSTableView *)tableView viewForTableColumn:(NSTableColumn *)column row:(NSInteger)row {
    (void)column; NSDictionary *item = self.displayRows[row]; CGFloat width = MAX(400, tableView.bounds.size.width);
    NSView *cell = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, width, item[@"header"] ? 38 : 76)]; cell.autoresizingMask = NSViewWidthSizable;
    if (item[@"header"]) {
        NSTextField *label = [NSTextField labelWithString:item[@"header"]]; label.font = [NSFont systemFontOfSize:13 weight:NSFontWeightSemibold]; label.textColor = NSColor.secondaryLabelColor; label.frame = NSMakeRect(3, 5, width - 6, 20); label.autoresizingMask = NSViewWidthSizable; [cell addSubview:label]; return cell;
    }
    NSView *card = [[NSView alloc] initWithFrame:NSMakeRect(0, 4, width, 68)]; card.autoresizingMask = NSViewWidthSizable; card.wantsLayer = YES; card.layer.cornerRadius = 9;
    card.layer.backgroundColor = [NSColor colorWithRed:0.105 green:0.12 blue:0.145 alpha:1].CGColor;
    card.layer.borderWidth = 1; BOOL selected = [self.selectedPaths containsObject:item[@"path"]];
    card.layer.borderColor = (selected ? [NSColor colorWithRed:0.08 green:0.55 blue:0.42 alpha:1] : [NSColor colorWithWhite:0.23 alpha:1]).CGColor; [cell addSubview:card];
    CleanupPathButton *check = [CleanupPathButton new]; [check setButtonType:NSButtonTypeSwitch]; check.title = @""; check.target = self; check.action = @selector(toggleItem:); check.frame = NSMakeRect(14, 23, 22, 22); check.itemPath = item[@"path"]; check.state = selected ? NSControlStateValueOn : NSControlStateValueOff; check.enabled = ![self isKept:item[@"path"]]; check.toolTip = L(@"Select item", @"Seleziona elemento"); [card addSubview:check];
    NSFont *nameFont = [NSFont systemFontOfSize:13 weight:NSFontWeightSemibold];
    CGFloat nameWidth = MIN(MAX(70, width - 480), ceil([item[@"name"] sizeWithAttributes:@{NSFontAttributeName:nameFont}].width) + 4);
    NSTextField *name = [NSTextField labelWithString:item[@"name"]]; name.frame = NSMakeRect(44, 43, nameWidth, 18); name.font = nameFont; name.lineBreakMode = NSLineBreakByTruncatingMiddle; name.toolTip = item[@"name"]; [card addSubview:name];
    BOOL kept = [self isKept:item[@"path"]]; BOOL safe = isSafeCleanupItem(item, kept);
    NSString *riskLabel = kept ? L(@"PROTECTED", @"PROTETTO") : (safe ? L(@"SAFE", @"SICURO") : L(@"REVIEW", @"VERIFICA"));
    NSView *risk = CleanupBadge(riskLabel, kept ? NSColor.secondaryLabelColor : (safe ? NSColor.systemGreenColor : NSColor.systemOrangeColor), 48 + nameWidth, 43); risk.toolTip = safe ? L(@"Heuristic classification, not a guarantee. Review before removal.", @"Classificazione indicativa, non una garanzia. Verifica prima di rimuovere.") : nil; [card addSubview:risk];
    CGFloat badgeX = NSMaxX(risk.frame) + 5;
    NSMutableArray<NSString *> *labels = [NSMutableArray array];
    if ([item[@"regenerable"] boolValue]) [labels addObject:L(@"Rebuildable", @"Rigenerabile")];
    if (kept) [labels addObject:L(@"Keep List", @"Lista protetti")];
    if ([item[@"running"] boolValue]) [labels addObject:L(@"Running", @"In uso")];
    if ([item[@"category"] isEqualToString:L(@"Virtual machines — review", @"Macchine virtuali — verifica")]) [labels addObject:L(@"VM Disk", @"Disco VM")];
    if ([item[@"global"] boolValue]) [labels addObject:L(@"Global", @"Globale")];
    NSUInteger shown = 0;
    for (NSString *label in labels) {
        if (shown >= 2) break;
        NSView *badge = CleanupBadge(label, NSColor.systemCyanColor, badgeX, 43);
        if (NSMaxX(badge.frame) > width - 235) break;
        [card addSubview:badge]; badgeX = NSMaxX(badge.frame) + 5; shown++;
    }
    NSString *displayPath = [item[@"path"] stringByAbbreviatingWithTildeInPath]; NSTextField *path = [NSTextField labelWithString:displayPath]; path.frame = NSMakeRect(44, 23, width - 270, 16); path.autoresizingMask = NSViewWidthSizable; path.font = [NSFont monospacedSystemFontOfSize:10 weight:NSFontWeightRegular]; path.textColor = NSColor.secondaryLabelColor; path.lineBreakMode = NSLineBreakByTruncatingMiddle; path.toolTip = item[@"path"]; [card addSubview:path];
    NSString *description = [item[@"regenerable"] boolValue] ? L(@"Generated project files; review before rebuilding.", @"File generati dal progetto; verifica prima di ricrearli.") : ([item[@"fvm"] boolValue] ? L(@"Flutter SDK; projects may depend on this version.", @"SDK Flutter; questa versione potrebbe servire ai progetti.") : L(@"Review this item and its path before removal.", @"Controlla questo elemento e il suo percorso prima di rimuoverlo."));
    if ([item[@"reason"] length]) description = item[@"reason"];
    if ([item[@"global"] boolValue]) description = [L(@"Global SDK", @"SDK globale") stringByAppendingFormat:@"  •  %@", description];
    if ([self isKept:item[@"path"]]) description = [L(@"Protected", @"Protetto") stringByAppendingFormat:@"  •  %@", description];
    NSTextField *meta = [NSTextField labelWithString:description]; meta.frame = NSMakeRect(44, 6, width - 270, 14); meta.autoresizingMask = NSViewWidthSizable; meta.font = [NSFont systemFontOfSize:10]; meta.textColor = NSColor.secondaryLabelColor; meta.lineBreakMode = NSLineBreakByTruncatingTail; [card addSubview:meta];
    NSString *size = [NSString stringWithFormat:@"%@%@", [item[@"incomplete"] boolValue] ? @"≈ " : @"", [NSByteCountFormatter stringFromByteCount:[item[@"bytes"] longLongValue] countStyle:NSByteCountFormatterCountStyleFile]];
    NSTextField *sizeLabel = [NSTextField labelWithString:size]; sizeLabel.frame = NSMakeRect(width - 230, 37, 145, 18); sizeLabel.autoresizingMask = NSViewMinXMargin; sizeLabel.alignment = NSTextAlignmentRight; sizeLabel.font = [NSFont monospacedDigitSystemFontOfSize:13 weight:NSFontWeightBold]; [card addSubview:sizeLabel];
    NSMutableArray *measurements = [NSMutableArray array];
    NSTimeInterval timestamp = [item[@"modified"] doubleValue];
    if (timestamp > 0) { NSRelativeDateTimeFormatter *formatter = [NSRelativeDateTimeFormatter new]; formatter.unitsStyle = NSRelativeDateTimeFormatterUnitsStyleAbbreviated; [measurements addObject:[formatter localizedStringForDate:[NSDate dateWithTimeIntervalSince1970:timestamp] relativeToDate:[NSDate date]]]; }
    if (item[@"fileCount"]) { NSNumberFormatter *number = [NSNumberFormatter new]; number.numberStyle = NSNumberFormatterDecimalStyle; NSString *formatted = [number stringFromNumber:item[@"fileCount"]] ?: @"0"; [measurements addObject:[NSString stringWithFormat:L(@"%@%@ files", @"%@%@ file"), [item[@"incomplete"] boolValue] ? @"≈" : @"", formatted]]; }
    NSTextField *info = [NSTextField labelWithString:[measurements componentsJoinedByString:@" · "]]; info.frame = NSMakeRect(width - 270, 19, 185, 15); info.autoresizingMask = NSViewMinXMargin; info.alignment = NSTextAlignmentRight; info.font = [NSFont systemFontOfSize:10]; info.textColor = NSColor.secondaryLabelColor; info.lineBreakMode = NSLineBreakByTruncatingHead; info.toolTip = L(@"Most recent modification and number of regular files found", @"Modifica più recente e numero di file regolari trovati"); [card addSubview:info];
    CleanupPathButton *show = [CleanupPathButton new]; show.image = [NSImage imageWithSystemSymbolName:@"folder" accessibilityDescription:L(@"Show in Finder", @"Mostra nel Finder")]; show.imagePosition = NSImageOnly; show.target = self; show.action = @selector(reveal:); show.frame = NSMakeRect(width - 76, 20, 29, 28); show.autoresizingMask = NSViewMinXMargin; show.itemPath = item[@"path"]; show.toolTip = L(@"Show in Finder", @"Mostra nel Finder"); [card addSubview:show];
    CleanupPathButton *pin = [CleanupPathButton new]; pin.image = [NSImage imageWithSystemSymbolName:kept ? @"pin.fill" : @"pin" accessibilityDescription:kept ? L(@"Unprotect", @"Sblocca") : L(@"Protect", @"Proteggi")]; pin.imagePosition = NSImageOnly; pin.target = self; pin.action = @selector(toggleItemProtection:); pin.frame = NSMakeRect(width - 42, 20, 29, 28); pin.autoresizingMask = NSViewMinXMargin; pin.itemPath = item[@"path"]; BOOL inherited = kept && ![self.keptPaths containsObject:item[@"path"]]; pin.enabled = !inherited; pin.toolTip = inherited ? L(@"Protected by a related path", @"Protetto da un percorso collegato") : (kept ? L(@"Unprotect", @"Sblocca") : L(@"Protect", @"Proteggi")); [card addSubview:pin];
    return cell;
}
- (NSArray<NSDictionary *> *)selectedItems {
    NSMutableArray *selected = [NSMutableArray array]; for (NSDictionary *item in self.items) if ([self.selectedPaths containsObject:item[@"path"]]) [selected addObject:item]; return selected;
}
- (void)toggleItem:(CleanupPathButton *)sender {
    NSString *path = sender.itemPath; if ([self isKept:path]) return;
    if (sender.state == NSControlStateValueOn) [self.selectedPaths addObject:path]; else [self.selectedPaths removeObject:path];
    [self updateSelection]; [self.table reloadData];
}
- (void)updateSelection {
    unsigned long long bytes = 0; NSArray *items = [self selectedItems]; for (NSDictionary *item in items) bytes += [item[@"bytes"] unsignedLongLongValue];
    self.selectionLabel.stringValue = items.count ? [NSString stringWithFormat:L(@"%lu selected  •  %@ estimated", @"%lu selezionati  •  %@ stimati"), (unsigned long)items.count, [NSByteCountFormatter stringFromByteCount:(long long)bytes countStyle:NSByteCountFormatterCountStyleFile]] : L(@"No items selected", @"Nessun elemento selezionato");
    self.trashButton.enabled = items.count > 0 && !self.busy;
    self.selectSafeButton.enabled = !self.busy && [self countForCategory:8] > 0;
    self.clearSelectionButton.enabled = items.count > 0;
}
- (void)reveal:(id)sender {
    NSString *path = [sender isKindOfClass:CleanupPathButton.class] ? [(CleanupPathButton *)sender itemPath] : nil;
    if (!path.length) path = [self selectedItems].firstObject[@"path"];
    if (path.length) [NSWorkspace.sharedWorkspace activateFileViewerSelectingURLs:@[[NSURL fileURLWithPath:path]]];
}
- (void)trash:(id)sender {
    (void)sender; NSArray *selected = [self selectedItems]; if (!selected.count || self.busy) return;
    for (NSDictionary *item in selected) if ([self isKept:item[@"path"]]) { NSAlert *blocked = [NSAlert new]; blocked.messageText = L(@"Selection contains protected items", @"La selezione contiene elementi protetti"); blocked.informativeText = L(@"Unprotect them before moving them to Trash.", @"Sblocca gli elementi prima di spostarli nel Cestino."); [blocked beginSheetModalForWindow:self.table.window completionHandler:nil]; return; }
    NSAlert *alert = [NSAlert new]; alert.messageText = L(@"Move selected items to the Trash?", @"Spostare gli elementi selezionati nel Cestino?");
    alert.informativeText = L(@"Caches may be rebuilt. Archives, virtual machines, simulator data, downloads and Flutter SDKs may be valuable or needed by projects. Check every path and close apps using them first. Items can be restored from the Trash.", @"Le cache possono essere ricreate. Archivi, macchine virtuali, dati dei simulatori, download e SDK Flutter potrebbero essere importanti o necessari ai progetti. Controlla ogni percorso e chiudi prima le app che li usano. Puoi ripristinare gli elementi dal Cestino.");
    NSMutableArray *paths = [NSMutableArray array]; for (NSDictionary *item in selected) [paths addObject:item[@"path"]];
    alert.informativeText = [alert.informativeText stringByAppendingFormat:@"\n\n%@", [paths componentsJoinedByString:@"\n"]];
    [alert addButtonWithTitle:L(@"Move to Trash", @"Sposta nel Cestino")]; [alert addButtonWithTitle:L(@"Cancel", @"Annulla")];
    [alert beginSheetModalForWindow:self.table.window completionHandler:^(NSModalResponse response) {
        if (response != NSAlertFirstButtonReturn) return;
        NSMutableArray *errors = [NSMutableArray array];
        for (NSDictionary *item in selected) { NSError *error = nil; NSString *path = item[@"path"]; struct stat st;
            if (lstat(path.fileSystemRepresentation, &st) != 0 || S_ISLNK(st.st_mode)) { [errors addObject:path]; continue; }
            if ([self isKept:path]) { [errors addObject:path]; continue; }
            NSURL *trashURL = nil;
            if ([NSFileManager.defaultManager trashItemAtURL:[NSURL fileURLWithPath:path] resultingItemURL:&trashURL error:&error]) {
                [self.items removeObject:item]; [self.selectedPaths removeObject:path];
                NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
                NSMutableArray *history = [[defaults arrayForKey:@"cleanupHistory"] mutableCopy] ?: [NSMutableArray array];
                [history insertObject:@{@"path":path, @"date":[NSDate date], @"bytes":item[@"bytes"], @"trash":trashURL.path ?: @""} atIndex:0];
                if (history.count > 200) [history removeObjectsInRange:NSMakeRange(200, history.count - 200)];
                [defaults setObject:history forKey:@"cleanupHistory"];
            }
            else [errors addObject:[NSString stringWithFormat:@"%@: %@", path, error.localizedDescription ?: @""]];
        }
        [self applyFilter:nil];
        if (errors.count) { NSAlert *failure = [NSAlert new]; failure.messageText = L(@"Some items could not be moved", @"Alcuni elementi non sono stati spostati"); failure.informativeText = [errors componentsJoinedByString:@"\n"]; [failure beginSheetModalForWindow:self.table.window completionHandler:nil]; }
    }];
}
- (void)scanProjects:(id)sender {
    (void)sender; if (self.busy) return;
    NSOpenPanel *panel = [NSOpenPanel openPanel]; panel.canChooseDirectories = YES; panel.canChooseFiles = NO; panel.allowsMultipleSelection = NO;
    panel.message = L(@"Choose a folder containing projects to inspect for rebuildable artifacts.", @"Scegli una cartella contenente progetti da analizzare per trovare file rigenerabili.");
    [panel beginSheetModalForWindow:self.table.window completionHandler:^(NSModalResponse response) {
        if (response != NSModalResponseOK) return;
        NSString *root = panel.URL.path; self.didScan = YES; self.busy = YES; self.scanButton.enabled = NO; self.trashButton.enabled = NO; self.selectSafeButton.enabled = NO; self.globalButton.enabled = NO; self.installButton.enabled = NO;
        self.status.stringValue = L(@"Scanning projects…", @"Analisi dei progetti…"); [self publishOverview];
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
            NSMutableArray *found = [NSMutableArray array]; BOOL incomplete = NO;
            findProjectArtifacts(root, ^(NSDictionary *item) { [found addObject:item]; }, &incomplete);
            dispatch_async(dispatch_get_main_queue(), ^{
                NSMutableSet *paths = [NSMutableSet set]; for (NSDictionary *item in self.items) [paths addObject:item[@"path"]];
                for (NSDictionary *item in found) if (![paths containsObject:item[@"path"]]) [self.items addObject:item];
                self.busy = NO; self.scanButton.enabled = YES; self.trashButton.enabled = YES; self.globalButton.enabled = YES; self.installButton.enabled = YES; self.filterIndex = 6; [self applyFilter:nil];
                self.status.stringValue = [NSString stringWithFormat:L(@"Found %lu project artifacts%@. Review paths before removal.", @"Trovati %lu file di progetto%@. Controlla i percorsi prima della rimozione."), (unsigned long)found.count, incomplete ? L(@" (some folders could not be read)", @" (alcune cartelle non leggibili)") : @""];
            });
        });
    }];
}
- (BOOL)isKept:(NSString *)path { return CleanupPathIsKept(path, self.keptPaths); }
- (NSDictionary *)overviewSnapshot { return CleanupOverviewSnapshot(self.items, self.keptPaths, [NSUserDefaults.standardUserDefaults arrayForKey:@"cleanupHistory"] ?: @[], self.didScan, self.busy); }
- (void)publishOverview { if (self.overviewDidChange) self.overviewDidChange([self overviewSnapshot]); }
- (void)selectSafe:(id)sender { (void)sender; if (self.busy) return; [self.selectedPaths removeAllObjects]; for (NSDictionary *item in self.items) if ([self item:item matchesCategory:8]) [self.selectedPaths addObject:item[@"path"]]; [self updateSelection]; [self.table reloadData]; }
- (void)clearSelection:(id)sender { (void)sender; [self.selectedPaths removeAllObjects]; [self updateSelection]; [self.table reloadData]; }
- (void)selectCategory:(NSButton *)sender { self.filterIndex = sender.tag; [self applyFilter:nil]; }
- (BOOL)item:(NSDictionary *)item matchesCategory:(NSInteger)filter {
    NSString *category = item[@"category"];
    return filter == 0 || (filter == 8 && isSafeCleanupItem(item, [self isKept:item[@"path"]])) || (filter == 9 && (![item[@"risk"] isEqualToString:@"safe"] || [item[@"incomplete"] boolValue]) && ![self isKept:item[@"path"]]) || (filter == 1 && [item[@"fvm"] boolValue]) || (filter == 2 && [category isEqualToString:L(@"Downloads", @"Download")]) || (filter == 3 && [self isKept:item[@"path"]]) || (filter == 4 && ([category isEqualToString:L(@"App caches", @"Cache applicazioni")] || [category isEqualToString:L(@"Logs", @"Log")])) || (filter == 5 && ([category isEqualToString:L(@"Developer artifacts", @"File di sviluppo")] || [category isEqualToString:L(@"Archives — review", @"Archivi — da verificare")])) || (filter == 6 && [category isEqualToString:L(@"Project artifacts", @"File di progetto")]) || (filter == 7 && ([category isEqualToString:L(@"Virtual machines — review", @"Macchine virtuali — verifica")] || [category isEqualToString:L(@"Simulators — review", @"Simulatori — verifica")]));
}
- (NSUInteger)countForCategory:(NSInteger)category { NSUInteger count = 0; for (NSDictionary *item in self.items) if ([self item:item matchesCategory:category]) count++; return count; }
- (void)applyFilter:(id)sender {
    (void)sender; [self.visibleItems removeAllObjects]; [self.displayRows removeAllObjects];
    NSInteger filter = self.filterIndex; NSString *query = [self.search.stringValue stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    for (NSDictionary *item in self.items) {
        NSString *category = item[@"category"];
        BOOL include = [self item:item matchesCategory:filter];
        if (include && query.length) include = [item[@"name"] localizedCaseInsensitiveContainsString:query] || [item[@"path"] localizedCaseInsensitiveContainsString:query] || [category localizedCaseInsensitiveContainsString:query];
        if (include) [self.visibleItems addObject:item];
    }
    [self.visibleItems sortUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
        NSComparisonResult category = [a[@"category"] localizedStandardCompare:b[@"category"]];
        return category == NSOrderedSame ? [b[@"bytes"] compare:a[@"bytes"]] : category;
    }];
    NSString *last = nil; NSUInteger count = 0;
    for (NSDictionary *item in self.visibleItems) {
        NSString *category = item[@"category"];
        if (![category isEqualToString:last]) { if (last) [self.displayRows insertObject:@{@"header":[NSString stringWithFormat:@"%@  (%lu)", last, (unsigned long)count]} atIndex:self.displayRows.count - count]; last = category; count = 0; }
        [self.displayRows addObject:item]; count++;
    }
    if (last) [self.displayRows insertObject:@{@"header":[NSString stringWithFormat:@"%@  (%lu)", last, (unsigned long)count]} atIndex:self.displayRows.count - count];
    NSArray *names = @[L(@"All", @"Tutti"), @"Flutter", L(@"Downloads", @"Download"), L(@"Protected", @"Protetti"), L(@"Caches", @"Cache"), L(@"Developer", @"Sviluppo"), L(@"Projects", @"Progetti"), L(@"VMs", @"VM"), L(@"Safe", @"Sicuri"), L(@"Review", @"Verifica")];
    for (NSButton *button in self.categoryButtons) { BOOL active = button.tag == filter; button.layer.backgroundColor = (active ? [NSColor colorWithRed:0.14 green:0.74 blue:0.60 alpha:1] : [NSColor colorWithRed:0.14 green:0.15 blue:0.18 alpha:1]).CGColor; button.contentTintColor = active ? NSColor.blackColor : NSColor.labelColor; button.title = [NSString stringWithFormat:@"  %@ (%lu)  ", names[button.tag], (unsigned long)[self countForCategory:button.tag]]; }
    self.categoryStack.frame = NSMakeRect(0, 0, MAX(1, self.categoryStack.fittingSize.width), 29);
    self.emptyLabel.hidden = self.visibleItems.count > 0 || self.busy;
    self.emptyLabel.stringValue = filter == 6 ? L(@"No project artifacts found. Choose Scan projects… to inspect another folder.", @"Nessun file di progetto trovato. Usa Analizza progetti… per scegliere un'altra cartella.") : L(@"No items in this category.", @"Nessun elemento in questa categoria.");
    [self.table reloadData];
    self.status.stringValue = [NSString stringWithFormat:L(@"%lu items shown  •  ≈ indicates incomplete size  •  Review every item", @"%lu elementi mostrati  •  ≈ indica dimensione incompleta  •  Verifica ogni elemento"), (unsigned long)self.visibleItems.count];
    [self updateSelection]; [self publishOverview];
}
- (void)toggleItemProtection:(CleanupPathButton *)sender {
    NSString *path = sender.itemPath; if (!path.length) return;
    if ([self.keptPaths containsObject:path]) [self.keptPaths removeObject:path]; else [self.keptPaths addObject:path];
    for (NSString *selectedPath in [self.selectedPaths copy]) if ([self isKept:selectedPath]) [self.selectedPaths removeObject:selectedPath];
    [NSUserDefaults.standardUserDefaults setObject:self.keptPaths.allObjects forKey:@"cleanupKeptPaths"]; [self applyFilter:nil];
}
- (void)toggleKeep:(id)sender {
    (void)sender; NSArray *selection = [self selectedItems]; if (!selection.count) return;
    for (NSDictionary *item in selection) { NSString *path = item[@"path"]; if ([self.keptPaths containsObject:path]) [self.keptPaths removeObject:path]; else [self.keptPaths addObject:path]; }
    [NSUserDefaults.standardUserDefaults setObject:self.keptPaths.allObjects forKey:@"cleanupKeptPaths"]; for (NSString *selectedPath in [self.selectedPaths copy]) if ([self isKept:selectedPath]) [self.selectedPaths removeObject:selectedPath]; [self applyFilter:nil];
}
- (void)showHistory:(id)sender {
    (void)sender; NSArray *history = [NSUserDefaults.standardUserDefaults arrayForKey:@"cleanupHistory"] ?: @[];
    NSMutableArray *lines = [NSMutableArray array]; NSDateFormatter *formatter = [NSDateFormatter new]; formatter.dateStyle = NSDateFormatterShortStyle; formatter.timeStyle = NSDateFormatterShortStyle;
    for (NSDictionary *entry in history) [lines addObject:[NSString stringWithFormat:@"%@  %@", [formatter stringFromDate:entry[@"date"]], entry[@"path"]]];
    NSAlert *alert = [NSAlert new]; alert.messageText = L(@"Cleanup history", @"Cronologia pulizia");
    alert.informativeText = history.count ? [lines componentsJoinedByString:@"\n"] : L(@"No items moved yet.", @"Nessun elemento spostato.");
    [alert beginSheetModalForWindow:self.table.window completionHandler:nil];
}
- (NSString *)fvmExecutable {
    NSString *home = NSHomeDirectory(); NSMutableArray *paths = [NSMutableArray arrayWithArray:@[[home stringByAppendingPathComponent:@".pub-cache/bin/fvm"], @"/opt/homebrew/bin/fvm", @"/usr/local/bin/fvm"]];
    for (NSString *dir in [NSProcessInfo.processInfo.environment[@"PATH"] componentsSeparatedByString:@":"]) if (dir.isAbsolutePath) [paths addObject:[dir stringByAppendingPathComponent:@"fvm"]];
    for (NSString *path in paths) if ([NSFileManager.defaultManager isExecutableFileAtPath:path]) return path;
    return nil;
}
- (void)runFVM:(NSArray<NSString *> *)arguments cache:(NSString *)cache {
    NSString *executable = [self fvmExecutable];
    if (!executable) { NSAlert *alert = [NSAlert new]; alert.messageText = L(@"FVM executable not found", @"Eseguibile FVM non trovato"); alert.informativeText = L(@"Install FVM or add it to the app's PATH.", @"Installa FVM o aggiungilo al PATH dell'app."); [alert beginSheetModalForWindow:self.table.window completionHandler:nil]; return; }
    if (self.busy) return; self.busy = YES; self.scanButton.enabled = NO; self.trashButton.enabled = NO; self.selectSafeButton.enabled = NO; self.globalButton.enabled = NO; self.installButton.enabled = NO;
    self.status.stringValue = L(@"FVM is running…", @"Operazione FVM in corso…");
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        NSTask *task = [NSTask new]; task.executableURL = [NSURL fileURLWithPath:executable]; task.arguments = arguments; task.currentDirectoryURL = [NSURL fileURLWithPath:NSHomeDirectory()];
        NSMutableDictionary *environment = [NSProcessInfo.processInfo.environment mutableCopy];
        environment[@"PATH"] = [NSString stringWithFormat:@"%@/.pub-cache/bin:%@/fvm/default/bin:/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:%@", NSHomeDirectory(), NSHomeDirectory(), environment[@"PATH"] ?: @""];
        if (cache.length) environment[@"FVM_CACHE_PATH"] = cache;
        task.environment = environment; NSPipe *pipe = [NSPipe pipe]; task.standardOutput = pipe; task.standardError = pipe; task.standardInput = [NSFileHandle fileHandleForReadingAtPath:@"/dev/null"];
        NSError *error = nil; BOOL launched = [task launchAndReturnError:&error]; NSData *data = launched ? [pipe.fileHandleForReading readDataToEndOfFile] : nil;
        if (launched) [task waitUntilExit]; NSString *output = (data ? [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] : nil) ?: error.localizedDescription ?: @"";
        if (output.length > 5000) output = [output substringFromIndex:output.length - 5000];
        BOOL success = launched && task.terminationStatus == 0;
        dispatch_async(dispatch_get_main_queue(), ^{ self.busy = NO; self.scanButton.enabled = YES; self.trashButton.enabled = YES; self.globalButton.enabled = YES; self.installButton.enabled = YES;
            NSAlert *alert = [NSAlert new]; alert.messageText = success ? L(@"FVM operation completed", @"Operazione FVM completata") : L(@"FVM operation failed", @"Operazione FVM non riuscita"); alert.informativeText = output.length ? output : (success ? @"OK" : L(@"No details available.", @"Dettagli non disponibili."));
            [alert beginSheetModalForWindow:self.table.window completionHandler:^(NSModalResponse response) { (void)response; [self scan:nil]; }];
        });
    });
}
- (void)setGlobal:(id)sender {
    (void)sender; NSArray *selected = [self selectedItems]; if (selected.count != 1) { NSBeep(); return; }
    NSDictionary *item = selected.firstObject; if (![item[@"fvm"] boolValue]) { NSBeep(); return; }
    NSAlert *alert = [NSAlert new]; alert.messageText = L(@"Set global Flutter version?", @"Impostare la versione Flutter globale?"); alert.informativeText = [NSString stringWithFormat:L(@"FVM will change the global SDK to %@. Projects with their own version are not changed.", @"FVM imposterà %@ come SDK globale. I progetti con una propria versione non vengono modificati."), item[@"name"]];
    [alert addButtonWithTitle:L(@"Set global", @"Imposta globale")]; [alert addButtonWithTitle:L(@"Cancel", @"Annulla")];
    [alert beginSheetModalForWindow:self.table.window completionHandler:^(NSModalResponse response) { if (response == NSAlertFirstButtonReturn) [self runFVM:@[@"global", item[@"name"]] cache:[[item[@"path"] stringByDeletingLastPathComponent] stringByDeletingLastPathComponent]]; }];
}
- (void)installVersion:(id)sender {
    (void)sender; if (self.busy) return; NSAlert *alert = [NSAlert new]; alert.messageText = L(@"Install Flutter with FVM", @"Installa Flutter con FVM"); alert.informativeText = L(@"Enter a version or channel, for example 3.24.0 or stable. FVM will download the SDK.", @"Inserisci una versione o un canale, per esempio 3.24.0 o stable. FVM scaricherà l'SDK.");
    NSTextField *field = [[NSTextField alloc] initWithFrame:NSMakeRect(0,0,280,24)]; field.placeholderString = @"stable"; alert.accessoryView = field;
    [alert addButtonWithTitle:L(@"Install", @"Installa")]; [alert addButtonWithTitle:L(@"Cancel", @"Annulla")];
    [alert beginSheetModalForWindow:self.table.window completionHandler:^(NSModalResponse response) { if (response != NSAlertFirstButtonReturn) return; NSString *version = [field.stringValue stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        NSCharacterSet *invalid = [[NSCharacterSet characterSetWithCharactersInString:@"abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789._-/"] invertedSet];
        if (!version.length || [version hasPrefix:@"-"] || [version rangeOfCharacterFromSet:invalid].location != NSNotFound) { NSBeep(); return; }
        [self runFVM:@[@"install", version] cache:nil];
    }];
}
@end
