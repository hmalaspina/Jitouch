//
//  GestureCommands.m
//
//  Copyright 2021 Supasorn Suwajanakorn and Sukolsak Sakshuwong. All rights reserved.
//  Modified work Copyright 2021 Aaron Kollasch. All rights reserved.
//

#import "GestureInternal.h"

static const NSString* deviceTypeName[] = {@"trackpad", @"magicmouse", @"charrec"};
// macOS 27 port: AX mutation calls (AXUIElementSetAttributeValue /
// AXUIElementPerformAction) targeting one of OUR OWN windows are processed
// synchronously in-process, which runs AppKit window code (e.g.
// -[NSWindow _setFrameCommon:]) on this background thread and traps
// (EXC_BREAKPOINT) on macOS 27 — same bug family as the activateWindowAtPosition
// guard (c3d116a). The helpers below skip own-process elements: the command
// becomes a silent no-op when the gesture happens over our own UI (prefs
// window, HUD) instead of crashing.
BOOL isOwnProcessElement(CFTypeRef ref) {
    if (!ref) return NO;
    pid_t pid = 0;
    return (AXUIElementGetPid((AXUIElementRef)ref, &pid) == kAXErrorSuccess && pid == getpid());
}

void CoreDockSendNotification(NSString *notificationName);

static AXUIElementRef systemWideElement = NULL;
static JTWindowHistory *windowHistory;

static KeyUtility *keyUtil;

void initializeCommands(void) {
    systemWideElement = AXUIElementCreateSystemWide();
    windowHistory = [[JTWindowHistory alloc] initWithCapacity:128];
    keyUtil = [[KeyUtility alloc] init];
}

void releaseCommands(void) {
    CFSafeRelease(systemWideElement);
    systemWideElement = NULL;
    windowHistory = nil;
    keyUtil = nil;
}

static void doCommand(NSString *gesture, int device, unsigned generation);
void mouseClick(int a, CGFloat x, CGFloat y) {
    CGPoint location = CGPointMake(x, y);

    if (a & 4) {
        CGEventRef eventRef = CGEventCreateMouseEvent(NULL, kCGEventLeftMouseDragged, location, kCGMouseButtonLeft);
        CGEventPost(kCGSessionEventTap, eventRef);
        CFRelease(eventRef);
    }
    if (a & 8) {
        CGEventRef eventRef = CGEventCreateMouseEvent(NULL, kCGEventMouseMoved, location, kCGMouseButtonLeft);
        CGEventPost(kCGSessionEventTap, eventRef);
        CFRelease(eventRef);
    }
    if (a & 1) {
        CGEventRef eventRef = CGEventCreateMouseEvent(NULL, kCGEventLeftMouseDown, location, kCGMouseButtonLeft);
        CGEventPost(kCGSessionEventTap, eventRef);
        CFRelease(eventRef);
    }
    if (a & 2) {
        CGEventRef eventRef = CGEventCreateMouseEvent(NULL, kCGEventLeftMouseUp, location, kCGMouseButtonLeft);
        CGEventPost(kCGSessionEventTap, eventRef);
        CFRelease(eventRef);
    }
}

void getMousePosition(CGFloat *x, CGFloat *y) {
    CGEventRef ourEvent = CGEventCreate(NULL);
    CGPoint ourLoc = CGEventGetLocation(ourEvent);
    CFRelease(ourEvent);
    *x = ourLoc.x;
    *y = ourLoc.y;
}

