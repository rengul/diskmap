#import "OverviewView.h"
#include <climits>

static NSString *OV(NSString *en, NSString *it) { return [[NSLocale preferredLanguages].firstObject hasPrefix:@"it"] ? it : en; }
static NSString *OVBytes(unsigned long long bytes) { return [NSByteCountFormatter stringFromByteCount:(long long)MIN(bytes, (unsigned long long)LLONG_MAX) countStyle:NSByteCountFormatterCountStyleFile]; }
static NSColor *OVColor(CGFloat r, CGFloat g, CGFloat b) { return [NSColor colorWithRed:r green:g blue:b alpha:1]; }
static void OVText(NSString *text, NSRect rect, NSFont *font, NSColor *color, NSTextAlignment alignment) {
    NSMutableParagraphStyle *paragraph = [NSMutableParagraphStyle new]; paragraph.alignment = alignment; paragraph.lineBreakMode = NSLineBreakByTruncatingTail;
    [text drawInRect:rect withAttributes:@{NSFontAttributeName:font, NSForegroundColorAttributeName:color, NSParagraphStyleAttributeName:paragraph}];
}
static void OVCard(NSRect rect) {
    NSBezierPath *path = [NSBezierPath bezierPathWithRoundedRect:rect xRadius:12 yRadius:12];
    [OVColor(0.078,0.094,0.11) setFill]; [path fill]; [OVColor(0.16,0.18,0.20) setStroke]; path.lineWidth = 1; [path stroke];
}

@implementation OverviewScrollView
- (void)tile {
    [super tile];
    NSView *document = self.documentView;
    if (!document) return;
    NSSize visible = self.contentView.bounds.size;
    NSSize desired = NSMakeSize(MAX(0, visible.width), MAX(675, visible.height));
    if (!NSEqualSizes(document.frame.size, desired)) [document setFrameSize:desired];
}
@end

@interface OverviewView ()
@property NSButton *scanButton;
@property NSButton *reviewButton;
@property NSButton *mapButton;
@property unsigned long long capacity;
@property unsigned long long available;
@property BOOL volumeKnown;
@end

