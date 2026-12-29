#import "Settings.h"
#import <ServiceManagement/ServiceManagement.h>
#import "GestureCatalog.h"
#import "PrefsWindowController.h"
// Include the implementation to exercise the private callbacks without a live tap.
#import "Gesture.m"
JTStrokeRecognizer *JTMouseRecognizerForTesting(void);
BOOL JTMouseStrokeCancelled(void);
BOOL JTHasHintTimer(void);
extern void (^JTTestGestureHandler)(NSString *, int);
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
    [Settings publishSettings];
    assert(stvt == 9 && clickSpeed == 0.15f && charRegIndexRingDistance == 0.51f);
    assert(logLevel == 2 && !enAll && trackpadCommands.count == 0);

    CFPreferencesSetAppValue(CFSTR("ShowIcon"), NULL, appID);
    assert(CFPreferencesAppSynchronize(appID));
    [Settings loadSettings];
    assert([settings[@"ShowIcon"] boolValue] && !enAll && stvt == 9);
    assert(trackpadCommands && !trackpadCommands.count);
    puts("PASS preferences: first launch, edits, reload and partial defaults");
}

@interface FailedSaveSettings : Settings
@end
@implementation FailedSaveSettings
+ (BOOL)synchronizePreferences { return NO; }
@end

static void testInvalidPreferences(void) {
    NSDictionary *original = [settings copy];
    __block int warnings = 0;
    id observer = [NSNotificationCenter.defaultCenter addObserverForName:JTSettingsSaveFailed
        object:nil queue:nil usingBlock:^(NSNotification *note) { warnings++; }];
    BOOL saved = [FailedSaveSettings setValues:@{@"Sensitivity":@5, @"LastTab":@"Test"}];
    [NSNotificationCenter.defaultCenter removeObserver:observer];
    assert(!saved && warnings == 1 && [settings isEqual:original]);
    assert(CFPreferencesAppSynchronize(appID));
    [Settings loadSettings];
    assert(stvt == 9 && !settings[@"LastTab"]);

    NSDictionary *good = @{@"Gesture":@"Tap", @"Command":@"Open", @"IsAction":@YES, @"Enable":@YES};
    NSArray *tree = @[@"bad", @{@"Application":@"All Applications", @"Gestures":@[
        good, @{}, @42, @{@"Gesture":@"X", @"Command":@"Open", @"Enable":@YES, @"IsAction":@YES,
                          @"OpenURL":@"file:///tmp/test"}]}];
    NSDictionary *invalid = @{@"Sensitivity":@999, @"ClickSpeed":@[], @"enAll":@"yes",
                              @"TrackpadCommands":tree, @"MagicMouseCommands":@42};
    CFPreferencesSetMultiple((__bridge CFDictionaryRef)invalid, NULL, appID, kCFPreferencesCurrentUser, kCFPreferencesAnyHost);
    assert(CFPreferencesAppSynchronize(appID));
    [Settings loadSettings];
    assert(!enAll && stvt == 4.6666f && clickSpeed == 0.25f && !magicMouseCommands.count);
    assert(trackpadCommands.count == 1 && [trackpadCommands[0][@"Gestures"] isEqual:@[good]]);
    NSArray *raw = (__bridge_transfer NSArray *)CFPreferencesCopyAppValue(CFSTR("TrackpadCommands"), appID);
    assert([raw isEqual:tree]);
    assert([Settings setValues:original]);
    [Settings loadSettings];
    puts("PASS failed preference batch rollback, warning and malformed saved settings");
}

// Each angle is one movement sample. Run the same traces through both
// independent recognizers before and after changes to the scoring engine.
static void testRecognition(void) {
    JTStrokeRecognizer *pad = [[JTStrokeRecognizer alloc] init];
    JTStrokeRecognizer *mouse = [[JTStrokeRecognizer alloc] init];
    const struct { const char *name; int count; int angles[8]; } traces[] = {
        {"?", 0, {}}, {"Right", 2, {0, 0}}, {"Left", 2, {179, -179}},
        {"Up", 2, {90, 90}}, {"Down", 2, {-90, -90}},
        {"A", 2, {65, -65}}, {"M", 4, {60, -60, 60, -60}},
        {"Z", 3, {0, -135, 0}}, {"Up-Right", 2, {90, 0}},
        {"Right-Left", 2, {0, 180}}, {"Left-Right", 2, {180, 0}},
        {"L", 2, {-90, 0}}, {"U", 3, {-90, 0, 90}},
    };
    for (size_t i = 0; i < sizeof(traces)/sizeof(traces[0]); i++) {
        [pad reset];
        [mouse reset];
        float x = 0, y = 0, top = 0, bottom = 0, left = 0, right = 0;
        for (int j = 0; j < traces[i].count; j++) {
            float angle = traces[i].angles[j] * M_PI / 180;
            assert([pad advance:angle]);
            assert([mouse advance:angle]);
            x += cosf(angle);
            y += sinf(angle);
            top = fmaxf(top, y);
            bottom = fminf(bottom, y);
            left = fminf(left, x);
            right = fmaxf(right, x);
        }
        assert(!strcmp(traces[i].name, [pad resultWithDeltaY:y width:right-left height:top-bottom].UTF8String));
        assert(!strcmp(traces[i].name, [mouse resultWithDeltaY:y width:right-left height:top-bottom].UTF8String));
    }
    // A boundary sample where rounding to the next score bin delayed cancellation.
    const int angles[] = {8, 142, -159, 176, -120, -159, 108, -100, -31, 72, 10, 51,
                          159, 128, 141, -87, -124, -46, -8, 67, 145, -100};
    [pad reset];
    for (int i = 0; i < 22; i++)
        assert([pad advance:angles[i] * M_PI / 180] == (i < 21));
    assert(![pad advance:NAN]);
    assert([[mouse resultWithDeltaY:0 width:1 height:1] isEqual:@"U"]);
    puts("PASS character and direction traces on both input devices");
}

static void testCancelledDrawing(void) {
    initializeStrokeInput();
    JTStrokeRecognizer *mouseDrawing = JTMouseRecognizerForTesting();
    mouseRecognizer(0, 0, 0);
    // The original engine cancels after 22 consecutive reversals.
    for (int i = 0; i < 21; i++) assert([mouseDrawing advance:i % 2 ? M_PI : 0]);
    assert(mouseRecognizer(-10, 0, 1));
    assert(JTMouseStrokeCancelled() && !inputState.cancelTrackpadRecognition && !JTHasHintTimer());
    assert(mouseRecognizer(20, 20, 1));
    assert(!mouseRecognizer(30, 30, 2));
    inputState.cancelTrackpadRecognition = 1;
    mouseRecognizer(0, 0, 0);
    assert(!JTMouseStrokeCancelled() && inputState.cancelTrackpadRecognition);
    turnOffGestures();
    assert(!mouseRecognizer(10, 10, 2));
    releaseStrokeInput();
    puts("PASS cancelled mouse strokes stay cancelled through release, independently of trackpad");
}

static void testDisabledInput(void) {
    CGEventRef event = CGEventCreate(NULL);
    assert(event);
    enAll = 0;
    enTPAll = enMMAll = 1;
    inputState.trackpadHasTwoFingers = YES;
    inputState.magicMouseThreeFingerFlag = 1;
    enCharRegMM = 1;
    assert(CGEventCallback(NULL, kCGEventLeftMouseDown, event, NULL) == event);
    assert(CGEventCallback(NULL, kCGEventScrollWheel, event, NULL) == event);
    assert(CGEventCallback(NULL, kCGEventMouseMoved, event, NULL) == event);
    turnOffGestures();
    Finger fingers[2] = {0};
    trackpadCallback(NULL, fingers, 2, 1, 0);
    assert(!inputState.trackpadNFingers && !inputState.trackpadHasTwoFingers);
    enAll = 1;
    enCharRegMM = 0;
    assert(CGEventCallback(NULL, kCGEventLeftMouseDown, event, NULL) == event);
    inputState.trackpadHasTwoFingers = YES;
    assert(CGEventCallback(NULL, kCGEventLeftMouseDown, event, NULL) == NULL);
    enTPAll = 0;
    assert(CGEventCallback(NULL, kCGEventLeftMouseDown, event, NULL) == event);
    turnOffGestures();
    CFRelease(event);
    puts("PASS input filtering: disabled, re-enabled and trackpad disabled");
}