static CFTypeRef getForemostApp(void) CF_RETURNS_RETAINED;
static CFTypeRef getForemostApp(void) {
    CFTypeRef focusedAppRef = NULL;
    if (!systemWideElement || AXUIElementCopyAttributeValue(systemWideElement, kAXFocusedApplicationAttribute, &focusedAppRef) != kAXErrorSuccess || !focusedAppRef) {
        NSRunningApplication *frontmostApplication = [[NSWorkspace sharedWorkspace] frontmostApplication];
        if (!frontmostApplication) return NULL;
        focusedAppRef = AXUIElementCreateApplication([frontmostApplication processIdentifier]);
        if (focusedAppRef == NULL) {
            return NULL;
        }
    }
    CFTypeRef focusedWindowRef;

    // does this code belong here?
    CFTypeRef titleRef;
    if (AXUIElementCopyAttributeValue(focusedAppRef, kAXTitleAttribute, &titleRef) == kAXErrorSuccess) {
        if (
            [(__bridge NSString *)titleRef isEqualToString:@"Notification Center"] ||
            [(__bridge NSString *)titleRef isEqualToString:@"Control Center"]
        ) {
            CFRelease(titleRef);
            CFRelease(focusedAppRef);
            return NULL;
        }
        CFRelease(titleRef);
    }

    if (AXUIElementCopyAttributeValue(focusedAppRef, kAXFocusedWindowAttribute, &focusedWindowRef) == kAXErrorSuccess) {
        CFRelease(focusedAppRef);
        return focusedWindowRef;
    }
    CFRelease(focusedAppRef);
    return NULL;
}

static BOOL readWindowValue(CFTypeRef window, CFStringRef attribute, AXValueType type, void *out) {
    CFTypeRef value = NULL;
    if (!window || AXUIElementCopyAttributeValue(window, attribute, &value) != kAXErrorSuccess || !value)
        return NO;
    BOOL valid = CFGetTypeID(value) == AXValueGetTypeID() && AXValueGetValue(value, type, out);
    CFRelease(value);
    return valid;
}

BOOL getWindowPos(CFTypeRef window, CGFloat *x, CGFloat *y) {
    CGPoint point;
    if (!readWindowValue(window, kAXPositionAttribute, kAXValueCGPointType, &point)) return NO;
    *x = point.x;
    *y = point.y;
    return YES;
}

BOOL getWindowSize(CFTypeRef window, CGFloat *w, CGFloat *h) {
    CGSize size;
    if (!readWindowValue(window, kAXSizeAttribute, kAXValueCGSizeType, &size)) return NO;
    *w = size.width;
    *h = size.height;
    return YES;
}

static void setWindowPos(CFTypeRef window, CGFloat x, CGFloat y) {
    // macOS 27 port: silent no-op on our own windows (see isOwnProcessElement).
    // Leaf guard for AXPosition: covers maximizeWindow and the Move path
    // (setWindowPos2), whatever the element provenance.
    if (isOwnProcessElement(window)) return;
    CGPoint t1 = CGPointMake(x, y);
    CFTypeRef newLocRef = AXValueCreate(kAXValueCGPointType, (void *)&t1);
    if (newLocRef) {
        if (window)
            AXUIElementSetAttributeValue(window, kAXPositionAttribute, newLocRef);
        CFRelease(newLocRef);
    }
}

