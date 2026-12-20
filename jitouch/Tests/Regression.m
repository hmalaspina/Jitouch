#import "Settings.h"
#import "GestureCatalog.h"
#import "PrefsWindowController.h"
// Include the implementation to exercise the private callbacks without a live tap.
#import "Gesture.m"
#import <assert.h>

static void testPreferences(void) {
    [Settings loadSettings];
    assert(enAll && enTPAll && enMMAll && [settings[@"ShowIcon"] boolValue]);
    assert(trackpadCommands.count && magicMouseCommands.count && recognitionCommands.count);
    assert([trackpadCommands isEqual:[Settings defaultCommandsForDevice:TRACKPAD]]);
    [Settings setKey:@"Sensitivity" with:@9];
    [Settings setKey:@"ClickSpeed" with:@0.15f];
    [Settings setKey:@"charRegIndexRingDistance" with:@0.51f];
    [Settings setKey:@"LogLevel" withInt:2];
    [Settings setKey:@"enAll" withInt:0];
    [Settings setKey:@"TrackpadCommands" with:@[]];
    [Settings loadSettings2:settings];
    assert(stvt == 9 && clickSpeed == 0.15f && charRegIndexRingDistance == 0.51f);
    assert(logLevel == 2 && !enAll && trackpadCommands.count == 0);

    CFPreferencesSetAppValue(CFSTR("ShowIcon"), NULL, appID);
    assert(CFPreferencesAppSynchronize(appID));
    [Settings loadSettings];
    assert([settings[@"ShowIcon"] boolValue] && !enAll && stvt == 9);
    assert(trackpadCommands && !trackpadCommands.count);
    puts("PASS preferences: first launch, edits, reload and partial defaults");
}

@interface JitouchAppDelegate (TestActions)
- (void)switchChange:(id)sender;
@end
@interface TestMenuDelegate : JitouchAppDelegate
@end
@implementation TestMenuDelegate
// Do not broadcast test state to a running preference pane.
- (void)saveSettings { [Settings setKey:@"enAll" withInt:enAll]; }
@end

static void testDisabledInput(void) {
    CGEventRef event = CGEventCreate(NULL);
    assert(event);
    enAll = 0;
    enTPAll = enMMAll = 1;
    trackpadHasTwoFingers = YES;
    magicMouseThreeFingerFlag = 1;
    enCharRegMM = 1;
    assert(CGEventCallback(NULL, kCGEventLeftMouseDown, event, NULL) == event);
    assert(CGEventCallback(NULL, kCGEventScrollWheel, event, NULL) == event);
    assert(CGEventCallback(NULL, kCGEventMouseMoved, event, NULL) == event);
    turnOffGestures();
    Finger fingers[2] = {0};
    trackpadCallback(NULL, fingers, 2, 1, 0);
    assert(!trackpadNFingers && !trackpadHasTwoFingers);
    enAll = 1;
    enCharRegMM = 0;
    assert(CGEventCallback(NULL, kCGEventLeftMouseDown, event, NULL) == event);
    trackpadHasTwoFingers = YES;
    assert(CGEventCallback(NULL, kCGEventLeftMouseDown, event, NULL) == NULL);
    enTPAll = 0;
    assert(CGEventCallback(NULL, kCGEventLeftMouseDown, event, NULL) == event);
    turnOffGestures();
    CFRelease(event);
    puts("PASS input filtering: disabled, re-enabled and trackpad disabled");
}

static void testMenuSync(void) {
    [NSApplication sharedApplication];
    [Settings setKey:@"ShowIcon" withInt:0];
    enAll = 1;
    TestMenuDelegate *delegate = [[[TestMenuDelegate alloc] init] autorelease];
    PrefsWindowController *controller = [PrefsWindowController sharedController];
    [controller loadWindow];
    NSSwitch *toggle = [controller valueForKey:@"swAll"];
    NSSlider *slider = [controller valueForKey:@"sdSensitivity"];
    assert(toggle.state && slider.enabled);
    [delegate switchChange:nil];
    assert(!toggle.state && !slider.enabled && ![settings[@"enAll"] boolValue]);
    [delegate switchChange:nil];
    assert(toggle.state && slider.enabled && [settings[@"enAll"] boolValue]);
    puts("PASS menu toggle synchronizes the open preferences controls");
}