// The driver can report one finger for a few frames at either end of
// a two-finger click. Feed both the contact stream and the native event tap.
static Finger tapContact(int identifier, BOOL right) {
    Finger contact = { .identifier = identifier, .state = MTTouchStateTouching, .size = 1 };
    contact.px = right ? 0.58 : 0.42;
    contact.py = 0.5;
    return contact;
}

static void tapFrame(double time, int count, BOOL tapOnLeft) {
    Finger fingers[] = {tapContact(1, tapOnLeft), tapContact(2, !tapOnLeft)};
    trackpadCallback(NULL, fingers, count, time, 0);
}

static void secondaryClick(void) {
    CGEventRef event = CGEventCreateMouseEvent(NULL, kCGEventRightMouseDown, CGPointZero, kCGMouseButtonRight);
    assert(event);
    assert(CGEventCallback(NULL, kCGEventRightMouseDown, event, NULL) == event);
    assert(CGEventGetType(event) == kCGEventRightMouseDown);
    CGEventSetType(event, kCGEventRightMouseUp);
    assert(CGEventCallback(NULL, kCGEventRightMouseUp, event, NULL) == event);
    assert(CGEventGetType(event) == kCGEventRightMouseUp);
    CFRelease(event);
}

static void testTrackpadSecondaryClick(void) {
    enAll = enTPAll = 1;
    enCharRegTP = enCharRegMM = enHanded = 0;
    NSMutableArray *recognized = [NSMutableArray array];
    JTTestGestureHandler = ^(NSString *gesture, int device) {
        assert(device == TRACKPAD);
        [recognized addObject:gesture];
    };
    for (int left = 0; left <= 1; left++) {
        enHanded = 0;
        // A physical click can arrive before or after the second finger lifts.
        for (int late = 0; late <= 1; late++) {
            tapFrame(1.00, 1, left);
            tapFrame(1.10, 2, left);
            if (!late) secondaryClick();
            tapFrame(1.18, 1, left);
            if (late) {
                tapFrame(1.209, 1, left);
                secondaryClick();
            }
            tapFrame(1.26, 1, left);
            tapFrame(1.30, 0, left);
            assert(!recognized.count);
        }

        // Tap-to-click with slightly staggered releases and no button event yet.
        tapFrame(2.00, 1, left);
        tapFrame(2.08, 2, left);
        tapFrame(2.15, 1, left);
        tapFrame(2.178, 1, left);
        tapFrame(2.179, 0, left);
        secondaryClick();
        assert(!recognized.count);

        // A replacement contact must not inherit the previous finger's rest time.
        tapFrame(2.30, 1, left);
        Finger replacement = tapContact(3, left);
        trackpadCallback(NULL, &replacement, 1, 2.40, 0);
        Finger pair[] = {replacement, tapContact(2, !left)};
        trackpadCallback(NULL, pair, 2, 2.41, 0);
        trackpadCallback(NULL, &replacement, 1, 2.48, 0);
        trackpadCallback(NULL, &replacement, 1, 2.55, 0);
        tapFrame(2.60, 0, left);
        assert(!recognized.count);

        // A settings change or calibration must cancel the pending action.
        tapFrame(2.70, 1, left);
        tapFrame(2.80, 2, left);
        tapFrame(2.87, 1, left);
        turnOffTrackpad();
        tapFrame(2.95, 1, left);
        tapFrame(2.99, 0, left);
        assert(!recognized.count);

        // Repeated deliberate taps while the same finger stays down.
        tapFrame(3.00, 1, left);
        for (int i = 0; i < 2; i++) {
            double t = 3.12 + i * 0.16;
            tapFrame(t, 2, left);
            Finger reversed[] = {tapContact(2, !left), tapContact(1, left)};
            trackpadCallback(NULL, reversed, 2, t + 0.03, 0);
            double lifted = t + 0.06;
            tapFrame(lifted, 1, left);
            tapFrame(lifted + 0.029, 1, left);
            assert(recognized.count == i);
            tapFrame(lifted + 0.030, 1, left);
            assert(recognized.count == i + 1);
            tapFrame(t + 0.12, 1, left);
        }
        tapFrame(3.6, 0, left);
        NSString *expected = left ? @"One-Fix Left-Tap" : @"One-Fix Right-Tap";
        assert(([recognized isEqual:@[expected, expected]]));
        [recognized removeAllObjects];

        enHanded = 1;
        tapFrame(4.00, 1, left);
        tapFrame(4.12, 2, left);
        tapFrame(4.18, 1, left);
        tapFrame(4.24, 1, left);
        tapFrame(4.30, 0, left);
        assert([recognized isEqual:@[expected]]);
        [recognized removeAllObjects];
    }
    JTTestGestureHandler = nil;
    turnOffGestures();
    [Settings applyScalarSettings];
    puts("PASS trackpad: native secondary clicks, staggered releases and deliberate taps on either side");
}

static BOOL scrollBlocked(CGScrollPhase phase, CGMomentumScrollPhase momentum, BOOL continuous) {
    CGEventRef event = CGEventCreateScrollWheelEvent(NULL, continuous ? kCGScrollEventUnitPixel : kCGScrollEventUnitLine, 2, -8, 3);
    assert(event);
    CGEventSetIntegerValueField(event, kCGScrollWheelEventIsContinuous, continuous);
    CGEventSetIntegerValueField(event, kCGScrollWheelEventScrollPhase, phase);
    CGEventSetIntegerValueField(event, kCGScrollWheelEventMomentumPhase, momentum);
    BOOL blocked = CGEventCallback(NULL, kCGEventScrollWheel, event, NULL) == NULL;
    CFRelease(event);
    return blocked;
}

static BOOL pointerBlocked(void) {
    CGEventRef event = CGEventCreateMouseEvent(NULL, kCGEventMouseMoved, CGPointMake(42, 84), kCGMouseButtonLeft);
    assert(event);
    BOOL blocked = CGEventCallback(NULL, kCGEventMouseMoved, event, NULL) == NULL;
    CFRelease(event);
    return blocked;
}

static void drawTrackpadT(void) {
    Finger pair[] = {tapContact(1, NO), tapContact(2, YES)};
    pair[0].px = 0.20;
    pair[1].px = 0.60;
    trackpadRecognizerTwo(NULL, 0, 1);
    assert(!pointerBlocked());
    trackpadRecognizerTwo(pair, 2, 1.01);
    assert(inputState.isTrackpadRecognizing == 2);
    assert(pointerBlocked());
    assert(scrollBlocked(kCGScrollPhaseBegan, 0, YES));
    for (int i = 0; i < 12; i++) {
        for (int j = 0; j < 2; j++) {
            if (i < 6) pair[j].px += 0.025;
            else pair[j].py -= 0.025;
        }
        trackpadRecognizerTwo(pair, 2, 1.02 + i * 0.01);
    }
    assert(scrollBlocked(kCGScrollPhaseChanged, 0, YES));
    trackpadRecognizerTwo(pair, 1, 1.14);
    assert(!inputState.isTrackpadRecognizing);
    assert(pointerBlocked());
}

