#import <Carbon/Carbon.h>
#import <Cocoa/Cocoa.h>
#import <IOKit/hid/IOHIDLib.h>
#import <mach/mach_time.h>
static double start;
static BOOL tap(unsigned usage, BOOL down, double now) {
    if (usage != 224) {
        start = 0;
        return NO;
    }
    if (down) {
        start = now;
        return NO;
    }
    BOOL ok = start > 0 && now >= start && now - start <= .250;
    start = 0;
    return ok;
}
static BOOL toggle(void) {
    TISInputSourceRef cur = TISCopyCurrentKeyboardInputSource();
    if (!cur)
        return NO;
    NSString *abc = @"com.apple.keylayout.ABC", *py = @"com.apple.inputmethod.SCIM.ITABC";
    NSString *cid = (__bridge NSString *)TISGetInputSourceProperty(cur, kTISPropertyInputSourceID);
    NSString *target = [cid isEqual:abc] ? py : ([cid isEqual:py] ? abc : nil);
    CFRelease(cur);
    if (!target)
        return NO;
    NSArray *list = CFBridgingRelease(TISCreateInputSourceList(
        (__bridge CFDictionaryRef) @{(__bridge id)kTISPropertyInputSourceID : target}, false));
    return list.count &&
           TISSelectInputSource((__bridge TISInputSourceRef)list.firstObject) == noErr;
}
static void input(void *c, IOReturn r, void *s, IOHIDValueRef v) {
    @autoreleasepool {
        IOHIDElementRef e = IOHIDValueGetElement(v);
        if (IOHIDElementGetUsagePage(e) != 7)
            return;
        unsigned u = IOHIDElementGetUsage(e);
        if (u < 4)
            return;
        mach_timebase_info_data_t tb;
        mach_timebase_info(&tb);
        double now = IOHIDValueGetTimeStamp(v) * 1e-9 * tb.numer / tb.denom;
        double elapsed = now - start;
        if (!tap(u, IOHIDValueGetIntegerValue(v) != 0, now))
            return;
        if (CGEventSourceFlagsState(kCGEventSourceStateCombinedSessionState) &
            (kCGEventFlagMaskCommand | kCGEventFlagMaskAlternate | kCGEventFlagMaskShift |
             kCGEventFlagMaskSecondaryFn))
            return;
        int types[] = {kCGEventLeftMouseDown, kCGEventRightMouseDown, kCGEventOtherMouseDown,
                       kCGEventScrollWheel, kCGEventKeyDown};
        for (int i = 0; i < 5; i++)
            if (CGEventSourceSecondsSinceLastEventType(kCGEventSourceStateCombinedSessionState,
                                                       types[i]) < elapsed)
                return;
        toggle();
    }
}
static void status(NSString *str) {
    NSString *dir = [NSHomeDirectory() stringByAppendingPathComponent:
                                      @"Library/Application Support/ExternalCtrlTap"];
    [NSFileManager.defaultManager createDirectoryAtPath:dir withIntermediateDirectories:YES
                                           attributes:nil error:nil];
    [str writeToFile:[dir stringByAppendingPathComponent:@"status"]
          atomically:YES encoding:NSUTF8StringEncoding error:nil];
}
int main(int argc, char **argv) {
    @autoreleasepool {
        if (argc > 1 && !strcmp(argv[1], "test")) {
            assert(!tap(224, 1, 1) && tap(224, 0, 1.15));
            assert(!tap(224, 1, 2) && !tap(224, 0, 2.35));
            assert(!tap(224, 1, 3) && !tap(6, 1, 3.1) && !tap(224, 0, 3.2));
            puts("tap, hold, chord passed");
            return 0;
        }
        [NSApplication sharedApplication];
        if (!CGPreflightListenEventAccess()) {
            status(@"permission required");
            CGRequestListenEventAccess();
        }
        IOHIDManagerRef m = IOHIDManagerCreate(NULL, 0);
        IOHIDManagerSetDeviceMatching(
            m, (__bridge CFDictionaryRef) @{
                @"VendorID" : @7247,
                @"ProductID" : @99,
                @"PrimaryUsagePage" : @1,
                @"PrimaryUsage" : @6
            });
        IOHIDManagerRegisterInputValueCallback(m, input, NULL);
        IOHIDManagerScheduleWithRunLoop(m, CFRunLoopGetMain(), kCFRunLoopDefaultMode);
        IOReturn ret = IOHIDManagerOpen(m, 0);
        CFSetRef devices = IOHIDManagerCopyDevices(m);
        status([NSString stringWithFormat:@"listen=%d open=%x devices=%ld",
                                          CGPreflightListenEventAccess(), ret,
                                          devices ? CFSetGetCount(devices) : 0L]);
        if (devices)
            CFRelease(devices);
        [NSApp run];
        CFRelease(m);
    }
}