int setWindowSize(CFTypeRef window, CGFloat w, CGFloat h) {
    // macOS 27 port: silent no-op on our own windows (see isOwnProcessElement).
    // Leaf guard for AXSize: covers maximizeWindow and the Resize path
    // (setWindowSize2). Returns 0 (failure) so callers abort the move/resize
    // mode cleanly instead of looping on a no-op.
    if (!window || isOwnProcessElement(window)) return 0;
    CGSize t2 = CGSizeMake(w, h);
    CFTypeRef newSizeRef = AXValueCreate(kAXValueCGSizeType, (void *)&t2);
    if (!newSizeRef) return 0;
    AXError result = AXUIElementSetAttributeValue(window, kAXSizeAttribute, newSizeRef);
    CFRelease(newSizeRef);
    return result == kAXErrorSuccess;
}
void setWindowPos2(CFTypeRef window, CGFloat x, CGFloat y, CGFloat baseX, CGFloat baseY, CGFloat appX, CGFloat appY) {
    setWindowPos(window, appX+x-baseX, appY+y-baseY);
}
int setWindowSize2(CFTypeRef window, CGFloat x, CGFloat y, CGFloat baseX, CGFloat baseY) {
    CGFloat appW, appH;
    if (!getWindowSize(window, &appW, &appH)) return 0;
    return setWindowSize(window, appW+x-baseX, appH+y-baseY);
}
static void maximizeForemostWindow(void) {
    CFTypeRef winRef = getForemostApp();
    if (winRef) {
        // macOS 27 port: skip our own windows before pressing the zoom button
        // (silent no-op, see isOwnProcessElement).
        if (isOwnProcessElement(winRef)) {
            CFRelease(winRef);
            return;
        }
        CFTypeRef zoomButton;
        if (AXUIElementCopyAttributeValue(winRef, kAXZoomButtonAttribute, &zoomButton) == kAXErrorSuccess) {
            AXUIElementPerformAction(zoomButton, kAXPressAction);
            CFRelease(zoomButton);
        }
        CFRelease(winRef);
    }
}
static void minimizeForemostWindow(void) {
    CFTypeRef winRef = getForemostApp();
    if (winRef) {
        // macOS 27 port: skip our own windows before pressing the minimize
        // button (silent no-op, see isOwnProcessElement).
        if (isOwnProcessElement(winRef)) {
            CFRelease(winRef);
            return;
        }
        CFTypeRef minButton;
        if (AXUIElementCopyAttributeValue(winRef, kAXMinimizeButtonAttribute, &minButton) == kAXErrorSuccess) {
            AXUIElementPerformAction(minButton, kAXPressAction);
            CFRelease(minButton);
        }
        CFRelease(winRef);
    }
}
static void maximizeWindow(CFTypeRef window, int pos) {
    if (!window) return;
    // macOS 27 port: silent no-op when the target is one of our own windows
    // (e.g. the prefs window frontmost while gesturing) — see
    // isOwnProcessElement. The argument may be an AXApplication or an AXWindow;
    // AXUIElementGetPid works on both. Also covers the direct
    // setWindowPos/setWindowSize calls below.
    if (isOwnProcessElement(window)) return;

    NSArray *screens = [NSScreen screens];
    if (!screens.count) return;
    CGEventRef ourEvent = CGEventCreate(NULL);
    CGPoint location = CGEventGetUnflippedLocation(ourEvent);
    CFRelease(ourEvent);

    NSUInteger isIn = 0;
    for (NSUInteger i = 0; i < [screens count]; i++) {
        NSRect scr = [[screens objectAtIndex:i] frame];
        NSPoint origin = scr.origin;
        NSSize size = scr.size;

        if (location.x >= origin.x && location.x <= origin.x + size.width &&
           location.y >= origin.y && location.y <= origin.y + size.height) {
            isIn = i;
            break;
        }
    }
    NSRect scr = [[screens objectAtIndex:isIn] visibleFrame];
    NSPoint origin = scr.origin;
    NSSize size = scr.size;

    CGFloat appW, appH, appX, appY;
    if (!getWindowSize(window, &appW, &appH) || !getWindowPos(window, &appX, &appY)) return;
    NSRect before = NSMakeRect(appX, appY, appW, appH);
    if (pos == 0) {
        NSValue *saved = [windowHistory restoreWindow:window current:before];
        if (!saved) return;
        NSRect frame = saved.rectValue;
        setWindowPos(window, frame.origin.x, frame.origin.y);
        setWindowSize(window, frame.size.width, frame.size.height);
        return;
    }

    CGFloat width = pos == 1 ? size.width : size.width / 2;
    CGFloat x = pos == 3 ? origin.x + width : origin.x;
    CGFloat y = [[screens objectAtIndex:0] frame].size.height - NSMaxY(scr);
    setWindowPos(window, x, y);
    setWindowSize(window, width, size.height);
    // Apps can constrain their size. Record the frame they actually accepted.
    if (getWindowSize(window, &appW, &appH) && getWindowPos(window, &appX, &appY))
        [windowHistory recordWindow:window before:before after:NSMakeRect(appX, appY, appW, appH)];
}