static void testStrokeInputFiltering(void) {
    initializeStrokeInput();
    enAll = enTPAll = enCharRegTP = enTwoDrawing = 1;
    charRegIndexRingDistance = 0.33;
    __block int commands = 0;
    JTTestGestureHandler = ^(NSString *gesture, int device) {
        assert(device == CHARRECOGNITION && [gesture isEqual:@"T"]);
        commands++;
    };
    drawTrackpadT();
    assert(commands == 1);
    Finger remaining = tapContact(1, NO);
    trackpadRecognizerTwo(&remaining, 1, 1.15);
    assert(pointerBlocked());
    trackpadRecognizerTwo(NULL, 0, 1.16);
    assert(!pointerBlocked());
    assert(scrollBlocked(kCGScrollPhaseChanged, 0, YES));
    assert(scrollBlocked(kCGScrollPhaseEnded, 0, YES));
    assert(!scrollBlocked(0, 0, NO));
    assert(scrollBlocked(0, kCGMomentumScrollPhaseBegin, YES));
    assert(scrollBlocked(0, kCGMomentumScrollPhaseContinue, YES));
    assert(scrollBlocked(0, kCGMomentumScrollPhaseEnd, YES));
    assert(!scrollBlocked(0, 0, YES));

    drawTrackpadT();
    Finger replacement = tapContact(3, YES);
    trackpadRecognizerTwo(&replacement, 1, 1.15);
    assert(!pointerBlocked());
    assert(scrollBlocked(0, 0, YES));
    assert(!scrollBlocked(kCGScrollPhaseBegan, 0, YES));
    assert(!scrollBlocked(kCGScrollPhaseChanged, 0, YES));
    assert(!scrollBlocked(0, kCGMomentumScrollPhaseBegin, YES));

    // Lost phase markers must not block later scrolling.
    inputState.lastStrokeScrollTime = inputTime() - 0.5;
    assert(!scrollBlocked(0, kCGMomentumScrollPhaseContinue, YES));
    assert(!inputState.lastStrokeScrollTime);
    inputState.lastStrokeScrollTime = inputTime();
    assert(!scrollBlocked(kCGScrollPhaseMayBegin, 0, YES));
    assert(!scrollBlocked(0, 0, YES));

    drawTrackpadT();
    turnOffGestures();
    assert(!pointerBlocked());
    assert(!scrollBlocked(0, kCGMomentumScrollPhaseContinue, YES));
    assert(commands == 3);

    Finger pair[] = {tapContact(1, NO), tapContact(2, YES)};
    pair[0].px = 0.20;
    trackpadRecognizerTwo(NULL, 0, 2);
    trackpadRecognizerTwo(pair, 2, 2.01);
    assert(pointerBlocked());
    inputState.cancelTrackpadRecognition = 1;
    trackpadRecognizerTwo(pair, 1, 2.02);
    assert(!pointerBlocked());
    trackpadRecognizerTwo(NULL, 0, 2.03);
    trackpadRecognizerTwo(pair, 2, 2.04);
    trackpadRecognizerTwo(pair, 1, 2.05);
    assert(!pointerBlocked() && commands == 3); // no drawing, just a wide tap

    drawTrackpadT();
    inputState.strokePointerUntil = inputTime() - 0.1;
    assert(!pointerBlocked());
    trackpadRecognizerTwo(&remaining, 1, 1.30);
    assert(!pointerBlocked() && commands == 4);
    turnOffGestures();
    JTTestGestureHandler = nil;
    releaseStrokeInput();
    [Settings applyScalarSettings];
    puts("PASS trackpad T: pointer hold through staggered release, new contact, scroll, momentum and reset");
}

static JTSettingsModel *modelFor(PrefsWindowController *controller) {
    return [controller valueForKey:@"settingsModel"];
}

static void testMenuSync(void) {
    [NSApplication sharedApplication];
    [Settings setKey:@"ShowIcon" withInt:0];
    [Settings setKey:@"enAll" withInt:1];
    [Settings applyScalarSettings];
    JitouchAppDelegate *delegate = [[JitouchAppDelegate alloc] init];
    PrefsWindowController *controller = [PrefsWindowController sharedController];
    @autoreleasepool { [controller loadWindow]; }
    JTSettingsModel *model = modelFor(controller);
    assert(model.gesturesEnabled && !model.showIcon);
    [delegate switchChange:nil];
    assert(!model.gesturesEnabled && ![settings[@"enAll"] boolValue]);
    [delegate switchChange:nil];
    assert(model.gesturesEnabled && [settings[@"enAll"] boolValue]);
    model.gesturesEnabled = NO;
    assert(!enAll);
    model.gesturesEnabled = YES;
    model.clickSpeed = 0.4;
    model.sensitivity = 8;
    model.fingerSpacing = 0.41;
    model.logLevel = -1;
    model.showIcon = YES;
    [Settings loadSettings];
    assert(enAll && clickSpeed == 0.1f && stvt == 8 && charRegIndexRingDistance == 0.41f);
    assert(logLevel == -1 && [settings[@"ShowIcon"] boolValue]);
    model.showIcon = NO;
    model.clickSpeed = 0.1;
    assert(clickSpeed == 0.4f && model.clickSpeed == 0.1);
    model.fingerSpacing = 0.6;
    assert(model.fingerSpacing == 0.6);
    model.fingerSpacing = 0.41;
    @autoreleasepool { [controller.window close]; }
    assert(controller.window.contentView && modelFor(controller) == model);
    puts("PASS SwiftUI preferences: menu sync, sliders, log level, persistence and close");
}

// Exercise the SwiftUI binding without changing the user's login items.
@interface TestLoginPreferences : PrefsWindowController
@property SMAppServiceStatus status;
@property NSInteger changes;
@property BOOL openedSettings;
@end

@implementation TestLoginPreferences
- (SMAppServiceStatus)loginItemStatus { return self.status; }
- (BOOL)setLaunchAtLogin:(BOOL)enabled error:(NSError **)error {
    self.changes++;
    self.status = enabled ? SMAppServiceStatusEnabled : SMAppServiceStatusNotRegistered;
    return YES;
}
- (void)openLoginItemSettings { self.openedSettings = YES; }
@end

static void testLaunchAtLogin(void) {
    TestLoginPreferences *controller = [[TestLoginPreferences alloc] initWithWindow:nil];
    [controller loadWindow];
    JTSettingsModel *model = modelFor(controller);
    assert(!model.launchAtLogin && controller.changes == 0);
    model.launchAtLogin = YES;
    assert(controller.status == SMAppServiceStatusEnabled && model.launchAtLogin);
    model.launchAtLogin = NO;
    assert(controller.status == SMAppServiceStatusNotRegistered && !model.launchAtLogin);

    NSNotification *focus = [NSNotification notificationWithName:NSWindowDidBecomeKeyNotification object:controller.window];
    controller.status = SMAppServiceStatusRequiresApproval;
    [controller windowDidBecomeKey:focus];
    assert(!model.launchAtLogin && model.loginHelp.length);
    model.launchAtLogin = YES;
    assert(controller.openedSettings && !model.launchAtLogin);
    controller.status = SMAppServiceStatusEnabled;
    [controller windowDidBecomeKey:focus];
    assert(model.launchAtLogin && !model.loginHelp.length && controller.changes == 2);
    [controller.window close];
    puts("PASS launch at login: toggle, approval and refresh from macOS status (simulated)");
}

@interface TestAccessibilityPreferences : PrefsWindowController
@property BOOL trusted;
@property BOOL openedSettings;
@property BOOL revealedApp;
@end

@implementation TestAccessibilityPreferences
- (BOOL)hasAccessibilityPermission { return self.trusted; }
- (void)openAccessibilitySettings:(id)sender { self.openedSettings = YES; }
- (void)revealJitouch:(id)sender { self.revealedApp = YES; }
@end

