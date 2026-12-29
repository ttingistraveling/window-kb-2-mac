#import <ApplicationServices/ApplicationServices.h>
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
static int testEvents, testClicks, testJumps;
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
static const double doubleTapSeconds = 0.25;
static const int normalScrollStep = 2, fastScrollStep = 8;
static double numDown = -1, firstDown = -1;
static BOOL fastScroll;
static int scrollTapKey;
static double scrollDown = -1, scrollFirstDown = -1;
static void cancelNumLock(void) {
    numDown = firstDown = -1;
}
static void cancelScrollTap(void) {
    fastScroll = NO;
    scrollTapKey = 0;
    scrollDown = scrollFirstDown = -1;
}
static BOOL isPlusMinus(int k) {
    return k == kVK_ANSI_KeypadMinus || k == kVK_ANSI_KeypadPlus;
}
static void scrollTap(int k, BOOL down, double time) {
    if (!isPlusMinus(k)) {
        if (down) {
            scrollTapKey = 0;
            scrollDown = scrollFirstDown = -1;
        }
        return;
    }
    if (down) {
        fastScroll = (scrollTapKey == k && scrollFirstDown >= 0 &&
                      time - scrollFirstDown <= doubleTapSeconds);
        scrollTapKey = k;
        scrollDown = time;
        scrollFirstDown = -1;
    } else {
        if (!held[kVK_ANSI_KeypadMinus] && !held[kVK_ANSI_KeypadPlus])
            fastScroll = NO;
        if (scrollTapKey == k && scrollDown >= 0 && time - scrollDown <= doubleTapSeconds)
            scrollFirstDown = scrollDown;
        else {
            scrollTapKey = 0;
            scrollFirstDown = -1;
        }
        scrollDown = -1;
    }
}
static void releaseAll(void) {
    cancelNumLock();
    cancelScrollTap();
    if (drag)
        sendMouse(kCGEventLeftMouseUp, pos(), 1);
    drag = NO;
    memset(held, 0, sizeof held);
    began = 0;
}
static void status(NSString *s) {
    if (testing)
        return;
    NSString *dir = [NSHomeDirectory() stringByAppendingPathComponent:@"Library/Application Support/NumPilot"];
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
    int step = fastScroll ? fastScrollStep : normalScrollStep;
    int up = held[kVK_ANSI_KeypadMinus] ? step : (held[kVK_ANSI_KeypadDivide] ? normalScrollStep : 0);
    int down = held[kVK_ANSI_KeypadPlus] ? step : (held[kVK_ANSI_KeypadMultiply] ? normalScrollStep : 0);
    return up - down;
}