static NSArray *mappingTree(NSString *action) {
    return @[
        @{@"Application": @"All Applications", @"Gestures": @[
            @{@"Gesture": @"Tap", @"Command": action, @"Enable": @1}]},
        @{@"Application": @"Chrome", @"Gestures": @[
            @{@"Gesture": @"Tap", @"Command": @"Off", @"Enable": @0},
            @{@"Gesture": @"All Unassigned Gestures", @"Command": @"Catch", @"Enable": @1}]}
    ];
}

static void testConcurrentMappings(void) {
    settings[@"TrackpadCommands"] = mappingTree(@"First");
    [Settings loadSettings2:settings];
    NSDictionary *old = [Settings mappingForDevice:TRACKPAD application:nil gesture:@"Tap" includeUnassigned:YES];
    assert(![Settings mappingForDevice:TRACKPAD application:@"Google Chrome" gesture:@"Tap" includeUnassigned:NO]);
    NSDictionary *fallback = [Settings mappingForDevice:TRACKPAD application:@"Google Chrome" gesture:@"Tap" includeUnassigned:YES];
    assert([fallback[@"Command"] isEqual:@"Catch"]);
    dispatch_group_t readers = dispatch_group_create();
    for (int i = 0; i < 4; i++) {
        dispatch_group_async(readers, dispatch_get_global_queue(QOS_CLASS_DEFAULT, 0), ^{
            for (int j = 0; j < 10000; j++) @autoreleasepool {
                NSDictionary *command = [Settings mappingForDevice:TRACKPAD application:@"Finder" gesture:@"Tap" includeUnassigned:YES];
                assert([command[@"Command"] isEqual:@"First"] || [command[@"Command"] isEqual:@"Second"]);
            }
        });
    }
    for (int i = 0; i < 1000; i++) @autoreleasepool {
        settings[@"TrackpadCommands"] = mappingTree(i % 2 ? @"Second" : @"First");
        [Settings loadSettings2:settings];
    }
    dispatch_group_wait(readers, DISPATCH_TIME_FOREVER);
    dispatch_release(readers);
    assert([old[@"Command"] isEqual:@"First"]);
    puts("PASS 40000 concurrent mapping lookups, 1000 reloads and fallback rules");
}

static void testWindows(void) {
    CGFloat x = 1, y = 2;
    assert(!getWindowPos(NULL, &x, &y) && !getWindowSize(NULL, &x, &y));
    assert(!setWindowSize2(NULL, 0, 0, 0, 0));
    assert(!nameOfAxui(NULL));
    AXUIElementRef own = AXUIElementCreateApplication(getpid());
    assert(isOwnProcessElement(own));
    assert(!setWindowSize(own, 100, 100));
    SizeHistoryKey *a = [[[SizeHistoryKey alloc] initWithKey:own] autorelease];
    SizeHistoryKey *b = [[[SizeHistoryKey alloc] initWithKey:own] autorelease];
    CFRelease(own);
    NSDictionary *history = @{a: @"saved"};
    assert([history[b] isEqual:@"saved"] && ![a isEqual:@"other"]);
    puts("PASS missing windows, own-process protection and window history keys");
}

int main(void) {
    @autoreleasepool {
        assert([(NSString *)appID hasPrefix:@"com.jitouch.tests."]);
        testPreferences();
        testDisabledInput();
        testMenuSync();
        testConcurrentMappings();
        testWindows();
        CFPreferencesSetMultiple(NULL, (CFArrayRef)settings.allKeys, appID,
                                 kCFPreferencesCurrentUser, kCFPreferencesAnyHost);
        CFPreferencesAppSynchronize(appID);
    }
    return 0;
}