static void renderSettings(PrefsWindowController *controller) {
    [controller.window orderFront:nil];
    [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.2]];
    NSView *view = controller.window.contentView;
    [view layoutSubtreeIfNeeded];
    NSBitmapImageRep *image = [view bitmapImageRepForCachingDisplayInRect:view.bounds];
    assert(image);
    [view cacheDisplayInRect:view.bounds toBitmapImageRep:image];
}

static void testAccessibilityHelp(void) {
    TestAccessibilityPreferences *controller = [[TestAccessibilityPreferences alloc] initWithWindow:nil];
    [controller loadWindow];
    [controller.window setContentSize:controller.window.contentMinSize];
    [controller.window.contentView layoutSubtreeIfNeeded];
    JTSettingsModel *model = modelFor(controller);
    assert([model.permissionStatus isEqual:@"Mac control required"]);
    NSString *pane = @"Accessibility";
    if (@available(macOS 27.3, *)) pane = @"System & App Protection Override";
    assert([model.permissionHelp containsString:pane]);
    renderSettings(controller);
    [model openSettings];
    [model revealApp];
    assert(controller.openedSettings && controller.revealedApp);
    NSNotification *focus = [NSNotification notificationWithName:NSWindowDidBecomeKeyNotification object:controller.window];
    controller.trusted = YES;
    [controller windowDidBecomeKey:focus];
    assert([model.permissionStatus isEqual:@"Mac control granted"]);
    controller.trusted = NO;
    [controller windowDidBecomeKey:focus];
    assert([model.permissionStatus isEqual:@"Mac control required"]);
    [controller.window close];
    puts("PASS SwiftUI permission help: actions, minimum window size and status refresh (simulated)");
}

@interface PrefsWindowController (PreviewTests)
- (NSDictionary *)runShortcutCapturePanelForGestureName:(NSString *)gestureName;
- (NSDictionary *)runAddApplicationPanelForDevice:(int)device;
- (void)pickGestureInOutline:(NSOutlineView *)outline replacing:(NSDictionary *)old;
- (NSString *)runMappingPanelForDevice:(int)device gestures:(NSArray *)names appName:(NSString *)app editing:(BOOL)editing;
@end

static NSEvent *hoverEvent(NSEventType type, NSView *view) {
    return [NSEvent enterExitEventWithType:type location:NSZeroPoint modifierFlags:0
                                 timestamp:NSProcessInfo.processInfo.systemUptime
                              windowNumber:view.window.windowNumber context:nil
                               eventNumber:0 trackingNumber:0 userData:NULL];
}

static void testSettingsDialogs(void) {
    PrefsWindowController *controller = [PrefsWindowController sharedController];
    for (NSNumber *code in @[@36, @53]) {
        [NSRunLoop.mainRunLoop performInModes:@[NSModalPanelRunLoopMode] block:^{
            NSWindow *window = NSApp.modalWindow;
            assert([window.firstResponder isKindOfClass:NSTextField.class]);
            NSEvent *event = [NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint
                modifierFlags:0 timestamp:0 windowNumber:window.windowNumber context:nil
                characters:code.intValue == 36 ? @"\r" : @"\033" charactersIgnoringModifiers:@""
                isARepeat:NO keyCode:code.unsignedShortValue];
            [window.firstResponder keyDown:event];
            [NSApp stopModalWithCode:NSModalResponseOK];
        }];
        NSDictionary *shortcut = [controller runShortcutCapturePanelForGestureName:@"Test"];
        assert([shortcut[@"KeyCode"] isEqual:code]);
    }
    [NSRunLoop.mainRunLoop performInModes:@[NSModalPanelRunLoopMode] block:^{
        assert([NSApp.modalWindow.delegate isKindOfClass:JTSettingsDialog.class]);
        [NSApp.modalWindow performClose:nil];
    }];
    assert(![controller runAddApplicationPanelForDevice:TRACKPAD]);
    puts("PASS SwiftUI dialogs: capture Return and Escape, cancel application picker");
}

static void testGesturePreviews(void) {
    PrefsWindowController *controller = [PrefsWindowController sharedController];
    for (int device = TRACKPAD; device <= CHARRECOGNITION; device++) {
        NSArray *names = [GestureCatalog gesturesForDevice:device];
        [NSRunLoop.mainRunLoop performInModes:@[NSModalPanelRunLoopMode] block:^{
            JTSettingsDialog *dialog = (id)NSApp.modalWindow.delegate;
            GesturePreviewView *preview = (id)dialog.preview;
            assert([preview isKindOfClass:GesturePreviewView.class]);
            assert([preview.ges isEqual:names.firstObject] && preview.hasAnimation);
            for (NSString *name in names) {
                dialog.selection = [names indexOfObject:name];
                BOOL animates = ![name isEqual:@"All Unassigned Gestures"];
                assert([preview.ges isEqual:name] && preview.hasAnimation == animates);
                assert(preview.hidden == !animates);
                if (animates) {
                    NSBitmapImageRep *image = [preview bitmapImageRepForCachingDisplayInRect:preview.bounds];
                    [preview cacheDisplayInRect:preview.bounds toBitmapImageRep:image];
                }
            }
            [NSApp stopModalWithCode:NSModalResponseCancel];
        }];
        assert(![controller runMappingPanelForDevice:device gestures:names appName:@"Test" editing:NO]);
    }
    [[controller valueForKey:@"mainTabView"] selectTabViewItemAtIndex:2];
    [controller refreshFromSettingsIncludingMappings:YES];
    [controller.window orderFront:nil];
    NSOutlineView *outline = [controller valueForKey:@"magicMouseOutlineView"];
    NSTableCellView *cell = [outline viewAtColumn:[outline columnWithIdentifier:@"Gesture"] row:1 makeIfNecessary:YES];
    [cell mouseEntered:hoverEvent(NSEventTypeMouseEntered, cell)];
    [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.35]];
    NSPopover *popover = [cell valueForKey:@"previewPopover"];
    assert(popover.shown);
    GesturePreviewView *view = (GesturePreviewView *)popover.contentViewController.view;
    assert([view.ges isEqual:[outline itemAtRow:1][@"Gesture"]]);
    NSTimer *timer = [view valueForKey:@"timer"];
    assert(timer.valid);
    [cell mouseExited:hoverEvent(NSEventTypeMouseExited, cell)];
    assert(!timer.valid && ![cell valueForKey:@"previewPopover"]);
    [controller.window orderOut:nil];
    puts("PASS gesture previews: all devices, popup changes, drawing, fallback and hover cleanup");
}

// Exercise the real table controls, substituting only the user's file choice.
@interface PrefsWindowController (WebsiteTests)
- (NSString *)websiteAddress:(NSString *)input;
@end
@interface TestFilePreferences : PrefsWindowController
@property (copy) NSString *choice;
@end
@implementation TestFilePreferences
- (NSString *)chooseWebsite:(NSString *)current { return [self websiteAddress:self.choice]; }
- (NSString *)chooseFileForPath:(NSString *)path { return self.choice; }
@end

static NSPopUpButton *commandPopup(NSOutlineView *outline) {
    NSInteger column = [outline columnWithIdentifier:@"Command"];
    NSView *cell = [outline viewAtColumn:column row:1 makeIfNecessary:YES];
    NSPopUpButton *popup = cell.subviews.firstObject;
    assert([popup isKindOfClass:NSPopUpButton.class] && [outline rowForView:popup] == 1);
    return popup;
}

static void selectCommand(NSOutlineView *outline, NSString *title) {
    NSPopUpButton *popup = commandPopup(outline);
    assert([popup itemWithTitle:title]);
    [popup selectItemWithTitle:title];
    assert([popup sendAction:popup.action to:popup.target]);
}

