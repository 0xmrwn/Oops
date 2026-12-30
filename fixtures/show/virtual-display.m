#import <Cocoa/Cocoa.h>
// A 1920x1080 @2x virtual display named "Oops Test", for as long as this runs, so a walkthrough can be recorded without
// disturbing the person at the Mac. It touches the main display at one corner only. The classes are private to macOS.
//
//     clang -fobjc-arc -framework Cocoa -o virtual-display fixtures/show/virtual-display.m && ./virtual-display <seconds>
//
// The voice, the pointer and the presses come from `-DebugShowScript` (Sources/Oops/Debug/ShowScript.swift).
@interface CGVirtualDisplayMode : NSObject
- (instancetype)initWithWidth:(NSUInteger)w height:(NSUInteger)h refreshRate:(double)r;
@end
@interface CGVirtualDisplaySettings : NSObject
@property(retain) NSArray *modes; @property unsigned int hiDPI;
@end
@interface CGVirtualDisplayDescriptor : NSObject
@property(retain) dispatch_queue_t queue; @property(retain) NSString *name; @property unsigned int maxPixelsWide, maxPixelsHigh, serialNum, productID, vendorID;
@property CGSize sizeInMillimeters; @property(copy) void (^terminationHandler)(id, id);
@end
@interface CGVirtualDisplay : NSObject
- (instancetype)initWithDescriptor:(CGVirtualDisplayDescriptor *)d;
- (BOOL)applySettings:(CGVirtualDisplaySettings *)s;
@property(readonly) unsigned int displayID;
@end
int main(int c, char **v) { @autoreleasepool {
    CGVirtualDisplayDescriptor *d = [NSClassFromString(@"CGVirtualDisplayDescriptor") new];
    if (!d) { puts("no API"); return 1; }
    d.queue = dispatch_get_main_queue(); d.name = @"Oops Test"; d.maxPixelsWide = 3840; d.maxPixelsHigh = 2160;
    d.sizeInMillimeters = CGSizeMake(600, 340); d.productID = 0x4f50; d.vendorID = 0x4f50; d.serialNum = 1;
    // The display goes when this does, so it must outlast its last use.
    __attribute__((objc_precise_lifetime)) CGVirtualDisplay *x = [[NSClassFromString(@"CGVirtualDisplay") alloc] initWithDescriptor:d];
    CGVirtualDisplaySettings *s = [NSClassFromString(@"CGVirtualDisplaySettings") new]; s.hiDPI = 1;
    s.modes = @[[[NSClassFromString(@"CGVirtualDisplayMode") alloc] initWithWidth:1920 height:1080 refreshRate:60]];
    BOOL ok = [x applySettings:s];
    [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:1.5]];
    CGRect m = CGDisplayBounds(CGMainDisplayID()); CGDisplayConfigRef cfg;
    CGBeginDisplayConfiguration(&cfg); CGConfigureDisplayOrigin(cfg, x.displayID, (int32_t)CGRectGetMaxX(m), (int32_t)CGRectGetMaxY(m) - 1);
    CGError e = CGCompleteDisplayConfiguration(cfg, kCGConfigureForAppOnly);
    [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:1]];
    CGRect b = CGDisplayBounds(x.displayID); CGDisplayModeRef mode = CGDisplayCopyDisplayMode(x.displayID);
    printf("ok %d id %u error %d origin %.0f %.0f size %.0fx%.0f pixels %zux%zu mirrored %d main %d\n", ok, x.displayID, e, b.origin.x, b.origin.y, b.size.width, b.size.height, CGDisplayModeGetPixelWidth(mode), CGDisplayModeGetPixelHeight(mode), CGDisplayIsInMirrorSet(x.displayID), CGMainDisplayID() == x.displayID); fflush(stdout);
    [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:c > 1 ? atof(v[1]) : 5]];
    puts("gone"); } return 0; }