NSRunningApplication *applicationForElement(AXUIElementRef element) {
    pid_t pid;
    if (!element || AXUIElementGetPid(element, &pid) != kAXErrorSuccess || pid <= 0) return nil;
    return [NSRunningApplication runningApplicationWithProcessIdentifier:pid];
}

NSString *nameOfAxui(AXUIElementRef element) {
    NSRunningApplication *app = applicationForElement(element);
    return app.localizedName ?: app.executableURL.lastPathComponent;
}

CFTypeRef activateWindowAtPosition(CGFloat x, CGFloat y) {
    AXUIElementRef element = NULL;
    if (!systemWideElement ||
        AXUIElementCopyElementAtPosition(systemWideElement, x, y, &element) != kAXErrorSuccess || !element)
        return NULL;

    // AX raises on our own windows would run AppKit on a callback thread.
    NSRunningApplication *app = applicationForElement(element);
    if (!app || app.processIdentifier == getpid()) {
        CFRelease(element);
        return NULL;
    }

    CFTypeRef window = NULL, role = NULL;
    if (AXUIElementCopyAttributeValue(element, kAXRoleAttribute, &role) != kAXErrorSuccess) {
        CFRelease(element);
        if (![app activateWithOptions:0]) return NULL;
        // Activation is asynchronous. Ask the intended app for its own
        // focused window, since the system focus may still be elsewhere.
        AXUIElementRef target = AXUIElementCreateApplication(app.processIdentifier);
        if (!target) return NULL;
        AXUIElementCopyAttributeValue(target, kAXFocusedWindowAttribute, &window);
        CFRelease(target);
        return window;
    }
    CFSafeRelease(role);
    if (AXUIElementCopyAttributeValue(element, kAXWindowAttribute, &window) != kAXErrorSuccess || !window)
        window = element;
    else
        CFRelease(element);
    AXUIElementPerformAction(window, kAXRaiseAction);
    [app activateWithOptions:0];
    return window;
}

static _Atomic(CGFloat) findTabGroup_lx;
BOOL tabSelectionActive(unsigned session) {
    return enAll && (!session || (enMMAll && inputState.quickTabSwitching == session));
}

static void findTabGroup2(CFTypeRef windowRef, float cx, unsigned session) {
    CFTypeRef tmp, tmp2;
    float tabY = 0.0;
    int flag = 1;

    // windowRef = AXWindow of Safari
    if (windowRef && AXUIElementCopyAttributeValue(windowRef, kAXChildrenAttribute, &tmp) == kAXErrorSuccess) {
        CFIndex nCh = CFArrayGetCount((CFArrayRef)tmp);
        for (CFIndex i = 0; i < nCh && flag; i++) {
            CFTypeRef menuTitle = nil;
            CFTypeRef theMenu = (CFStringRef)CFArrayGetValueAtIndex(tmp, i);
            if (theMenu && AXUIElementCopyAttributeValue((AXUIElementRef)theMenu, kAXRoleAttribute, (CFTypeRef *)&menuTitle) == kAXErrorSuccess
               && menuTitle && ((CFStringCompare(menuTitle, CFSTR("AXTabGroup"), 0) == kCFCompareEqualTo))) {

                // Now theMenu = AXGroup
                if (AXUIElementCopyAttributeValue(theMenu, kAXTabsAttribute, &tmp2) == kAXErrorSuccess) {
                    CFIndex nCh = CFArrayGetCount((CFArrayRef)tmp2);
                    for (CFIndex i = 0; i < nCh && flag; i++) {
                        CFTypeRef theMenu = (CFStringRef)CFArrayGetValueAtIndex(tmp2, i);

                        CGFloat x, y, w, h;
                        if (!getWindowPos(theMenu, &x, &y) || !getWindowSize(theMenu, &w, &h)) continue;
                        tabY = y;
                        if (cx >= x && cx < x+w) {
                            if (fabs(findTabGroup_lx - x) > 10 && tabSelectionActive(session)) {
                                AXUIElementPerformAction(theMenu, kAXPressAction);
                                flag = 0;
                            }
                            findTabGroup_lx = x;
                        }
                    }
                    CFRelease(tmp2);
                }
            }
            CFSafeRelease(menuTitle);
        }
        CFRelease(tmp);
    }
    dispatch_async(dispatch_get_main_queue(), ^{
        if (!tabSelectionActive(session)) return;
        NSRect scr = [[NSScreen mainScreen] frame];
        [cursorWindow setFrameOrigin:NSMakePoint(cx - 31, scr.size.height - tabY - 20)];
    });
}