@interface TestMappingPreferences : PrefsWindowController
@property (copy) NSString *gesture;
@end
@implementation TestMappingPreferences
- (NSDictionary *)runAddApplicationPanelForDevice:(int)device {
    return @{@"Application":@"All Applications", @"Path":@""};
}
- (NSString *)runMappingPanelForDevice:(int)device gestures:(NSArray *)names appName:(NSString *)app editing:(BOOL)editing {
    assert([names containsObject:self.gesture]);
    return self.gesture;
}
@end

static JTDevicePanel *panelFor(PrefsWindowController *controller, int device) {
    for (JTDevicePanel *panel in [controller valueForKey:@"devicePanels"])
        if (panel.device == device) return panel;
    return nil;
}

static void testDevicePanels(void) {
    NSArray *keys = @[@"TrackpadCommands", @"MagicMouseCommands", @"RecognitionCommands"];
    NSArray *views = @[@"trackpadOutlineView", @"magicMouseOutlineView", @"recognitionOutlineView"];
    NSDictionary *original = [settings dictionaryWithValuesForKeys:keys];
    assert(([Settings setValues:@{keys[0]:@[], keys[1]:@[], keys[2]:@[]}]));
    [Settings publishSettings];
    TestMappingPreferences *controller = [[TestMappingPreferences alloc] initWithWindow:nil];
    [controller loadWindow];
    [controller refreshFromSettingsIncludingMappings:YES];
    NSTabView *tabs = [controller valueForKey:@"mainTabView"];
    for (int device = TRACKPAD; device <= CHARRECOGNITION; device++) {
        [tabs selectTabViewItemAtIndex:device + 1];
        NSOutlineView *outline = [controller valueForKey:views[device]];
        JTDevicePanel *panel = panelFor(controller, device);
        assert(panel.empty && !panel.canAdd && !panel.canRemove);
        [panel addApplication];
        assert(!panel.empty && panel.canAdd && panel.canRemove && outline.selectedRow == 0);
        controller.gesture = [GestureCatalog gesturesForDevice:device].firstObject;
        [panel addCommand];
        assert(outline.numberOfRows == 2 && outline.selectedRow == 1);

        [controller.window setContentSize:NSMakeSize(900, 700)];
        renderSettings(controller);
        [controller.window setContentSize:controller.window.contentMinSize];
        [controller refreshFromSettingsIncludingMappings:NO];
        renderSettings(controller);
        assert(outline.window == controller.window && outline.selectedRow == 1);
        assert(NSHeight(outline.visibleRect) > 200);
        NSRect enabled = [outline rectOfColumn:[outline columnWithIdentifier:@"Enable"]];
        assert(NSMaxX(enabled) <= NSWidth(outline.visibleRect) + 1);

        [panel removeCommand];
        assert(outline.numberOfRows == 1);
        [outline selectRowIndexes:[NSIndexSet indexSetWithIndex:0] byExtendingSelection:NO];
        [panel removeCommand];
        assert(outline.numberOfRows == 0 && panel.empty && !panel.canRemove && !panel.canAdd);

        [panel restoreDefaults];
        assert(controller.window.attachedSheet);
        [controller.window endSheet:controller.window.attachedSheet returnCode:NSAlertFirstButtonReturn];
        NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:2];
        while (panel.empty && deadline.timeIntervalSinceNow > 0)
            [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.02]];
        assert(!panel.empty && !panel.canRemove);
        assert([settings[keys[device]] isEqual:[Settings defaultCommandsForDevice:device]]);
    }
    [controller.window close];
    assert([Settings setValues:original]);
    [Settings publishSettings];
    puts("PASS SwiftUI device panels: resizing, selection, adding, removing and restoring mappings");
}

static void testDeviceControls(void) {
    PrefsWindowController *controller = [PrefsWindowController sharedController];
    [controller refreshFromSettingsIncludingMappings:YES];
    JTSettingsModel *model = modelFor(controller);
    model.trackpadLeftHanded = YES;
    model.trackpadEnabled = NO;
    assert(!enTPAll && enMMAll && enHanded && !model.trackpadEnabled);
    model.trackpadEnabled = YES;
    model.mouseLeftHanded = YES;
    model.mouseEnabled = NO;
    assert(enTPAll && !enMMAll && enMMHanded && !model.mouseEnabled);
    model.mouseEnabled = YES;
    model.recognizeOnMouse = YES;
    assert(model.recognizeOnMouse);
    model.drawWithRightButton = YES;
    model.recognizeOnTrackpad = YES;
    assert(model.recognizeOnTrackpad);
    model.twoFingers = NO;
    [Settings loadSettings];
    assert(enCharRegTP && enCharRegMM && charRegMouseButton && enOneDrawing && !enTwoDrawing);
    assert(enTPAll && enHanded && enMMAll && enMMHanded);
    model.recognizeOnMouse = NO;
    model.oneFinger = NO;
    assert(!enOneDrawing && enTwoDrawing && !enCharRegMM);
    puts("PASS SwiftUI device bindings: independent switches, handedness, drawing modes and mouse button");
}

static void testMappingEditor(void) {
    NSDictionary *entry = @{@"Gesture":@"A", @"Command":@"Open", @"Enable":@YES,
                            @"OpenURL":@"https://example.org", @"Extra":@42};
    NSDictionary *app = @{@"Application":@"Finder", @"Gestures":@[entry], @"Extra":@"kept"};
    JTMappingEditor *editor = [[JTMappingEditor alloc] initWithCommands:@[app]];
    assert(![editor appendApplication:@"Finder" path:@""]);
    assert(![editor remove:1 gesture:NSNotFound]);
    NSDictionary *shortcut = @{@"Command":@"⌘Q", @"KeyCode":@12, @"ModifierFlags":@1048576};
    assert([editor update:0 gesture:0 value:@"Shortcut…" file:nil website:nil shortcut:shortcut]);
    NSDictionary *result = editor.commands[0][@"Gestures"][0];
    assert([editor.commands[0][@"Extra"] isEqual:@"kept"] && [result[@"Extra"] isEqual:@42]);
    assert(!result[@"OpenURL"] && ![result[@"IsAction"] boolValue] && [result[@"KeyCode"] intValue] == 12);
    assert(entry[@"OpenURL"] && !entry[@"KeyCode"]);
    assert([editor update:0 gesture:0 value:@NO file:nil website:nil shortcut:nil]);
    assert(![editor.commands[0][@"Gestures"][0][@"Enable"] boolValue]);
    assert([result[@"Enable"] boolValue]);
    puts("PASS mapping editor: isolated edits, opaque fields, duplicate apps and physical shortcuts");
}

