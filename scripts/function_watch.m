// Observe USB service attachment only. No keyboard input is opened or captured.
#import <Foundation/Foundation.h>
#import <IOKit/IOKitLib.h>

static void attached(void *ctx, io_iterator_t iterator) {
    io_object_t service;
    BOOL found = NO;
    while ((service = IOIteratorNext(iterator))) {
        IOObjectRelease(service);
        found = YES;
    }
    if (!found) return;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC), dispatch_get_main_queue(), ^{
        @autoreleasepool {
            NSString *path = [NSBundle.mainBundle.executablePath.stringByDeletingLastPathComponent
                              stringByAppendingPathComponent:@"function_keys.py"];
            NSTask *task = [NSTask new];
            task.launchPath = @"/usr/bin/python3";
            task.arguments = @[@"-B", path, @"apply"];
            [task launch];
            [task waitUntilExit];
            if (task.terminationStatus) NSLog(@"Function key configuration was not applied");
        }
    });
}

int main(void) {
    @autoreleasepool {
        IONotificationPortRef port = IONotificationPortCreate(kIOMainPortDefault);
        if (!port) return 1;
        IONotificationPortSetDispatchQueue(port, dispatch_get_main_queue());
        NSDictionary *criteria = @{ @kIOProviderClassKey: @"AppleUserHIDEventService",
                                    @kIOPropertyMatchKey: @{@"VendorID":@7247, @"ProductID":@99,
                                        @"Transport":@"USB", @"PrimaryUsagePage":@1, @"PrimaryUsage":@6} };
        io_iterator_t iterator;
        if (IOServiceAddMatchingNotification(port, kIOFirstMatchNotification,
              (__bridge_retained CFDictionaryRef)criteria, attached, NULL, &iterator)) return 2;
        attached(NULL, iterator);
        dispatch_main();
    }
}