static id axAttr(AXUIElementRef el, CFStringRef attr) {
    CFTypeRef val = NULL;
    if (!el || AXUIElementCopyAttributeValue(el, attr, &val) != kAXErrorSuccess || !val)
        return nil;
    return CFBridgingRelease(val);
}
static NSString *axStr(AXUIElementRef el, CFStringRef attr) {
    id v = axAttr(el, attr);
    return [v isKindOfClass:[NSString class]] ? v : nil;
}
static NSArray *axArr(AXUIElementRef el, CFStringRef attr) {
    id v = axAttr(el, attr);
    return [v isKindOfClass:[NSArray class]] ? v : nil;
}
static BOOL axFrame(AXUIElementRef el, CGRect *out) {
    id pObj = axAttr(el, kAXPositionAttribute), sObj = axAttr(el, kAXSizeAttribute);
    if (!pObj || !sObj || CFGetTypeID((__bridge CFTypeRef)pObj) != AXValueGetTypeID() ||
        CFGetTypeID((__bridge CFTypeRef)sObj) != AXValueGetTypeID())
        return NO;
    CGPoint p = CGPointZero;
    CGSize s = CGSizeZero;
    if (!AXValueGetValue((__bridge AXValueRef)pObj, kAXValueCGPointType, &p) ||
        !AXValueGetValue((__bridge AXValueRef)sObj, kAXValueCGSizeType, &s))
        return NO;
    *out = CGRectMake(p.x, p.y, s.width, s.height);
    return YES;
}
static void postShortcutToPid(pid_t pid, CGKeyCode key, CGEventFlags mods) {
    CGEventSourceRef src = CGEventSourceCreate(kCGEventSourceStatePrivate);
    CGEventFlags keep =
        kCGEventFlagMaskNumericPad | kCGEventFlagMaskSecondaryFn | kCGEventFlagMaskNonCoalesced;
    CGEventRef d = CGEventCreateKeyboardEvent(src, key, true);
    CGEventRef u = CGEventCreateKeyboardEvent(src, key, false);
    if (d && u) {
        CGEventSetFlags(d, (CGEventGetFlags(d) & keep) | mods);
        CGEventSetFlags(u, (CGEventGetFlags(u) & keep) | mods);
        CGEventPostToPid(pid, d);
        CGEventPostToPid(pid, u);
    }
    if (d)
        CFRelease(d);
    if (u)
        CFRelease(u);
    if (src)
        CFRelease(src);
}
static BOOL hasDigit(NSString *s) {
    return s.length > 0 &&
           [s rangeOfCharacterFromSet:[NSCharacterSet decimalDigitCharacterSet]].location != NSNotFound;
}
static BOOL isToolbarRailTickLabel(NSString *s) {
    if (s.length < 4 || !hasDigit(s))
        return NO;
    return [s rangeOfString:@":"].location != NSNotFound ||
           [s rangeOfString:@"："].location != NSNotFound;
}
static BOOL isNavRailTickLabel(NSString *s) {
    if (s.length < 5 || !hasDigit(s))
        return NO;
    NSString *low = [s lowercaseString];
    return [low containsString:@"jump to user message"] || [s containsString:@"跳转到用户消息"] ||
           [s containsString:@"跳至使用者訊息"];
}
static void collectPromptRailTicks(AXUIElementRef root, int depth, int *budget, BOOL inToolbar,
                                   NSMutableArray *toolbarTicks, NSMutableArray *navTicks) {
    if (!root || depth > 22 || (*budget)-- <= 0)
        return;
    NSString *role = axStr(root, kAXRoleAttribute);
    if ([role isEqualToString:(__bridge NSString *)kAXButtonRole]) {
        NSArray *cls = axArr(root, CFSTR("AXDOMClassList"));
        if ([cls containsObject:@"sr-only"])
            return;
        CGRect r;
        if (axFrame(root, &r) && (r.size.height < 2 || r.size.width < 2))
            return;
        NSString *desc = axStr(root, kAXDescriptionAttribute) ?: axStr(root, kAXTitleAttribute);
        if (isNavRailTickLabel(desc))
            [navTicks addObject:(__bridge id)root];
        else if (inToolbar && isToolbarRailTickLabel(desc))
            [toolbarTicks addObject:(__bridge id)root];
        return;
    }
    BOOL nextInToolbar = inToolbar || [role isEqualToString:(__bridge NSString *)kAXToolbarRole];
    for (id child in axArr(root, kAXChildrenAttribute))
        collectPromptRailTicks((__bridge AXUIElementRef)child, depth + 1, budget, nextInToolbar,
                               toolbarTicks, navTicks);
}
static pid_t railPid, lastAxPid;
static NSInteger railCount, railIdx;
static double railTime, lastAxTime, stuckAnchorY = -1;
static BOOL jumpViaPromptRail(AXUIElementRef win, pid_t pid, int dir) {
    int budget = 2500;
    NSMutableArray *toolbarTicks = [NSMutableArray array], *navTicks = [NSMutableArray array];
    collectPromptRailTicks(win, 0, &budget, NO, toolbarTicks, navTicks);
    NSArray *ticks = navTicks.count ? navTicks : toolbarTicks;
    if (!ticks.count)
        return NO;
    NSInteger active = -1;
    for (NSInteger i = 0; i < (NSInteger)ticks.count; i++) {
        id cur = axAttr((__bridge AXUIElementRef)ticks[i], CFSTR("AXARIACurrent"));
        if (([cur isKindOfClass:[NSString class]] && [cur isEqualToString:@"true"]) ||
            ([cur isKindOfClass:[NSNumber class]] && [cur boolValue])) {
            active = i;
            break;
        }
    }
    double t = now();
    NSInteger base = active;
    if (pid == railPid && (NSInteger)ticks.count == railCount && t - railTime < 1.2 &&
        railIdx >= 0 && railIdx < (NSInteger)ticks.count)
        base = railIdx;
    else if (base < 0)
        base = (dir < 0) ? (NSInteger)ticks.count : -1;
    NSInteger next = MIN((NSInteger)ticks.count - 1, MAX(0, base + dir));
    AXUIElementPerformAction((__bridge AXUIElementRef)ticks[next], kAXPressAction);
    railPid = pid;
    railCount = (NSInteger)ticks.count;
    railIdx = next;
    railTime = t;
    return YES;
}
static void collectChatAreas(AXUIElementRef el, int depth, int *budget, NSMutableArray *webs,
                             NSMutableArray *scrolls) {
    if (!el || depth > 14 || (*budget)-- <= 0)
        return;
    NSString *role = axStr(el, kAXRoleAttribute);
    CGRect r;
    if (role && axFrame(el, &r) && r.size.width >= 240 && r.size.height >= 160) {
        if ([role isEqualToString:@"AXWebArea"]) {
            [webs addObject:(__bridge id)el];
            return;
        }
        if ([role isEqualToString:(__bridge NSString *)kAXScrollAreaRole] ||
            [role isEqualToString:@"AXCollection"] ||
            [role isEqualToString:(__bridge NSString *)kAXListRole])
            [scrolls addObject:(__bridge id)el];
    }
    for (id child in axArr(el, kAXChildrenAttribute))
        collectChatAreas((__bridge AXUIElementRef)child, depth + 1, budget, webs, scrolls);
}
static BOOL hasNonEmptyText(AXUIElementRef el, int depth) {
    if (!el || depth > 3)
        return NO;
    NSString *role = axStr(el, kAXRoleAttribute);
    if ([role isEqualToString:(__bridge NSString *)kAXButtonRole] ||
        [role isEqualToString:(__bridge NSString *)kAXToolbarRole])
        return NO;
    if ([role isEqualToString:(__bridge NSString *)kAXStaticTextRole]) {
        NSString *v = axStr(el, kAXValueAttribute) ?: axStr(el, kAXDescriptionAttribute);
        return [v stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]].length > 0;
    }
    for (id child in axArr(el, kAXChildrenAttribute))
        if (hasNonEmptyText((__bridge AXUIElementRef)child, depth + 1))
            return YES;
    return NO;
}
static int classifyNode(AXUIElementRef el, BOOL *outRight) {
    *outRight = NO;
    NSMutableString *bag = [NSMutableString string];
    for (id c in axArr(el, CFSTR("AXDOMClassList")))
        if ([c isKindOfClass:[NSString class]])
            [bag appendFormat:@" %@ ", [c lowercaseString]];
    NSString *domId = [axStr(el, CFSTR("AXDOMIdentifier")) lowercaseString];
    NSString *desc = [axStr(el, kAXDescriptionAttribute) lowercaseString];
    NSString *sub = [axStr(el, kAXSubroleAttribute) lowercaseString];
    if (domId.length)
        [bag appendFormat:@" %@ ", domId];
    if (desc.length && desc.length < 120)
        [bag appendFormat:@" %@ ", desc];
    if (sub.length)
        [bag appendFormat:@" %@ ", sub];
    if (!bag.length)
        return 0;
    for (NSString *bad in @[ @"composer", @"chat-input", @"prompt-input", @"prompt-editor", @"sidebar", @"code-block" ])
        if ([bag containsString:bad])
            return -1;
    for (NSString *r in @[ @" justify-end ", @" self-end ", @" items-end ", @" ml-auto " ])
        if ([bag containsString:r])
            *outRight = YES;
    if ([bag containsString:@"assistant"] || [bag containsString:@"model-response"] ||
        [bag containsString:@"agent-message"])
        return 0;
    for (NSString *hit in @[
             @"user-message", @"user_message", @"usermessage", @"user-query", @"query-text",
             @"author-user", @"from-user", @"role-user", @"human-message", @"chat-message-user",
             @"interactive-request", @"user-turn", @"user-bubble"
         ])
        if ([bag containsString:hit])
            return 1;
    return 0;
}
static void scanMessages(AXUIElementRef el, int depth, int *budget, CGRect areaRect,
                         CGFloat *composerTop, NSMutableArray *semantic, NSMutableArray *geo,
                         NSMutableArray *xMins, NSMutableArray *xMaxs) {
    if (!el || depth > 28 || (*budget)-- <= 0)
        return;
    NSString *role = axStr(el, kAXRoleAttribute);
    if ([role isEqualToString:(__bridge NSString *)kAXButtonRole] ||
        [role isEqualToString:(__bridge NSString *)kAXToolbarRole] ||
        [role isEqualToString:(__bridge NSString *)kAXMenuRole] ||
        [role isEqualToString:(__bridge NSString *)kAXMenuBarRole] ||
        [role isEqualToString:(__bridge NSString *)kAXPopUpButtonRole])
        return;
    CGRect r = CGRectZero;
    BOOL hasRect = axFrame(el, &r);
    if ([role isEqualToString:(__bridge NSString *)kAXTextAreaRole] ||
        [role isEqualToString:(__bridge NSString *)kAXTextFieldRole] ||
        [role isEqualToString:(__bridge NSString *)kAXComboBoxRole]) {
        if (hasRect && r.size.width >= 120 && r.origin.y >= areaRect.origin.y + areaRect.size.height * 0.45 &&
            r.origin.y < *composerTop)
            *composerTop = r.origin.y;
        return;
    }
    if (hasRect && areaRect.size.width >= 640 && r.size.width > 0 && r.size.width < 340 &&
        CGRectGetMaxX(r) <= areaRect.origin.x + 350 && r.size.height >= areaRect.size.height * 0.5)
        return;
    BOOL rightHint = NO;
    int cls = classifyNode(el, &rightHint);
    if (cls < 0)
        return;
    CGFloat minColX = areaRect.origin.x + (areaRect.size.width >= 720 ? 180 : 0);
    if (hasRect && r.origin.x >= minColX - 16 && r.size.width >= 28 && r.size.height >= 16 &&
        r.size.height <= 2400) {
        if (cls == 1 && hasNonEmptyText(el, 0)) {
            [semantic addObject:@{@"el" : (__bridge id)el, @"y" : @(r.origin.y), @"h" : @(r.size.height), @"w" : @(r.size.width)}];
            return;
        }
        if (([role isEqualToString:(__bridge NSString *)kAXGroupRole] || [role isEqualToString:@"AXArticle"] ||
             [role isEqualToString:(__bridge NSString *)kAXRowRole] || [role isEqualToString:(__bridge NSString *)kAXCellRole]) &&
            hasNonEmptyText(el, 0)) {
            if (r.size.width >= 160 && r.size.width <= areaRect.size.width * 0.96) {
                [xMins addObject:@(r.origin.x)];
                [xMaxs addObject:@(CGRectGetMaxX(r))];
            }
            [geo addObject:@{
                @"el" : (__bridge id)el,
                @"x" : @(r.origin.x),
                @"maxX" : @(CGRectGetMaxX(r)),
                @"y" : @(r.origin.y),
                @"w" : @(r.size.width),
                @"h" : @(r.size.height),
                @"right" : @(rightHint)
            }];
        }
    }
    for (id child in axArr(el, kAXChildrenAttribute))
        scanMessages((__bridge AXUIElementRef)child, depth + 1, budget, areaRect, composerTop,
                     semantic, geo, xMins, xMaxs);
}
static void jumpPromptAttempt(int dir, int retriesLeft) {
    NSRunningApplication *front = NSWorkspace.sharedWorkspace.frontmostApplication;
    if (!front)
        return;
    pid_t pid = front.processIdentifier;
    NSString *bundle = front.bundleIdentifier ?: @"";
    if ([bundle isEqualToString:@"com.google.antigravity"]) {
        postShortcutToPid(pid, dir < 0 ? kVK_ANSI_LeftBracket : kVK_ANSI_RightBracket,
                          kCGEventFlagMaskCommand | kCGEventFlagMaskAlternate);
        return;
    }
    BOOL isCodex = [bundle isEqualToString:@"com.openai.codex"];
    AXUIElementRef app = AXUIElementCreateApplication(pid);
    if (!app) {
        if (isCodex)
            postShortcutToPid(pid, dir < 0 ? kVK_UpArrow : kVK_DownArrow, kCGEventFlagMaskAlternate);
        return;
    }
    AXUIElementSetAttributeValue(app, CFSTR("AXManualAccessibility"), kCFBooleanTrue);
    AXUIElementSetAttributeValue(app, CFSTR("AXEnhancedUserInterface"), kCFBooleanTrue);
    id winObj = axAttr(app, kAXFocusedWindowAttribute);
    if (!winObj) {
        NSArray *wins = axArr(app, kAXWindowsAttribute);
        winObj = wins.firstObject;
    }
    CFRelease(app);
    if (!winObj) {
        if (isCodex)
            postShortcutToPid(pid, dir < 0 ? kVK_UpArrow : kVK_DownArrow, kCGEventFlagMaskAlternate);
        return;
    }
    AXUIElementRef win = (__bridge AXUIElementRef)winObj;
    if (jumpViaPromptRail(win, pid, dir))
        return;
    if (isCodex) {
        postShortcutToPid(pid, dir < 0 ? kVK_UpArrow : kVK_DownArrow, kCGEventFlagMaskAlternate);
        return;
    }
    CGRect winRect = CGRectZero;
    axFrame(win, &winRect);
    NSMutableArray *webs = [NSMutableArray array], *scrolls = [NSMutableArray array];
    int areaBudget = 800;
    collectChatAreas(win, 0, &areaBudget, webs, scrolls);
    NSArray *candidates = webs.count ? webs : scrolls;
    if (!candidates.count) {
        if (retriesLeft > 0)
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(60 * NSEC_PER_MSEC)),
                           dispatch_get_main_queue(), ^{
                             jumpPromptAttempt(dir, retriesLeft - 1);
                           });
        return;
    }
    CGPoint mouse = pos();
    id bestAreaObj = candidates.firstObject;
    CGFloat bestScore = -1;
    for (id a in candidates) {
        CGRect r;
        if (!axFrame((__bridge AXUIElementRef)a, &r))
            continue;
        CGFloat score = r.size.width * r.size.height + (CGRectContainsPoint(r, mouse) ? 1e9 : 0);
        if (score > bestScore) {
            bestScore = score;
            bestAreaObj = a;
        }
    }
    AXUIElementRef area = (__bridge AXUIElementRef)bestAreaObj;
    CGRect areaRect = winRect;
    axFrame(area, &areaRect);
    CGFloat composerTop = CGRectGetMaxY(areaRect);
    NSMutableArray *semantic = [NSMutableArray array], *geo = [NSMutableArray array];
    NSMutableArray *xMins = [NSMutableArray array], *xMaxs = [NSMutableArray array];
    int scanBudget = 4500;
    scanMessages(area, 0, &scanBudget, areaRect, &composerTop, semantic, geo, xMins, xMaxs);
    NSMutableArray *raw = [NSMutableArray array];
    if (semantic.count > 0) {
        [raw addObjectsFromArray:semantic];
    } else if (geo.count > 0 && xMins.count >= 2) {
        [xMins sortUsingSelector:@selector(compare:)];
        [xMaxs sortUsingSelector:@selector(compare:)];
        CGFloat streamLeft = [xMins[(NSUInteger)(xMins.count * 0.15)] doubleValue];
        CGFloat streamRight = [xMaxs[(NSUInteger)(xMaxs.count * 0.85)] doubleValue];
        CGFloat streamW = streamRight - streamLeft;
        if (streamW >= 200) {
            for (NSDictionary *g in geo) {
                CGFloat x = [g[@"x"] doubleValue], maxX = [g[@"maxX"] doubleValue], w = [g[@"w"] doubleValue];
                BOOL rightCls = [g[@"right"] boolValue];
                if ((rightCls && w <= streamW * 0.9) ||
                    (x >= streamLeft + 40 && maxX >= streamRight - 64 && maxX <= streamRight + 40 &&
                     w <= streamW * 0.88))
                    [raw addObject:g];
            }
        }
    }
    if (!raw.count) {
        if (retriesLeft > 0)
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(60 * NSEC_PER_MSEC)),
                           dispatch_get_main_queue(), ^{
                             jumpPromptAttempt(dir, retriesLeft - 1);
                           });
        return;
    }
    [raw sortUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
      CGFloat ya = [a[@"y"] doubleValue], yb = [b[@"y"] doubleValue];
      if (fabs(ya - yb) > 4)
          return ya < yb ? NSOrderedAscending : NSOrderedDescending;
      CGFloat aa = [a[@"w"] doubleValue] * [a[@"h"] doubleValue];
      CGFloat ab = [b[@"w"] doubleValue] * [b[@"h"] doubleValue];
      return aa > ab ? NSOrderedAscending : NSOrderedDescending;
    }];
    NSMutableArray *bubbles = [NSMutableArray array];
    for (NSDictionary *item in raw) {
        CGFloat y = [item[@"y"] doubleValue];
        NSDictionary *prev = bubbles.lastObject;
        if (prev) {
            CGFloat py = [prev[@"y"] doubleValue], ph = [prev[@"h"] doubleValue];
            if (fabs(y - py) < 28 || (y >= py && y < py + MIN(ph, 120)))
                continue;
        }
        [bubbles addObject:item];
    }
    CGFloat viewTop = MAX(winRect.origin.y, areaRect.origin.y) + 40;
    CGFloat anchorY = viewTop + 48;
    double t = now();
    CGFloat refY = (pid == lastAxPid && t - lastAxTime < 2.5 && stuckAnchorY > 0) ? stuckAnchorY : anchorY;
    NSDictionary *target = nil;
    if (dir < 0) {
        for (NSInteger i = (NSInteger)bubbles.count - 1; i >= 0; i--) {
            if ([bubbles[i][@"y"] doubleValue] < refY - 24) {
                target = bubbles[i];
                break;
            }
        }
        if (!target)
            target = bubbles.firstObject;
    } else {
        for (NSDictionary *b in bubbles) {
            if ([b[@"y"] doubleValue] > refY + 24) {
                target = b;
                break;
            }
        }
        if (!target)
            target = bubbles.lastObject;
    }
    if (!target)
        return;
    AXUIElementRef targetEl = (__bridge AXUIElementRef)target[@"el"];
    AXUIElementPerformAction(targetEl, CFSTR("AXScrollToVisible"));
    CGRect afterRect = CGRectZero;
    if (axFrame(targetEl, &afterRect)) {
        CGFloat dy = anchorY - afterRect.origin.y;
        if (CGRectContainsPoint(areaRect, mouse) && fabs(dy) > 20 && fabs(dy) < 3000) {
            int rem = (int)round(dy);
            while (rem != 0) {
                int step = rem > 280 ? 280 : (rem < -280 ? -280 : rem);
                CGEventRef se = CGEventCreateScrollWheelEvent(NULL, kCGScrollEventUnitPixel, 1, step);
                if (se) {
                    CGEventPost(kCGHIDEventTap, se);
                    CFRelease(se);
                }
                rem -= step;
            }
            axFrame(targetEl, &afterRect);
        }
        lastAxPid = pid;
        lastAxTime = t;
        stuckAnchorY = fabs(afterRect.origin.y - anchorY) > 28 ? afterRect.origin.y : -1;
    }
}
static void jumpPrompt(int dir) {
    jumpPromptAttempt(dir, 3);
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
// Require two complete taps. A hold, key repeat or intervening key cancels the pair.
static void numLock(BOOL down, BOOL repeat, double time) {
    if (repeat) {
        cancelNumLock();
    } else if (down) {
        if (numDown < 0)
            numDown = time;
    } else if (numDown >= 0) {
        double pressed = numDown;
        numDown = -1;
        if (time - pressed > doubleTapSeconds)
            cancelNumLock();
        else if (firstDown >= 0 && pressed - firstDown <= doubleTapSeconds)
            mode(!enabled);
        else
            firstDown = pressed;
    }
}
static BOOL handleWithFlags(int k, BOOL down, BOOL repeat, BOOL cmd) {
    if (k == kVK_ANSI_KeypadClear) {
        numLock(down, repeat, now());
        return YES;
    }
    if (down) {
        cancelNumLock();
        if (!isPlusMinus(k) || cmd) {
            scrollTapKey = 0;
            scrollDown = scrollFirstDown = -1;
        }
    }
    if (!enabled)
        return NO;
    BOOL known = k == 65 || k == 67 || k == 69 || k == 75 || k == 76 || k == 78;
    for (int i = 0; i < 10; i++)
        if (k == codes[i])
            known = YES;
    if (!known)
        return NO;
    if (cmd && isPlusMinus(k)) {
        held[k] = NO;
        if (!held[kVK_ANSI_KeypadMinus] && !held[kVK_ANSI_KeypadPlus])
            fastScroll = NO;
        if (down && !repeat) {
            int dir = (k == kVK_ANSI_KeypadMinus) ? -1 : 1;
            if (testing)
                testJumps += dir;
            else
                dispatch_async(dispatch_get_main_queue(), ^{
                  jumpPrompt(dir);
                });
        }
        return YES;
    }
    if (repeat || held[k] == down) {
        if (repeat && isPlusMinus(k))
            scrollDown = -1;
        return YES;
    }
    held[k] = down;
    scrollTap(k, down, now());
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
static BOOL handle(int k, BOOL down, BOOL repeat) {
    return handleWithFlags(k, down, repeat, NO);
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
    BOOL cmd = (CGEventGetFlags(e) & kCGEventFlagMaskCommand) != 0;
    return handleWithFlags(k, t == kCGEventKeyDown,
                           CGEventGetIntegerValueField(e, kCGKeyboardEventAutorepeat), cmd)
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
            numLock(YES, NO, 1.0);
            numLock(NO, NO, 1.1);
            assert(!enabled);
            numLock(YES, NO, 1.6);
            numLock(NO, NO, 1.7);
            assert(!enabled);
            handle(0, YES, NO);
            numLock(YES, NO, 1.8);
            numLock(NO, NO, 1.9);
            assert(!enabled);
            numLock(YES, NO, 2.0);
            numLock(YES, YES, 2.1);
            numLock(NO, NO, 2.2);
            assert(!enabled);
            numLock(YES, NO, 3.0);
            numLock(NO, NO, 4.0);
            assert(!enabled);
            assert(handle(71, YES, NO) && handle(71, NO, NO) && !enabled);
            assert(handle(71, YES, NO) && handle(71, NO, NO) && enabled);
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
            handle(78, YES, NO);
            assert(scrollLines() == 2);
            handle(78, NO, NO);
            assert(scrollLines() == 0);
            // Rapid second press on '-' triggers fast upward scroll (8 lines) and keeps it across key-repeat.
            handle(78, YES, NO);
            assert(scrollLines() == 8);
            handle(78, YES, YES);
            assert(scrollLines() == 8);
            handle(78, NO, NO);
            assert(scrollLines() == 0);
            // Long hold does not count as first tap for fast scroll.
            cancelScrollTap();
            held[78] = YES;
            scrollTap(78, YES, 10.0);
            held[78] = NO;
            scrollTap(78, NO, 10.3);
            held[78] = YES;
            scrollTap(78, YES, 10.35);
            assert(scrollLines() == 2);
            held[78] = NO;
            scrollTap(78, NO, 10.4);
            // Second press at 0.30s (> 0.25s) stays normal speed.
            held[78] = YES;
            scrollTap(78, YES, 10.7);
            assert(scrollLines() == 2);
            held[78] = NO;
            scrollTap(78, NO, 10.75);
            // Second press within 0.25s (10.7 -> 10.9 = 0.20s) enters fast scroll.
            held[78] = YES;
            scrollTap(78, YES, 10.9);
            assert(scrollLines() == 8);
            held[78] = NO;
            scrollTap(78, NO, 10.95);
            // '+' single vs double press downward scroll.
            handle(69, YES, NO);
            assert(scrollLines() == -2 && testEvents == 8);
            handle(69, NO, NO);
            handle(69, YES, NO);
            assert(scrollLines() == -8);
            handle(69, NO, NO);
            assert(scrollLines() == 0 && !handle(kVK_Delete, YES, NO));
            // Command + '-' / '+' jumps to previous / next prompt without scrolling.
            testJumps = 0;
            assert(handleWithFlags(78, YES, NO, YES) && testJumps == -1 && scrollLines() == 0);
            assert(handleWithFlags(78, YES, YES, YES) && testJumps == -1);
            assert(handleWithFlags(78, NO, NO, YES) && scrollLines() == 0);
            assert(handleWithFlags(69, YES, NO, YES) && testJumps == 0 && scrollLines() == 0);
            assert(handleWithFlags(69, NO, NO, YES) && scrollLines() == 0);
            // Num Lock double-tap now also requires <= 0.25s (0.30s gap does not toggle).
            numLock(YES, NO, 5.0);
            numLock(NO, NO, 5.05);
            assert(enabled);
            numLock(YES, NO, 5.35);
            numLock(NO, NO, 5.4);
            assert(enabled);
            numLock(YES, NO, 5.55);
            numLock(NO, NO, 5.6);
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
        [menu addItemWithTitle:@"切换鼠标 / 数字（双按 Num Lock）"
                        action:@selector(change:)
                 keyEquivalent:@""]
            .target = ctl;
        [menu addItemWithTitle:@"0 或 5 左键 · . 右键 · Enter 双击"
                        action:nil
                 keyEquivalent:@""];
        [menu addItemWithTitle:@"按住 0 拖动 · − 上滚 · + 下滚（双按加速）"
                        action:nil
                 keyEquivalent:@""];
        [menu addItemWithTitle:@"⌘− 上一提问 · ⌘+ 下一提问（Agent 对话）"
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