static void testMappingEdits(void) {
    [Settings setKey:@"LastTab" with:@"Characters"];
    [Settings setKey:@"RecognitionCommands" with:@[@{@"Application":@"All Applications", @"Gestures":@[
        @{@"Gesture":@"A", @"Command":@"Launch Finder", @"IsAction":@YES, @"Enable":@YES},
        @{@"Gesture":@"B", @"Command":@"Open", @"IsAction":@YES, @"Enable":@NO, @"OpenURL":@"https://example.org"}
    ]}]];
    [Settings publishSettings];
    TestMappingPreferences *controller = [[TestMappingPreferences alloc] initWithWindow:nil];
    [controller loadWindow];
    NSTabView *tabs = [controller valueForKey:@"mainTabView"];
    assert([tabs.selectedTabViewItem.identifier isEqual:@"Recognition"]);
    [controller refreshFromSettingsIncludingMappings:YES];
    NSOutlineView *outline = [controller valueForKey:@"recognitionOutlineView"];
    controller.gesture = @"C";
    [controller pickGestureInOutline:outline replacing:[outline itemAtRow:2]];
    assert([[outline itemAtRow:2][@"Gesture"] isEqual:@"C"]);
    assert([[outline itemAtRow:2][@"OpenURL"] isEqual:@"https://example.org"]);
    assert(![[outline itemAtRow:2][@"Enable"] boolValue]);
    NSInteger column = [outline columnWithIdentifier:@"Enable"];
    for (int i = 0; i < 2; i++) {
        NSView *cell = [outline viewAtColumn:column row:0 makeIfNecessary:YES];
        NSButton *button = cell.subviews.firstObject;
        assert([button sendAction:button.action to:button.target]);
        assert([[outline itemAtRow:1][@"Enable"] boolValue] == (i == 0));
        assert([[outline itemAtRow:2][@"Enable"] boolValue] == (i == 0));
    }
    [controller.window close];
    [Settings setKey:@"LastTab" with:@"General"];
    puts("PASS mapping edits: last tab, gesture replacement and grouped enablement");
}

static void testFixedCommands(void) {
    TestMappingPreferences *controller = [[TestMappingPreferences alloc] initWithWindow:nil];
    [controller loadWindow];
    for (NSString *name in @[@"One-Fix One-Slide", @"V-Shape", @"Left-Side Scroll", @"Right-Side Scroll"]) {
        BOOL mouse = [name isEqual:@"V-Shape"];
        NSString *key = mouse ? @"MagicMouseCommands" : @"TrackpadCommands";
        NSString *command = [name hasSuffix:@"Scroll"] ? @"Auto Scroll" : @"Move / Resize";
        [Settings setKey:key with:@[@{@"Application":@"All Applications", @"Gestures":@[]}]];
        [Settings publishSettings];
        [[controller valueForKey:@"mainTabView"] selectTabViewItemAtIndex:mouse ? 2 : 1];
        [controller refreshFromSettingsIncludingMappings:YES];
        NSOutlineView *outline = [controller valueForKey:mouse ? @"magicMouseOutlineView" : @"trackpadOutlineView"];
        [outline selectRowIndexes:[NSIndexSet indexSetWithIndex:0] byExtendingSelection:NO];
        controller.gesture = name;
        JTDevicePanel *panel = panelFor(controller, mouse ? MAGICMOUSE : TRACKPAD);
        assert(panel.canAdd && panel.canRemove && !panel.empty);
        [panel addCommand];
        assert([commandPopup(outline).titleOfSelectedItem isEqual:command]);
        assert(commandPopup(outline).numberOfItems == 1);
        [Settings loadSettings];
        NSDictionary *entry = [Settings mappingForDevice:mouse ? MAGICMOUSE : TRACKPAD application:nil gesture:name includeUnassigned:NO];
        assert([entry[@"Command"] isEqual:command]);
    }
    [controller.window close];
    puts("PASS fixed gesture commands: add, display and reload");
}

static void spacingTap(float distance) {
    Finger pair[2] = {0};
    pair[0].state = pair[1].state = MTTouchStateTouching;
    pair[0].px = 0.1;
    pair[1].px = 0.1 + distance;
    trackpadCallback(NULL, pair, 2, 0, 0);
    trackpadCallback(NULL, pair, 2, 0, 1);
    trackpadCallback(NULL, pair, 1, 0, 2);
    trackpadCallback(NULL, NULL, 0, 0, 3);
}

static void testCalibration(void) {
    PrefsWindowController *controller = [PrefsWindowController sharedController];
    float original = charRegIndexRingDistance;
    JTBeginFingerSpacingCalibration();
    spacingTap(0.25);
    assert(JTFingerSpacingSnapshot().count == 1);
    JTEndFingerSpacingCalibration();
    assert(charRegIndexRingDistance == original);
    [NSRunLoop.mainRunLoop performInModes:@[NSModalPanelRunLoopMode] block:^{
        for (int i = 0; i < JTFingerSpacingTaps; i++) spacingTap(i == 2 ? 0.24 : 0.21);
        for (int i = 0; i < JTFingerSpacingTaps; i++) spacingTap(i == 3 ? 0.46 : 0.49);
        assert(JTFingerSpacingSnapshot().count == 2 * JTFingerSpacingTaps);
        assert(charRegIndexRingDistance == original);
        NSTimer *done = [NSTimer timerWithTimeInterval:0.2 repeats:NO block:^(NSTimer *timer) {
            [NSApp stopModalWithCode:NSAlertFirstButtonReturn];
        }];
        [NSRunLoop.mainRunLoop addTimer:done forMode:NSModalPanelRunLoopMode];
    }];
    [modelFor(controller) calibrate];
    assert(fabs(charRegIndexRingDistance - 0.35) < 0.001 && JTFingerSpacingSnapshot().count == 0);
    assert(fabs(modelFor(controller).fingerSpacing - 0.35) < 0.001);
    [Settings loadSettings];
    assert(fabs(charRegIndexRingDistance - 0.35) < 0.001);
    puts("PASS calibration: distinct taps, progress, midpoint and persistence");
}

