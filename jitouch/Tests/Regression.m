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

int main(void) {
    @autoreleasepool {
        assert([(NSString *)appID hasPrefix:@"com.jitouch.tests."]);
        testPreferences();
        testDisabledInput();
        testMenuSync();
        CFPreferencesSetMultiple(NULL, (CFArrayRef)settings.allKeys, appID,
                                 kCFPreferencesCurrentUser, kCFPreferencesAnyHost);
        CFPreferencesAppSynchronize(appID);
    }
    return 0;
}