static int selectSafariTab(unsigned session) {
    CGFloat x, y;
    int ret = 0;
    getMousePosition(&x, &y);
    AXUIElementRef focusedElement = NULL;
    CFTypeRef windowRef = NULL;
    if (systemWideElement && AXUIElementCopyElementAtPosition(systemWideElement, x, y, &focusedElement) == kAXErrorSuccess && focusedElement) {
        if ([applicationForElement(focusedElement).bundleIdentifier isEqual:@"com.apple.Safari"]) {
            AXUIElementCopyAttributeValue(focusedElement, kAXWindowAttribute, &windowRef);
            findTabGroup2(windowRef ?: focusedElement, x, session);
            ret = 1;
            CFSafeRelease(windowRef);
        }
        CFRelease(focusedElement);
    }
    return ret;
}

CFTypeRef axuiUnderMouse(void) {
    CGFloat x, y;
    AXUIElementRef focusedElement = nil;
    getMousePosition(&x, &y);
    if (systemWideElement)
        AXUIElementCopyElementAtPosition(systemWideElement, x, y, &focusedElement);
    return focusedElement;
}

BOOL isMouseOnEmptySpace(void) {
    BOOL ret = NO;
    CFTypeRef axui = axuiUnderMouse();
    NSString *application = nameOfAxui(axui);
    if ([application isEqualToString:@"Finder"]) {
        CFTypeRef windowRef = nil;
        CFStringRef roleRef = nil;
        if (axui && AXUIElementCopyAttributeValue(axui, kAXWindowAttribute, &windowRef) == kAXErrorSuccess) {
            if (windowRef && AXUIElementCopyAttributeValue((AXUIElementRef)windowRef, kAXRoleAttribute, (CFTypeRef*)&roleRef) == kAXErrorSuccess &&
                roleRef && ((CFStringCompare(roleRef, CFSTR("AXScrollArea"), 0) == kCFCompareEqualTo))) {
                ret = YES;
            }
        }
        CFSafeRelease(roleRef);
        CFSafeRelease(windowRef);
    }
    CFSafeRelease(axui);
    return ret;
}

NSString* commandForGesture(NSString *gesture, int device) {
    BOOL needsApplication;
    NSString *global = [Settings globalCommandForGesture:gesture device:device needsApplication:&needsApplication];
    if (!needsApplication) return global;

    CFTypeRef axui = axuiUnderMouse();
    NSString *application = nameOfAxui(axui);

    NSDictionary *entry = [Settings mappingForDevice:device application:application
                                            gesture:gesture includeUnassigned:NO];
    NSString *ret = entry[@"Command"];

    CFSafeRelease(axui);

    return ret;
}

dispatch_queue_t commandQueue(void) {
    // Window history and multi-event keyboard commands must be ordered.
    static dispatch_queue_t queue;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        queue = dispatch_queue_create("com.jitouch.commands",
            dispatch_queue_attr_make_with_qos_class(DISPATCH_QUEUE_SERIAL, QOS_CLASS_USER_INTERACTIVE, 0));
    });
    return queue;
}

#ifdef JITOUCH_TESTS
void (^JTTestGestureHandler)(NSString *, int);
#endif

void dispatchCommandForGeneration(NSString *gesture, int device, unsigned generation) {
#ifdef JITOUCH_TESTS
    if (JTTestGestureHandler) {
        JTTestGestureHandler(gesture, device);
        return;
    }
#endif
    dispatch_async(commandQueue(), ^{
        if (generation != inputState.gestureGeneration || !enAll || (device == TRACKPAD && !enTPAll) || (device == MAGICMOUSE && !enMMAll)) return;
        NSDate *start = [NSDate date];
        doCommand(gesture, device, generation);
        NSTimeInterval timeInterval = -[start timeIntervalSinceNow];
        if (device >= 0 && device < sizeof(deviceTypeName) / sizeof(deviceTypeName[0]) && logLevel >= LOG_LEVEL_INFO) NSLog(@"Gesture for %@ took %f s", deviceTypeName[device], timeInterval);
    });
}