static void testOpenTargets(void) {
    [NSRunLoop.mainRunLoop performInModes:@[NSModalPanelRunLoopMode] block:^{
        assert(NSApp.modalWindow);
        assert(!confirmAppleScript(@"/tmp/Nested.scpt"));
        [NSApp stopModalWithCode:NSAlertFirstButtonReturn];
    }];
    assert(!confirmAppleScript(@"/tmp/Cancelled.scpt"));
    TestFilePreferences *controller = [[TestFilePreferences alloc] initWithWindow:nil];
    [controller loadWindow];
    assert(![controller websiteAddress:@" "]);
    assert(![controller websiteAddress:@"file:///tmp/test"]);
    assert(![controller websiteAddress:@"https://"]);
    assert(![controller websiteAddress:@"https://user:password@example.org"]);
    NSArray *keys = @[@"TrackpadCommands", @"MagicMouseCommands", @"RecognitionCommands"];
    NSArray *views = @[@"trackpadOutlineView", @"magicMouseOutlineView", @"recognitionOutlineView"];
    NSString *app = @"/System/Applications/System Settings.app";
    for (int device = TRACKPAD; device <= CHARRECOGNITION; device++) {
        NSArray *tree = @[@{@"Application": @"All Applications", @"Gestures": @[
            @{@"Gesture": @"Test", @"Command": @"Open File...", @"Enable": @1, @"IsAction": @YES}
        ]}];
        [Settings setKey:keys[device] with:tree];
        [Settings publishSettings];
        [[controller valueForKey:@"mainTabView"] selectTabViewItemAtIndex:device + 1];
        [controller refreshFromSettingsIncludingMappings:YES];
        NSOutlineView *outline = [controller valueForKey:views[device]];
        assert([commandPopup(outline).titleOfSelectedItem isEqual:@"-"]);
        controller.choice = app;
        selectCommand(outline, @"Open File...");
        [Settings loadSettings];
        [controller refreshFromSettingsIncludingMappings:YES];
        NSDictionary *entry = [Settings mappingForDevice:device application:nil gesture:@"Test" includeUnassigned:YES];
        assert([entry[@"OpenFilePath"] isEqual:app] && [entry[@"IsAction"] boolValue]);
        assert([entry[@"Command"] isEqual:@"Open \"System Settings.app\""]);
        assert([commandPopup(outline).toolTip isEqual:app]);
        controller.choice = nil;
        selectCommand(outline, @"Open File...");
        assert([commandPopup(outline).titleOfSelectedItem isEqual:entry[@"Command"]]);
        assert([[outline itemAtRow:1] isEqual:entry]);
        assert([Settings isAppleScript:@"/tmp/Test.scptd"]);
        assert(![Settings isAppleScript:@"/tmp/Test.scpt.pdf"]);
        controller.choice = @"/tmp/Test.SCPT";
        selectCommand(outline, @"Open File...");
        assert([commandPopup(outline).titleOfSelectedItem isEqual:@"Run AppleScript \"Test.SCPT\""]);
        controller.choice = @"/tmp/Document with spaces.pdf";
        selectCommand(outline, @"Open File...");
        assert([[outline itemAtRow:1][@"OpenFilePath"] isEqual:controller.choice]);
        controller.choice = @" example.org/doc?q=test ";
        selectCommand(outline, @"Open Website...");
        [Settings loadSettings];
        [controller refreshFromSettingsIncludingMappings:YES];
        assert(![outline itemAtRow:1][@"OpenFilePath"]);
        assert([[outline itemAtRow:1][@"OpenURL"] isEqual:@"https://example.org/doc?q=test"]);
        controller.choice = nil;
        selectCommand(outline, @"Open Website...");
        assert([commandPopup(outline).toolTip isEqual:@"https://example.org/doc?q=test"]);
        controller.choice = @"http://example.org:8080";
        selectCommand(outline, commandPopup(outline).titleOfSelectedItem);
        assert([[outline itemAtRow:1][@"OpenURL"] isEqual:controller.choice]);
        selectCommand(outline, @"Launch Finder");
        assert(![outline itemAtRow:1][@"OpenURL"]);
        assert(![commandPopup(outline) itemWithTitle:entry[@"Command"]]);
    }
    [controller.window close];
    puts("PASS Open File and Open Website on all devices: app, reload, cancel, replace and clear");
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

static void testEventScheduling(void) {
    assert(callbackForFamily(112) == magicMouseCallback);
    assert(callbackForFamily(98) == trackpadCallback && callbackForFamily(129) == trackpadCallback);
    assert(callbackForFamily(150) == trackpadCallback && !callbackForFamily(1));
    enAll = enTPAll = enMMAll = enCharRegTP = 1;
    __block int restarts = 0;
    __block BOOL staleDrawing = NO;
    updateTrackpadDrawing(inputState.gestureGeneration, ^{ staleDrawing = YES; });
    deviceList = CFArrayCreateMutable(NULL, 0, &kCFTypeArrayCallBacks);
    reloadDevices(^{ restarts += 10; });
    reloadDevices(^{ restarts++; });
    assert(!deviceList && !restarts);
    [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:1.3]];
    assert(restarts == 1 && !staleDrawing);

    // Keep the worker suspended to reproduce a slow AX response without
    // communicating with Safari or posting any real input.
    dispatch_suspend(commandQueue());
    inputState.quickTabSwitching = 1;
    CGEventRef event = CGEventCreate(NULL);
    for (int i = 0; i < 1000; i++)
        assert(CGEventCallback(NULL, kCGEventMouseMoved, event, NULL) == event);
    CFRelease(event);
    assert(inputState.tabSelectionPending && tabSelectionActive(1));
    turnOffGestures();
    assert(!tabSelectionActive(1));
    dispatch_resume(commandQueue());
    dispatch_sync(commandQueue(), ^{});
    assert(!inputState.tabSelectionPending);
    [Settings applyScalarSettings];
    puts("PASS wake coalescing, device families, stale drawing and deferred Safari moves");
}

static JTCommandAction *actionFor(NSString *command, NSString *app) {
    return [JTCommandAction resolve:@{@"Command":command, @"IsAction":@YES} application:app];
}

static void testCommandActions(void) {
    for (int device = TRACKPAD; device <= CHARRECOGNITION; device++)
        for (NSString *name in [GestureCatalog commandsForDevice:device]) {
            if ([name isEqual:@"---"] || [name hasSuffix:@"..."]) continue;
            assert(actionFor(name, nil).kind != JTActionKindNone);
        }
    assert(actionFor(@"Quit", @"Finder").kind == JTActionKindCloseFinderWindows);
    assert(actionFor(@"Quit", @"Mail").activate);
    assert([actionFor(@"Open Recently Closed Tab", @"Safari").text isEqual:@"Z"]);
    assert(actionFor(@"Full Screen", @"Terminal").flags == (kCGEventFlagMaskAlternate | kCGEventFlagMaskCommand));
    assert(actionFor(@"Refresh", @"Preview").kind == JTActionKindNone);
    assert(actionFor(@"Scroll to Top", @"Microsoft Word").flags == kCGEventFlagMaskCommand);
    assert(actionFor(@"Middle Click", nil).code == kCGMouseButtonCenter);
    assert(actionFor(@"Maximize Left", nil).code == 2);
    assert(actionFor(@"Unknown", nil).kind == JTActionKindNone);
    NSDictionary *shortcut = @{@"Command":@"Quit", @"IsAction":@NO, @"KeyCode":@12};
    JTCommandAction *action = [JTCommandAction resolve:shortcut application:@"Finder"];
    assert(action.kind == JTActionKindPhysicalKey && action.code == 12 && action.activate);
    puts("PASS action catalog, application overrides, physical shortcuts and unknown commands");
}

static void testResolutionRules(void) {
    NSMutableDictionary *rule = [@{@"Gesture":@"Tap", @"Command":@"Local", @"Enable":@YES} mutableCopy];
    settings[@"TrackpadCommands"] = @[
        mappingTree(@"Global").firstObject,
        @{@"Application":@"Word", @"Gestures":@[rule,
             @{@"Gesture":@"All Unassigned Gestures", @"Command":@"Catch", @"Enable":@YES}]}
    ];
    [Settings publishSettings];
    rule[@"Command"] = @"Changed";
    assert([[[Settings mappingForDevice:TRACKPAD application:@"Microsoft Word" gesture:@"Tap"
                     includeUnassigned:YES] objectForKey:@"Command"] isEqual:@"Local"]);
    assert(![Settings mappingForDevice:TRACKPAD application:@"Microsoft Word" gesture:@"Other" includeUnassigned:NO]);
    assert([[[Settings mappingForDevice:TRACKPAD application:@"Microsoft Word" gesture:@"Other"
                     includeUnassigned:YES] objectForKey:@"Command"] isEqual:@"Catch"]);
    assert(![Settings mappingForDevice:-1 application:nil gesture:@"Tap" includeUnassigned:YES]);
    assert(![Settings mappingForDevice:3 application:nil gesture:@"Tap" includeUnassigned:NO]);
    assert(![Settings mappingForDevice:TRACKPAD application:nil gesture:nil includeUnassigned:NO]);
    puts("PASS application aliases, immutable mappings, catch-all priority and invalid devices");
}

