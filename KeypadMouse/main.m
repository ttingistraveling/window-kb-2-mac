#import <Carbon/Carbon.h>
#import <Cocoa/Cocoa.h>
static NSStatusItem *item;
static CFMachPortRef port;
static BOOL enabled, drag, held[128], testing;
static double began, lastScroll;
static int codes[] = {82, 83, 84, 85, 86, 87, 88, 89, 91, 92};
static int dx[] = {0, -1, 0, 1, -1, 0, 1, -1, 0, 1}, dy[] = {0, 1, 1, 1, 0, 0, 0, -1, -1, -1};
static double now(void) { return NSProcessInfo.processInfo.systemUptime; }
static CGPoint pos(void) {
    CGEventRef e = CGEventCreate(NULL);
    CGPoint p = CGEventGetLocation(e);
    CFRelease(e);
    return p;
}
static int testEvents, testClicks;
static CGEventType testLast;
static void sendMouse(CGEventType t, CGPoint p, int count) {
    if (testing) {
        testEvents++;
        testClicks = count;
        testLast = t;
        return;
    }
    CGEventRef e = CGEventCreateMouseEvent(
        NULL, t, p, (t == kCGEventRightMouseDown || t == kCGEventRightMouseUp) ? kCGMouseButtonRight : kCGMouseButtonLeft);
    if (!e)
        return;
    if (count)
        CGEventSetIntegerValueField(e, kCGMouseEventClickState, count);
    CGEventPost(kCGHIDEventTap, e);
    CFRelease(e);
}
static void releaseAll(void) {
    if (drag)
        sendMouse(kCGEventLeftMouseUp, pos(), 1);
    drag = NO;
    memset(held, 0, sizeof held);
    began = 0;
}
static void status(NSString *s) {
    if (testing)
        return;
    NSString *dir = [NSHomeDirectory() stringByAppendingPathComponent:@"Library/Application Support/KeypadMouse"];
    [[NSFileManager defaultManager] createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:nil];
    [s writeToFile:[dir stringByAppendingPathComponent:@"status"] atomically:YES encoding:NSUTF8StringEncoding error:nil];
}
static void mode(BOOL on) {
    releaseAll();
    enabled = on;
    if (testing)
        return;
    item.button.title = on ? @"鼠标" : @"数字";
    status(on ? @"mouse" : @"numeric");
}
static int scrollLines(void) {
    BOOL up = held[kVK_ANSI_KeypadPlus] || held[kVK_ANSI_KeypadDivide];
    BOOL down = held[kVK_ANSI_KeypadMultiply] || held[kVK_ANSI_KeypadMinus];
    return 2 * ((int)up - (int)down);
}
static void tick(void) {
    if (!enabled)
        return;
    double t = now();
    if (scrollLines() && t - lastScroll > .075) {
        CGEventRef e =
            CGEventCreateScrollWheelEvent(NULL, kCGScrollEventUnitLine, 1, scrollLines());
        if (e) {
            CGEventPost(kCGHIDEventTap, e);
            CFRelease(e);
        }
        lastScroll = t;
    }
    int x = 0, y = 0;
    for (int i = 1; i <= 9; i++)
        if (held[codes[i]]) {
            x += dx[i];
            y += dy[i];
        }
    if (!x && !y) {
        began = 0;
        return;
    }
    if (!began)
        began = t;
    double v = (2 + MIN(19, MAX(0, t - began - .09) * 28)) / hypot(x, y);
    CGPoint p = pos();
    p.x += round(x * v);
    p.y += round(y * v);
    sendMouse(drag ? kCGEventLeftMouseDragged : kCGEventMouseMoved, p, 0);
}
static BOOL handle(int k, BOOL down, BOOL repeat) {
    if (k == 71) {
        if (down && !repeat)
            mode(!enabled);
        return YES;
    }
    if (!enabled)
        return NO;
    BOOL known = k == 65 || k == 67 || k == 69 || k == 75 || k == 76 || k == 78;
    for (int i = 0; i < 10; i++)
        if (k == codes[i])
            known = YES;
    if (!known)
        return NO;
    if (repeat || held[k] == down)
        return YES;
    held[k] = down;
    if (k == 82) {
        drag = down;
        sendMouse(down ? kCGEventLeftMouseDown : kCGEventLeftMouseUp, pos(), 1);
    } else if (down && !drag && (k == 87 || k == 76 || k == 65)) {
        BOOL right = k == 65;
        CGPoint p = pos();
        for (int n = 1; n <= (k == kVK_ANSI_KeypadEnter ? 2 : 1); n++) {
            sendMouse(right ? kCGEventRightMouseDown : kCGEventLeftMouseDown, p, n);
            sendMouse(right ? kCGEventRightMouseUp : kCGEventLeftMouseUp, p, n);
        }
    } else if (down) {
        lastScroll = 0;
        if (!testing)
            tick();
    }
    return YES;
}
static CGEventRef callback(CGEventTapProxy proxy, CGEventType t, CGEventRef e, void *ctx) {
    if (t == kCGEventTapDisabledByTimeout || t == kCGEventTapDisabledByUserInput) {
        releaseAll();
        CGEventTapEnable(port, true);
        return e;
    }
    if (t != kCGEventKeyDown && t != kCGEventKeyUp)
        return e;
    int k = (int)CGEventGetIntegerValueField(e, kCGKeyboardEventKeycode);
    if (k == 53) {
        releaseAll();
        return e;
    }
    return handle(k, t == kCGEventKeyDown,
                  CGEventGetIntegerValueField(e, kCGKeyboardEventAutorepeat))
               ? NULL
               : e;
}
static void attach(void) {
    if (port || !AXIsProcessTrusted())
        return;
    port = CGEventTapCreate(kCGSessionEventTap, kCGHeadInsertEventTap, kCGEventTapOptionDefault,
                            CGEventMaskBit(kCGEventKeyDown) | CGEventMaskBit(kCGEventKeyUp),
                            callback, NULL);
    if (!port) {
        status(@"tap failed");
        return;
    }
    CFRunLoopSourceRef src = CFMachPortCreateRunLoopSource(NULL, port, 0);
    CFRunLoopAddSource(CFRunLoopGetMain(), src, kCFRunLoopCommonModes);
    CFRelease(src);
    CGEventTapEnable(port, true);
    mode(YES);
}
@interface Controls : NSObject
@end
@implementation Controls
- (void)change:(id)sender {
    if (port)
        mode(!enabled);
    else
        [[NSWorkspace sharedWorkspace]
            openURL:[NSURL URLWithString:@"x-apple.systempreferences:com.apple.preference.security?"
                                         @"Privacy_Accessibility"]];
}
- (void)stop:(id)sender {
    releaseAll();
    [NSApp terminate:nil];
}
@end
int main(int argc, char **argv) {
    @autoreleasepool {
        if (argc > 1 && !strcmp(argv[1], "test")) {
            testing = YES;
            assert(!handle(87, YES, NO));
            assert(handle(71, YES, NO) && enabled);
            for (int i = 0; i < 128; i++) {
                BOOL expected = (i == 65 || i == 67 || i == 69 || i == 71 || i == 75 || i == 76 ||
                                 i == 78 || (i >= 82 && i <= 89) || i == 91 || i == 92);
                if (i != 71) {
                    assert(handle(i, YES, NO) == expected);
                    assert(handle(i, NO, NO) == expected);
                }
            }
            assert(!drag);
            testEvents = 0;
            handle(82, YES, NO);
            assert(drag && testLast == kCGEventLeftMouseDown);
            handle(82, NO, NO);
            assert(!drag && testLast == kCGEventLeftMouseUp && testEvents == 2);
            handle(65, YES, NO);
            handle(65, NO, NO);
            assert(testLast == kCGEventRightMouseUp && testEvents == 4);
            handle(76, YES, NO);
            handle(76, YES, YES);
            handle(76, NO, NO);
            assert(testLast == kCGEventLeftMouseUp && testClicks == 2 && testEvents == 8);
            handle(69, YES, NO);
            assert(scrollLines() == 2);
            handle(69, NO, NO);
            assert(scrollLines() == 0);
            handle(78, YES, NO);
            assert(scrollLines() == -2 && testEvents == 8);
            handle(78, NO, NO);
            assert(scrollLines() == 0 && !handle(kVK_Delete, YES, NO));
            handle(71, YES, NO);
            assert(!enabled);
            puts("key routing passed");
            return 0;
        }
        [NSApplication sharedApplication];
        static Controls *ctl;
        ctl = [Controls new];
        item = [[NSStatusBar systemStatusBar] statusItemWithLength:NSVariableStatusItemLength];
        item.button.title = @"待授权";
        NSMenu *menu = [NSMenu new];
        [menu addItemWithTitle:@"切换鼠标 / 数字（Num Lock）"
                        action:@selector(change:)
                 keyEquivalent:@""]
            .target = ctl;
        [menu addItemWithTitle:@"0 或 5 左键 · . 右键 · Enter 双击"
                        action:nil
                 keyEquivalent:@""];
        [menu addItemWithTitle:@"按住 0 拖动 · + 上滚 · − 下滚"
                        action:nil
                 keyEquivalent:@""];
        [menu addItemWithTitle:@"退出小键盘鼠标" action:@selector(stop:) keyEquivalent:@""].target =
            ctl;
        item.menu = menu;
        status(@"needs accessibility");
        AXIsProcessTrustedWithOptions((__bridge CFDictionaryRef)
                                          @{(__bridge id)kAXTrustedCheckOptionPrompt : @YES});
        attach();
        [NSTimer scheduledTimerWithTimeInterval:1
                                        repeats:YES
                                          block:^(NSTimer *t) {
                                            attach();
                                          }];
        NSTimer *timer = [NSTimer timerWithTimeInterval:1. / 60
                                                repeats:YES
                                                  block:^(NSTimer *t) {
                                                    tick();
                                                  }];
        [[NSRunLoop mainRunLoop] addTimer:timer forMode:NSRunLoopCommonModes];
        for (NSString *name in @[
                 NSWorkspaceWillSleepNotification, NSWorkspaceSessionDidResignActiveNotification,
                 NSWorkspaceScreensDidSleepNotification
             ])
            [NSWorkspace.sharedWorkspace.notificationCenter
                addObserverForName:name
                            object:nil
                             queue:NSOperationQueue.mainQueue
                        usingBlock:^(NSNotification *n) {
                          releaseAll();
                        }];
        [NSApp run];
        return 0;
    }
}