@implementation OverviewView
- (BOOL)isFlipped { return YES; }
- (instancetype)initWithFrame:(NSRect)frame {
    self = [super initWithFrame:frame]; if (!self) return nil;
    self.wantsLayer = YES; self.layer.backgroundColor = OVColor(0.055,0.065,0.08).CGColor;
    self.scanButton = [NSButton buttonWithTitle:OV(@"Start Scan", @"Avvia scansione") target:self action:@selector(scan:)]; self.scanButton.bezelColor = NSColor.systemTealColor;
    self.scanButton.toolTip = OV(@"Scan cleanup candidates and build the disk map without deleting anything.", @"Analizza gli elementi per la pulizia e crea la mappa del disco senza eliminare nulla.");
    self.reviewButton = [NSButton buttonWithTitle:OV(@"Review Cleanup", @"Esamina pulizia") target:self action:@selector(review:)];
    self.mapButton = [NSButton buttonWithTitle:OV(@"Open Disk Map", @"Apri mappa disco") target:self action:@selector(openMap:)];
    [self addSubview:self.scanButton]; [self addSubview:self.reviewButton]; [self addSubview:self.mapButton]; [self refreshVolume];
    return self;
}
- (void)setSnapshot:(NSDictionary *)snapshot {
    _snapshot = [snapshot copy]; BOOL busy = [snapshot[@"busy"] boolValue];
    self.scanButton.enabled = !busy; self.scanButton.title = busy ? OV(@"Scanning…", @"Analisi in corso…") : OV(@"Start Scan", @"Avvia scansione");
    self.scanButton.bezelColor = busy ? nil : NSColor.systemTealColor;
    self.reviewButton.enabled = [snapshot[@"scanned"] boolValue]; [self setNeedsDisplay:YES];
}
- (void)refreshVolume {
    NSError *error = nil; NSDictionary *values = [NSFileManager.defaultManager attributesOfFileSystemForPath:@"/" error:&error];
    self.volumeKnown = values[NSFileSystemSize] != nil && values[NSFileSystemFreeSize] != nil;
    self.capacity = [values[NSFileSystemSize] unsignedLongLongValue]; self.available = [values[NSFileSystemFreeSize] unsignedLongLongValue]; [self setNeedsDisplay:YES];
}
- (void)setFrameSize:(NSSize)size { [super setFrameSize:size]; [self setNeedsLayout:YES]; [self setNeedsDisplay:YES]; }
- (void)layout {
    [super layout]; CGFloat w = NSWidth(self.bounds);
    self.scanButton.frame = NSMakeRect(MAX(24, w - 178), 22, 154, 30);
    self.reviewButton.frame = NSMakeRect(182, 178, 150, 30);
    self.mapButton.frame = NSMakeRect(339, 178, 150, 30);
}
- (void)scan:(id)sender { (void)sender; [NSApp sendAction:@selector(startOverviewScan:) to:self.actionTarget from:self]; }
- (void)review:(id)sender { (void)sender; [NSApp sendAction:@selector(showCleaner:) to:self.actionTarget from:self]; }
- (void)openMap:(id)sender { (void)sender; [NSApp sendAction:@selector(showDiskMap:) to:self.actionTarget from:self]; }
- (void)drawRect:(NSRect)dirtyRect {
    (void)dirtyRect; CGFloat width = NSWidth(self.bounds); CGFloat margin = 24; CGFloat contentWidth = MAX(0, width - margin * 2);
    NSColor *white = [NSColor colorWithWhite:0.95 alpha:1], *muted = OVColor(0.57,0.63,0.70);
    NSDictionary *s = self.snapshot ?: @{}; BOOL scanned = [s[@"scanned"] boolValue], busy = [s[@"busy"] boolValue];
    OVText(OV(@"Storage Overview", @"Riepilogo spazio"), NSMakeRect(margin,18, contentWidth-160,32), [NSFont systemFontOfSize:24 weight:NSFontWeightBold], white, NSTextAlignmentLeft);
    unsigned long long candidates = [s[@"safe"] unsignedLongLongValue] + [s[@"review"] unsignedLongLongValue];
    BOOL cleanupBusy = [s[@"cleanupBusy"] boolValue], mapBusy = [s[@"mapBusy"] boolValue];
    NSString *mapState = s[@"mapState"] ?: @"notStarted";
    NSString *mapLabel = [mapState isEqualToString:@"failed"] ? OV(@"Map failed", @"Mappa non riuscita") : ([mapState isEqualToString:@"partial"] ? OV(@"Map partial", @"Mappa parziale") : ([mapState isEqualToString:@"complete"] ? OV(@"Map ready", @"Mappa pronta") : OV(@"Map not scanned", @"Mappa non analizzata")));
    NSString *subtitle;
    if (busy) {
        NSString *cleanupStatus = cleanupBusy ? OV(@"Cleanup: scanning", @"Pulizia: in corso") : (scanned ? OV(@"Cleanup: complete", @"Pulizia: completata") : OV(@"Cleanup: not scanned", @"Pulizia: non analizzata"));
        NSString *diskStatus = mapBusy ? OV(@"Map: scanning", @"Mappa: in corso") : mapLabel;
        subtitle = [NSString stringWithFormat:@"%@  ·  %@", cleanupStatus, diskStatus];
    } else if (scanned) subtitle = [NSString stringWithFormat:OV(@"%@ estimated for cleanup  ·  %@", @"%@ stimati per la pulizia  ·  %@"), OVBytes(candidates), mapLabel];
    else subtitle = OV(@"Start a scan of cleanup candidates and the disk map", @"Avvia la scansione della pulizia e della mappa disco");
    OVText(subtitle, NSMakeRect(margin,52,contentWidth-20,20), [NSFont systemFontOfSize:12], muted, NSTextAlignmentLeft);
    OVCard(NSMakeRect(margin,83,contentWidth,143));
    unsigned long long used = self.capacity >= self.available ? self.capacity - self.available : 0;
    NSPoint center = NSMakePoint(98, 155); CGFloat radius = 48;
    NSBezierPath *ring = [NSBezierPath bezierPath]; ring.lineWidth = 12; ring.lineCapStyle = NSLineCapStyleRound;
    [ring appendBezierPathWithOvalInRect:NSMakeRect(center.x-radius, center.y-radius, radius*2, radius*2)]; [OVColor(0.19,0.22,0.25) setStroke]; [ring stroke];
    if (self.volumeKnown && self.capacity) {
        double fraction = MIN(1.0, (double)used/self.capacity);
        if (fraction > 0) { NSBezierPath *arc = [NSBezierPath bezierPath]; arc.lineWidth = 12; arc.lineCapStyle = NSLineCapStyleRound; [arc appendBezierPathWithArcWithCenter:center radius:radius startAngle:-90 endAngle:-90 + 360*fraction clockwise:NO]; [OVColor(0.12,0.72,0.65) setStroke]; [arc stroke]; }
    }
    NSString *percent = (self.volumeKnown && self.capacity) ? [NSString stringWithFormat:@"%.0f%%", 100.0 * MIN(1.0, (double)used/self.capacity)] : @"—";
    OVText(percent, NSMakeRect(58,137,80,25), [NSFont monospacedDigitSystemFontOfSize:19 weight:NSFontWeightBold], white, NSTextAlignmentCenter);
    OVText(OV(@"used", @"occupato"), NSMakeRect(58,162,80,16), [NSFont systemFontOfSize:10 weight:NSFontWeightMedium], muted, NSTextAlignmentCenter);
    CGFloat infoX = 182; CGFloat infoWidth = MAX(0, width - infoX - margin - 18);
    OVText(OV(@"Your startup disk", @"Disco di avvio"), NSMakeRect(infoX,100,infoWidth,25), [NSFont systemFontOfSize:18 weight:NSFontWeightBold], white, NSTextAlignmentLeft);
    NSString *volume = self.volumeKnown ? [NSString stringWithFormat:OV(@"%@ used  ·  %@ free", @"%@ occupati  ·  %@ liberi"), OVBytes(used), OVBytes(self.available)] : OV(@"Disk capacity unavailable", @"Capacità del disco non disponibile");
    OVText(volume, NSMakeRect(infoX,130,infoWidth,20), [NSFont systemFontOfSize:13 weight:NSFontWeightMedium], muted, NSTextAlignmentLeft);
    if (self.volumeKnown) OVText([NSString stringWithFormat:OV(@"Total capacity: %@", @"Capacità totale: %@"), OVBytes(self.capacity)], NSMakeRect(infoX,151,infoWidth,18), [NSFont systemFontOfSize:11], muted, NSTextAlignmentLeft);
    NSArray *keys = @[@"safe", @"review", @"protected", @"history"];
    NSArray *titles = @[OV(@"Safe to review", @"Sicuri da verificare"), OV(@"Needs review", @"Da verificare"), OV(@"Protected", @"Protetti"), OV(@"Moved to Trash", @"Spostati nel Cestino")];
    NSArray *accents = @[OVColor(0.13,0.80,0.63), OVColor(1.0,0.68,0.19), OVColor(0.56,0.63,0.72), OVColor(0.25,0.66,0.85)];
    CGFloat cardWidth = (contentWidth - 30) / 4;
    for (NSInteger i = 0; i < 4; i++) {
        CGFloat x = margin + i * (cardWidth + 10); NSRect frame = NSMakeRect(x,239,cardWidth,94); OVCard(frame);
        NSString *amount = (scanned || i == 3) ? OVBytes([s[keys[i]] unsignedLongLongValue]) : @"—";
        [accents[i] setFill]; [[NSBezierPath bezierPathWithOvalInRect:NSMakeRect(x+14,252,8,8)] fill];
        OVText(amount, NSMakeRect(x+14,267,cardWidth-28,25), [NSFont monospacedDigitSystemFontOfSize:18 weight:NSFontWeightBold], white, NSTextAlignmentLeft);
        OVText(titles[i], NSMakeRect(x+14,297,cardWidth-28,18), [NSFont systemFontOfSize:11 weight:NSFontWeightSemibold], muted, NSTextAlignmentLeft);
    }
    OVCard(NSMakeRect(margin,346,contentWidth,267));
    OVText(OV(@"Cleanup by category", @"Elementi per categoria"), NSMakeRect(42,362,contentWidth-36,22), [NSFont systemFontOfSize:14 weight:NSFontWeightBold], white, NSTextAlignmentLeft);
    NSArray *rows = @[@[@"cache", OV(@"Caches and logs", @"Cache e log")], @[@"dev", OV(@"Developer caches", @"Cache di sviluppo")], @[@"project", OV(@"Project artifacts", @"File di progetto")], @[@"flutter", @"Flutter / FVM"], @[@"vm", OV(@"VMs and simulators", @"VM e simulatori")], @[@"downloads", @"Download"], @[@"other", OV(@"Other", @"Altro")]];
    NSDictionary *categories = s[@"categories"] ?: @{}; unsigned long long largest = 0;
    for (NSArray *row in rows) largest = MAX(largest, [categories[row[0]][@"bytes"] unsignedLongLongValue]);
    for (NSInteger i = 0; i < (NSInteger)rows.count; i++) {
        NSArray *row = rows[i]; NSDictionary *category = categories[row[0]] ?: @{}; unsigned long long bytes = [category[@"bytes"] unsignedLongLongValue];
        CGFloat y = 393 + i*29; NSColor *color = accents[i % accents.count];
        [color setFill]; [[NSBezierPath bezierPathWithOvalInRect:NSMakeRect(43,y+6,7,7)] fill];
        OVText(row[1], NSMakeRect(58,y,155,20), [NSFont systemFontOfSize:11 weight:NSFontWeightMedium], white, NSTextAlignmentLeft);
        CGFloat barX = 217, barWidth = MAX(30, width - 450); NSRect bar = NSMakeRect(barX,y+7,barWidth,6);
        [OVColor(0.17,0.18,0.20) setFill]; [[NSBezierPath bezierPathWithRoundedRect:bar xRadius:3 yRadius:3] fill];
        if (largest && bytes) { [color setFill]; NSRect fill = NSMakeRect(barX,y+7,MAX(5,barWidth*(double)bytes/largest),6); [[NSBezierPath bezierPathWithRoundedRect:fill xRadius:3 yRadius:3] fill]; }
        NSString *count = scanned ? [NSString stringWithFormat:@"%@", category[@"count"] ?: @0] : @"—";
        OVText(count, NSMakeRect(width-220,y,55,18), [NSFont monospacedDigitSystemFontOfSize:11 weight:NSFontWeightRegular], muted, NSTextAlignmentRight);
        NSString *value = scanned ? OVBytes(bytes) : @"—";
        OVText(value, NSMakeRect(width-144,y,100,18), [NSFont monospacedDigitSystemFontOfSize:11 weight:NSFontWeightSemibold], bytes ? white : muted, NSTextAlignmentRight);
    }
    OVText(OV(@"Last 200 moves; Trash totals are not necessarily space already freed.", @"Ultimi 200 spostamenti: il Cestino non equivale a spazio già liberato."), NSMakeRect(margin,622,contentWidth,18), [NSFont systemFontOfSize:10], muted, NSTextAlignmentLeft);
    NSString *mapPath = [s[@"mapPath"] isKindOfClass:NSString.class] ? [s[@"mapPath"] stringByAbbreviatingWithTildeInPath] : @"/";
    NSString *source = [NSString stringWithFormat:OV(@"Disk map: %@  ·  %@", @"Mappa disco: %@  ·  %@"), mapPath, mapBusy ? OV(@"scanning", @"analisi in corso") : mapLabel];
    OVText(source, NSMakeRect(margin,642,contentWidth,18), [NSFont systemFontOfSize:10], [mapState isEqualToString:@"failed"] ? NSColor.systemOrangeColor : muted, NSTextAlignmentLeft);
}
@end