void dispatchCommand(NSString *gesture, int device) {
    dispatchCommandForGeneration(gesture, device, inputState.gestureGeneration);
}

BOOL confirmAppleScript(NSString *path) {
    static BOOL prompting;
    if (prompting || NSApp.modalWindow) return NO;
    prompting = YES;
    NSAlert *alert = [[NSAlert alloc] init];
    alert.messageText = @"Run AppleScript?";
    alert.informativeText = [NSString stringWithFormat:
        @"This script can control apps and change files. Only run it if you trust it.\n\n%@", path];
    [alert addButtonWithTitle:@"Cancel"];
    [alert addButtonWithTitle:@"Run Script"];
    [NSApp activate];
    NSModalResponse response = [alert runModal];
    prompting = NO;
    return response == NSAlertSecondButtonReturn;
}

static void openGestureTarget(NSString *path, unsigned generation) {
    if (!enAll || generation != inputState.gestureGeneration || !path.isAbsolutePath) return;
    BOOL opened = NO;
    if (path.length && [[NSFileManager defaultManager] fileExistsAtPath:path]) {
        NSURL *url = [NSURL fileURLWithPath:path];
        if ([Settings isAppleScript:path]) {
            if (!confirmAppleScript(path) || !enAll || generation != inputState.gestureGeneration) return;
            opened = [NSTask launchedTaskWithExecutableURL:[NSURL fileURLWithPath:@"/usr/bin/osascript"]
                                                arguments:@[url.path] error:NULL terminationHandler:nil] != nil;
        } else {
            opened = [[NSWorkspace sharedWorkspace] openURL:url];
        }
    }
    if (!opened) {
        NSAlert *alert = [[NSAlert alloc] init];
        alert.messageText = [NSString stringWithFormat:@"Can't open \"%@\"", path];
        NSWindow *window = NSApp.mainWindow;
        if (window && !window.attachedSheet)
            [alert beginSheetModalForWindow:window completionHandler:nil];
        else
            [alert runModal];
    }
}