static void testConcurrentMappings(void) {
    BOOL needsApplication = YES;
    settings[@"TrackpadCommands"] = @[mappingTree(@"Global").firstObject];
    [Settings publishSettings];
    assert([[Settings globalCommandForGesture:@"Tap" device:TRACKPAD needsApplication:&needsApplication] isEqual:@"Global"]);
    assert(!needsApplication);
    settings[@"TrackpadCommands"] = mappingTree(@"First");
    [Settings publishSettings];
    assert(![Settings globalCommandForGesture:@"Tap" device:TRACKPAD needsApplication:&needsApplication]);
    assert(needsApplication);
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
        [Settings publishSettings];
    }
    dispatch_group_wait(readers, DISPATCH_TIME_FOREVER);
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
    assert(applicationForElement(own).processIdentifier == getpid());
    assert(![JTApplicationLauncher candidatesForCommand:@"Unknown"].count);
    NSURL *finder = [JTApplicationLauncher candidatesForCommand:@"Launch Finder"].firstObject;
    assert(finder.isFileURL && [[[NSBundle bundleWithURL:finder] bundleIdentifier] isEqual:@"com.apple.finder"]);
    NSArray *browsers = [JTApplicationLauncher candidatesForCommand:@"Launch Browser"];
    assert(browsers.count > 0);
    for (NSURL *browser in browsers) assert(browser.isFileURL);
    assert(!setWindowSize(own, 100, 100));
    AXUIElementRef equivalent = AXUIElementCreateApplication(getpid());
    AXUIElementRef other = AXUIElementCreateApplication(getppid());
    JTWindowHistory *history = [[JTWindowHistory alloc] initWithCapacity:1];
    NSRect original = NSMakeRect(10, 20, 700, 500);
    NSRect full = NSMakeRect(0, 0, 1600, 1000);
    NSRect half = NSMakeRect(800, 0, 800, 1000);
    [history recordWindow:own before:original after:full];
    CFRelease(own);
    [history recordWindow:equivalent before:full after:half];
    assert(NSEqualRects([history restoreWindow:equivalent current:half].rectValue, original));
    assert(![history restoreWindow:equivalent current:half]);
    [history recordWindow:equivalent before:original after:full];
    assert(![history restoreWindow:equivalent current:half]);
    assert(![history restoreWindow:equivalent current:full]);
    [history recordWindow:equivalent before:original after:full];
    [history recordWindow:other before:half after:full];
    assert(![history restoreWindow:equivalent current:full]);
    assert(NSEqualRects([history restoreWindow:other current:full].rectValue, half));
    CFRelease(equivalent);
    CFRelease(other);
    puts("PASS missing windows, own-process protection, bounded history, tiling and manual resize");
}

static void testFrames(void) {
    logLevel = 0;
    enAll = enTPAll = enMMAll = 1;
    enCharRegTP = enOneDrawing = enTwoDrawing = 1;
    enMMHanded = 0;
    for (int i = 0; i < 5000; i++) {
        Finger hover[2] = {0};
        trackpadCallback(NULL, hover, 2, i + 1, i);
        assert(inputState.trackpadNFingers == 2);
        trackpadCallback(NULL, NULL, 0, i + 1.5, i);
        assert(!inputState.trackpadNFingers);
    }
    trackpadCallback(NULL, NULL, 2, 5002, 0);
    assert(!inputState.trackpadNFingers);

    Finger single = {0};
    single.state = MTTouchStateTouching;
    single.px = single.py = 0.5;
    inputState.autoScrollFlag = 1;
    trackpadCallback(NULL, &single, 1, 5003, 0);
    assert(!inputState.autoScrollFlag);
    trackpadCallback(NULL, NULL, 0, 5004, 0);
    magicMouseCallback(NULL, &single, 1, 0, 0);
    magicMouseCallback(NULL, NULL, 0, 0.5, 1);

    // Every replacement for the first contact is also below the active region.
    Finger edges[4] = {0};
    for (int i = 0; i < 4; i++) edges[i].px = 0.5;
    inputState.disableHorizontalScroll = 1;
    magicMouseCallback(NULL, edges, 4, 1, 0);
    assert(!inputState.disableHorizontalScroll && !inputState.middleClickFlag && !inputState.magicMouseThreeFingerFlag);
    magicMouseCallback(NULL, NULL, 0, 2, 1);
    magicMouseCallback(NULL, NULL, 1, 3, 2);
    puts("PASS 10000 trackpad frames, missing data and consecutive invalid mouse contacts");
}

@interface TestKeyboard : KeyUtility {
@public
    int calls;
    CGKeyCode last;
}
@end
@implementation TestKeyboard
- (void)simulatePhysicalKeyCode:(CGKeyCode)code ShftDown:(BOOL)shft CtrlDown:(BOOL)ctrl AltDown:(BOOL)alt CmdDown:(BOOL)cmd {
    calls++;
    last = code;
}
@end

static void testKeyboardAndHints(void) {
    TestKeyboard *keyboard = [[TestKeyboard alloc] init];
    [keyboard simulateKeyCode:123 ShftDown:NO CtrlDown:NO AltDown:NO CmdDown:NO];
    [keyboard simulateKeyCode:128 ShftDown:NO CtrlDown:NO AltDown:NO CmdDown:NO];
    assert(keyboard->calls == 1 && keyboard->last == 123);
    JTStrokeOverlay *overlay = [[JTStrokeOverlay alloc] init];
    [overlay setUpWindowForTrackpad];
    [overlay addPointX:0.2 Y:0.4];
    [overlay addPointX:0.6 Y:0.5];
    NSString *longHint = @"A deliberately long Unicode hint ⇧⌘⌥";
    overlay.hintText = longHint;
    assert([overlay.hintText isEqual:longHint]);
    [overlay setUpWindowForMagicMouse];
    assert(!overlay.hintText);
    [overlay addRelativePointX:0 Y:0];
    [overlay addRelativePointX:30 Y:10];
    [overlay clear];
    assert(!overlay.hintText);
    puts("PASS keyboard layout bounds, stroke overlay and long Unicode hints");
}

static void testAboutView(void) {
    PrefsWindowController *controller = [PrefsWindowController sharedController];
    NSTabView *tabs = [controller valueForKey:@"mainTabView"];
    NSTabViewItem *previous = tabs.selectedTabViewItem;
    [tabs selectTabViewItemWithIdentifier:@"About"];
    NSView *view = tabs.selectedTabViewItem.view;
    [controller.window.contentView layoutSubtreeIfNeeded];
    assert([tabs.selectedTabViewItem.identifier isEqual:@"About"] && view.bounds.size.width > 0);
    NSBitmapImageRep *image = [view bitmapImageRepForCachingDisplayInRect:view.bounds];
    assert(image);
    [view cacheDisplayInRect:view.bounds toBitmapImageRep:image];
    [tabs selectTabViewItem:previous];
    puts("PASS embedded SwiftUI About tab layout and rendering");
}

static void testMainMenu(const char *path) {
    NSData *data = [NSData dataWithContentsOfFile:[NSString stringWithUTF8String:path]];
    assert(data.length);
    NSNib *nib = [[NSNib alloc] initWithNibData:data bundle:nil];
    NSArray *objects = nil;
    assert([nib instantiateWithOwner:NSApp topLevelObjects:&objects]);
    assert([NSApp.delegate isKindOfClass:JitouchAppDelegate.class]);
    assert([(JitouchAppDelegate *)NSApp.delegate window]);
    NSApp.delegate = nil;
    puts("PASS main menu loads the Swift delegate and connects its window");
}

int main(int argc, const char *argv[]) {
    @autoreleasepool {
        assert([(__bridge NSString *)appID hasPrefix:@"com.jitouch.tests."]);
        [NSApplication sharedApplication];
        assert(argc == 2);
        testMainMenu(argv[1]);
        testPreferences();
        testInvalidPreferences();
        testRecognition();
        testCancelledDrawing();
        testDisabledInput();
        testTrackpadSecondaryClick();
        testStrokeInputFiltering();
        testMenuSync();
        testLaunchAtLogin();
        testAccessibilityHelp();
        testSettingsDialogs();
        testGesturePreviews();
        testOpenTargets();
        testFixedCommands();
        testCalibration();
        testDevicePanels();
        testDeviceControls();
        testMappingEditor();
        testMappingEdits();
        testEventScheduling();
        testCommandActions();
        testResolutionRules();
        testConcurrentMappings();
        testWindows();
        testFrames();
        testKeyboardAndHints();
        testAboutView();
        CFPreferencesSetMultiple(NULL, (__bridge CFArrayRef)settings.allKeys, appID,
                                 kCFPreferencesCurrentUser, kCFPreferencesAnyHost);
        CFPreferencesAppSynchronize(appID);
    }
    return 0;
}