static void doCommand(NSString *gesture, int device, unsigned generation) {
    CFTypeRef axui;
    if (device == CHARRECOGNITION) {
        axui = getForemostApp();
    } else {
        axui = axuiUnderMouse();
    }
    NSString *application = nameOfAxui(axui);

    NSDictionary *commandDict = [Settings mappingForDevice:device application:application
                                                   gesture:gesture includeUnassigned:YES];
    if (commandDict && enAll && generation == inputState.gestureGeneration) {
        CGFloat x, y;
        getMousePosition(&x, &y);
        JTCommandAction *action = [JTCommandAction resolve:commandDict application:application];
        CFTypeRef target = action.activate && device != CHARRECOGNITION ? activateWindowAtPosition(x, y) : NULL;
        CGEventFlags flags = action.flags;
        BOOL shift = (flags & kCGEventFlagMaskShift) != 0, ctrl = (flags & kCGEventFlagMaskControl) != 0;
        BOOL alt = (flags & kCGEventFlagMaskAlternate) != 0, cmd = (flags & kCGEventFlagMaskCommand) != 0;
        switch (action.kind) {
            case JTActionKindQuickTabs:
            case JTActionKindMoveResize:
            case JTActionKindAutoScroll:
            case JTActionKindNone: break;
            case JTActionKindKey:
                [keyUtil simulateKey:action.text ShftDown:shift CtrlDown:ctrl AltDown:alt CmdDown:cmd];
                break;
            case JTActionKindPhysicalKey:
                [keyUtil simulatePhysicalKeyCode:(CGKeyCode)action.code ShftDown:shift CtrlDown:ctrl AltDown:alt CmdDown:cmd];
                break;
            case JTActionKindClick: {
                CGMouseButton button = (CGMouseButton)action.code;
                CGEventType down[] = { kCGEventLeftMouseDown, kCGEventRightMouseDown, kCGEventOtherMouseDown };
                CGEventType up[] = { kCGEventLeftMouseUp, kCGEventRightMouseUp, kCGEventOtherMouseUp };
                if (button > kCGMouseButtonCenter) break;
                CGPoint point = CGPointMake(x, y);
                CGEventRef press = CGEventCreateMouseEvent(NULL, down[button], point, button);
                CGEventRef release = CGEventCreateMouseEvent(NULL, up[button], point, button);
                if (press && release) {
                    if (flags) {
                        CGEventSetFlags(press, flags);
                        CGEventSetFlags(release, flags);
                    }
                    CGEventPost(kCGSessionEventTap, press);
                    CGEventPost(kCGSessionEventTap, release);
                }
                CFSafeRelease(press);
                CFSafeRelease(release);
                break;
            }
            case JTActionKindSelectTab:
                findTabGroup_lx = -99999;
                selectSafariTab(0);
                break;
            case JTActionKindMinimize: minimizeForemostWindow(); break;
            case JTActionKindZoom: maximizeForemostWindow(); break;
            case JTActionKindTile: {
                CFTypeRef app = getForemostApp();
                maximizeWindow(app, action.code);
                CFSafeRelease(app);
                break;
            }
            case JTActionKindDock: CoreDockSendNotification(action.text); break;
            case JTActionKindMedia: [keyUtil simulateSpecialKey:action.code]; break;
            case JTActionKindCloseFinderWindows: {
                dispatch_async(dispatch_get_main_queue(), ^{
                    if (!enAll || generation != inputState.gestureGeneration) return;
                    NSAppleScript *script = [[NSAppleScript alloc] initWithSource:@"tell application \"Finder\" to close every window"];
                    [script executeAndReturnError:NULL];
                });
                break;
            }
            case JTActionKindLaunch: {
                dispatch_async(dispatch_get_main_queue(), ^{
                    if (enAll && generation == inputState.gestureGeneration) [JTApplicationLauncher launch:action.text];
                });
                break;
            }
            case JTActionKindFile: {
                dispatch_async(dispatch_get_main_queue(), ^{ openGestureTarget(action.text, generation); });
                break;
            }
            case JTActionKindWebsite: {
                NSURL *url = [Settings websiteURL:action.text];
                if (url) dispatch_async(dispatch_get_main_queue(), ^{
                    if (enAll && generation == inputState.gestureGeneration) [NSWorkspace.sharedWorkspace openURL:url];
                });
                break;
            }
        }
        CFSafeRelease(target);
    }

    CFSafeRelease(axui);
}

void setCursorWindowAtMouse(void) {
    CGEventRef ourEvent = CGEventCreate(NULL);
    CGPoint location = CGEventGetUnflippedLocation(ourEvent);
    CFRelease(ourEvent);
    [cursorWindow setFrameOrigin:NSMakePoint(location.x - 31, location.y - 29)];
}

void requestTabSelection(void) {
    if (atomic_exchange(&inputState.tabSelectionPending, YES)) return;
    dispatch_async(commandQueue(), ^{
        inputState.tabSelectionPending = NO;
        unsigned session = inputState.quickTabSwitching;
        if (!session || !tabSelectionActive(session)) return;
        static unsigned lastSession;
        BOOL first = session != lastSession;
        if (first) findTabGroup_lx = -99999;
        if (!selectSafariTab(session) || !first) return;
        lastSession = session;
        dispatch_async(dispatch_get_main_queue(), ^{
            if (!tabSelectionActive(session)) return;
            cursorImageType = 2;
            [cursorWindow display];
            [cursorWindow setLevel:NSScreenSaverWindowLevel];
            [cursorWindow makeKeyAndOrderFront:nil];
        });
    });
}
