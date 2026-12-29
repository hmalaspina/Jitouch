//
//  Gesture.m
//  Jitouch
//
//  Copyright 2021 Supasorn Suwajanakorn and Sukolsak Sakshuwong. All rights reserved.
//  Modified work Copyright 2021 Aaron Kollasch. All rights reserved.
//

#import "GestureInternal.h"

static const int builtinTrackpadFamilyIDs[] = {
    98, 99, 100, // built-in trackpad
    101, // retina mbp
    102, // retina macbook with the Force Touch trackpad (2015)
    103, // retina mbp 13" with the Force Touch trackpad (2015)
    104,
    105, // macbook with touch bar, m1 pro mbp
    113, // m2 mbp with touch bar
};
static const int magicMouseFamilyIDs[] = {
    112, // magic mouse & magic mouse 2
};
static const int magicTrackpadFamilyIDs[] = {
    128, // magic trackpad
    129, // magic trackpad 2
    130, // magic trackpad 3?
};
#define MINFAMILYID 98
static CFMachPortRef eventTap;
static BOOL recreatingEventTap;
static __weak Gesture *me;
static IONotificationPortRef notifications;
static io_iterator_t addedDevices, removedDevices;
CursorWindow *cursorWindow;
static int freePass;

JTInputState inputState = { .twoFingersDistance = 100.0f };

@implementation Gesture
static bool familyIsBuiltinTrackpad(int familyID) {
    for (int i = 0; i < sizeof(builtinTrackpadFamilyIDs) / sizeof(builtinTrackpadFamilyIDs[0]); i++) {
        if(builtinTrackpadFamilyIDs[i] == familyID)
            return TRUE;
    }
    return FALSE;
}

static bool familyIsMagicMouse(int familyID) {
    for (int i = 0; i < sizeof(magicMouseFamilyIDs) / sizeof(magicMouseFamilyIDs[0]); i++) {
        if(magicMouseFamilyIDs[i] == familyID)
            return TRUE;
    }
    return FALSE;
}

static bool familyIsMagicTrackpad(int familyID) {
    for (int i = 0; i < sizeof(magicTrackpadFamilyIDs) / sizeof(magicTrackpadFamilyIDs[0]); i++) {
        if(magicTrackpadFamilyIDs[i] == familyID)
            return TRUE;
    }
    return FALSE;
}

void turnOffGestures(void) {
    inputState.gestureGeneration++;
    turnOffTrackpad();
    turnOffMagicMouse();
    turnOffCharacters();
    freePass = 0;
}

#pragma mark - Hardware Add/Remove Notifications

static CFMutableArrayRef createDeviceList(void) CF_RETURNS_RETAINED;
static CFMutableArrayRef createDeviceList(void) {
    CFMutableArrayRef devices = MTDeviceCreateList();
    // Keep an empty list ready for hot-plug notifications when no device is available.
    return devices ?: CFArrayCreateMutable(NULL, 0, &kCFTypeArrayCallBacks);
}

// Owned exclusively by the main run loop. NULL during the wake-up delay.
static CFMutableArrayRef deviceList;
static unsigned reloadGeneration;

static MTContactCallbackFunction callbackForFamily(int family) {
    if (familyIsMagicMouse(family)) return magicMouseCallback;
    if (familyIsBuiltinTrackpad(family) || familyIsMagicTrackpad(family)) return trackpadCallback;
    // Keep supporting new trackpad families before their IDs are catalogued.
    return family >= MINFAMILYID ? trackpadCallback : NULL;
}

static MTContactCallbackFunction callbackForDevice(MTDeviceRef device) {
    int family = -1;
    MTDeviceGetFamilyID(device, &family);
    return callbackForFamily(family);
}

static BOOL startDevice(MTDeviceRef device) {
    MTContactCallbackFunction callback = callbackForDevice(device);
    if (!callback) return NO;
    MTRegisterContactFrameCallback(device, callback);
    MTDeviceStart(device, 0);
    return YES;
}

static void stopDevice(MTDeviceRef device) {
    MTContactCallbackFunction callback = callbackForDevice(device);
    if (!callback) return;
    MTUnregisterContactFrameCallback(device, callback);
    MTDeviceStop(device);
}

static void startDevices(void) {
    deviceList = createDeviceList();
    for (CFIndex i = 0; i < CFArrayGetCount(deviceList); i++)
        startDevice((MTDeviceRef)CFArrayGetValueAtIndex(deviceList, i));
}

static void stopDevices(void) {
    if (deviceList) {
        for (CFIndex i = 0; i < CFArrayGetCount(deviceList); i++)
            stopDevice((MTDeviceRef)CFArrayGetValueAtIndex(deviceList, i));
        CFRelease(deviceList);
        deviceList = NULL;
    }
}

static void reloadDevices(void (^restart)(void)) {
    NSCAssert(NSThread.isMainThread, @"Device changes must run on the main thread");
    unsigned generation = ++reloadGeneration;
    stopDevices();
    turnOffGestures();
    // Give the driver time to settle without sleeping in the event tap's run loop.
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC), dispatch_get_main_queue(), ^{
        if (generation == reloadGeneration) restart();
    });
}

- (void)addMultitouchDevice:(NSTimer*)theTimer {
    if (!MTDeviceGetDeviceID) return;
    NSMutableDictionary *dict = theTimer.userInfo;
    int attemptMT = [dict[@"Attempt"] intValue];
    uint64_t wanted = [dict[@"Multitouch ID"] unsignedLongLongValue];
    // The full scan includes devices connected while a reload was pending.
    if (!deviceList || [dict[@"Generation"] unsignedIntValue] != reloadGeneration) return;
    BOOL found = NO;
    CFMutableArrayRef candidates = createDeviceList();
    for (CFIndex i = 0; i < CFArrayGetCount(candidates); i++) {
        MTDeviceRef device = (MTDeviceRef)CFArrayGetValueAtIndex(candidates, i);
        uint64_t deviceID = 0;
        if (MTDeviceGetDeviceID(device, &deviceID) != noErr || deviceID != wanted) continue;

        for (CFIndex j = 0; j < CFArrayGetCount(deviceList); j++) {
            MTDeviceRef previous = (MTDeviceRef)CFArrayGetValueAtIndex(deviceList, j);
            if (MTDeviceGetDeviceID(previous, &deviceID) != noErr || deviceID != wanted) continue;
            stopDevice(previous);
            CFArrayRemoveValueAtIndex(deviceList, j);
            break;
        }
        found = startDevice(device);
        if (found) CFArrayAppendValue(deviceList, device);
        break;
    }
    CFRelease(candidates);

    if (!found && attemptMT < 3) {
        attemptMT++;
        dict[@"Attempt"] = [NSNumber numberWithInt:attemptMT];
        [NSTimer scheduledTimerWithTimeInterval:1.0 target:me selector:@selector(addMultitouchDevice:) userInfo:dict repeats:NO];
    }
}

static void multitouchDeviceAdded(void* refCon, io_iterator_t iterator) {
    io_service_t newDevice;
    while ((newDevice = IOIteratorNext(iterator))) {
        io_string_t pathName;
        CFTypeRef deviceIDRef;
        NSInteger deviceID = 0;
        IORegistryEntryGetPath(newDevice, kIOServicePlane, pathName);
        deviceIDRef = IORegistryEntrySearchCFProperty(newDevice, pathName, CFSTR("Multitouch ID"), kCFAllocatorDefault, 0);
        if (deviceIDRef != NULL) {
            deviceID = [(__bridge NSString *)deviceIDRef integerValue];
//            NSLog(@"Device's multitouch ID = %@ -> %llu", deviceIDRef, (uint64_t)deviceID);
            CFRelease(deviceIDRef);
        }

        IOObjectRelease(newDevice);

        NSMutableDictionary* dict = [NSMutableDictionary dictionaryWithDictionary:@{
            @"Multitouch ID": [NSNumber numberWithInteger:deviceID],
            @"Attempt": @0, @"Generation": @(reloadGeneration),
        }];
        [NSTimer scheduledTimerWithTimeInterval:0.0 target:me selector:@selector(addMultitouchDevice:) userInfo:dict repeats:NO];
    }
}

static void multitouchDeviceRemoved(void* refCon, io_iterator_t iterator) {
    io_service_t removedDevice;
    while ((removedDevice = IOIteratorNext(iterator))) {
        io_name_t devName;
        io_string_t pathName;
        CFTypeRef deviceIDRef;
        int familyID = -1;
        NSInteger deviceID = 0;

        IORegistryEntryGetName(removedDevice, devName);
//        NSLog(@"Device's name = %s\n", devName);
        IORegistryEntryGetPath(removedDevice, kIOServicePlane, pathName);
//        NSLog(@"Device's path in IOService plane = %s\n", pathName);

        deviceIDRef = IORegistryEntrySearchCFProperty(removedDevice, pathName, CFSTR("Family ID"), kCFAllocatorDefault, 0);
        if (deviceIDRef != NULL) {
            familyID = (int)[(__bridge NSString *)deviceIDRef integerValue];
//            NSLog(@"Device's family ID = %@ -> %d", deviceIDRef, familyID);
            CFRelease(deviceIDRef);
        }
        deviceIDRef = IORegistryEntrySearchCFProperty(removedDevice, pathName, CFSTR("Multitouch ID"), kCFAllocatorDefault, 0);
        if (deviceIDRef != NULL) {
            deviceID = [(__bridge NSString *)deviceIDRef integerValue];
//            NSLog(@"Device's multitouch ID = %@ -> %"PRIu64, deviceIDRef, (uint64_t)deviceID);
            CFRelease(deviceIDRef);
        }

        IOObjectRelease(removedDevice);

        inputState.trigger = 0;
        if (logLevel >= LOG_LEVEL_INFO) NSLog(@"Device removed: %"PRIu64" family %d", (uint64_t)deviceID, familyID);
        if (familyIsMagicMouse(familyID)) {
            if (logLevel >= LOG_LEVEL_INFO) NSLog(@"Turning off magic mouse");
            turnOffMagicMouse();
        }
    }
}

#pragma mark - CGEventCallback

static BOOL suppressStrokeScroll(CGEventRef event) {
    if (inputState.isTrackpadRecognizing) return YES;
    double last = inputState.lastStrokeScrollTime;
    if (!last || !enTPAll || !enCharRegTP) return NO;

    // Match the tail of a two-finger drawing, including its momentum. A
    // missing momentum-end event must not leave the filter armed indefinitely.
    double now = inputTime();
    int64_t phase = CGEventGetIntegerValueField(event, kCGScrollWheelEventScrollPhase);
    int64_t momentum = CGEventGetIntegerValueField(event, kCGScrollWheelEventMomentumPhase);
    BOOL fresh = !momentum && (phase & (kCGScrollPhaseBegan | kCGScrollPhaseMayBegin));
    if (fresh || now - last > 0.120) {
        atomic_compare_exchange_strong(&inputState.lastStrokeScrollTime, &last, 0);
        return NO;
    }

    // A physical wheel or Jitouch's side scrolling is a separate input.
    if (!momentum && !phase && (inputState.autoScrollFlag ||
        !CGEventGetIntegerValueField(event, kCGScrollWheelEventIsContinuous))) return NO;

    // ScrollEnded can precede MomentumBegin. Only the end of inertia is
    // final. Never overwrite a newer stroke or a reset from another thread.
    if (momentum) {
        double next = momentum == kCGMomentumScrollPhaseEnd ? 0 : now;
        atomic_compare_exchange_strong(&inputState.lastStrokeScrollTime, &last, next);
    }
    return YES;
}

static CGEventRef CGEventCallback(CGEventTapProxy proxy, CGEventType type, CGEventRef event, void *refcon) {
    // Keep tap recovery alive while disabled, but leave all input untouched.
    if (!enAll && type != kCGEventTapDisabledByTimeout && type != kCGEventTapDisabledByUserInput)
        return event;

    // A native secondary click takes priority over One-Fix Left/Right-Tap.
    // Leave the event on its normal path, including mouse drawing if enabled.
    if (enTPAll && (type == kCGEventRightMouseDown || type == kCGEventRightMouseUp))
        inputState.oneFixTapGeneration++;

    if (enTPAll && type == kCGEventLeftMouseDown) {
        double timeInterval = inputTime() - inputState.lastTwoFingerTime;
        bool suppress = inputState.trackpadHasTwoFingers || timeInterval < 0.05;
        if (suppress) {
            if (logLevel >= LOG_LEVEL_DEBUG)
                dispatch_async(dispatch_get_global_queue(QOS_CLASS_DEFAULT, 0), ^{NSLog(@"Suppressed MouseDown with %d fingers d=%f t=%f", inputState.trackpadNFingers, (double)inputState.twoFingersDistance, timeInterval);});
            return NULL;
        } else if (logLevel >= LOG_LEVEL_DEBUG)
            dispatch_async(dispatch_get_global_queue(QOS_CLASS_DEFAULT, 0), ^{NSLog(@"Did not suppress MouseDown with %d fingers d=%f t=%f", inputState.trackpadNFingers, (double)inputState.twoFingersDistance, timeInterval);});
    } else if (logLevel >= LOG_LEVEL_DEBUG && type == kCGEventLeftMouseUp) {
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_DEFAULT, 0), ^{NSLog(@"Did not suppress MouseUp with %d fingers d=%f", inputState.trackpadNFingers, (double)inputState.twoFingersDistance);});
    }

    if (type == kCGEventLeftMouseDown || type == kCGEventRightMouseDown) {

        if (inputState.isTrackpadRecognizing) {
            inputState.cancelTrackpadRecognition = 1;
            return NULL;
        }
        if (inputState.simulating) {   //inputState.simulating should be reset when mouseup, but sometimes mouseup doesn't get called
            inputState.simulating = 0; //so we have to reset it manually
        }
        NSString *gesture = nil;
        int device = 0;
        if (enMMAll && inputState.middleClickFlag) {
            gesture = @"Middle Click";
            device = MAGICMOUSE;
        } else if (enTPAll && inputState.trackpadNFingers == 3) {
            inputState.trackpadClicked = 1;
            gesture = @"Three-Finger Click";
            device = TRACKPAD;
        } else if (enTPAll && inputState.trackpadNFingers == 4) {
            inputState.trackpadClicked = 1;
            gesture = @"Four-Finger Click";
            device = TRACKPAD;
        } else if (enMMAll && inputState.magicMouseThreeFingerFlag) {
            gesture = @"Three-Finger Click";
            device = MAGICMOUSE;
        }
        if (gesture != nil) {
            NSString *command = commandForGesture(gesture, device);
            if ([command isEqualToString:@"Middle Click"]) {
                inputState.simulating = MIDDLEBUTTONDOWN;
                inputState.simulatingByDevice = device;
                CGEventSetIntegerValueField(event, kCGMouseEventButtonNumber, 2);
                CGEventSetType(event, kCGEventOtherMouseDown);
            } else if ([command isEqualToString:@"Left Click"]) {
                inputState.simulating = LEFTBUTTONDOWN;
                CGEventSetIntegerValueField(event, kCGMouseEventButtonNumber, 0);
                CGEventSetType(event, kCGEventLeftMouseDown);
            } else if ([command isEqualToString:@"Right Click"]) {
                inputState.simulating = RIGHTBUTTONDOWN;
                CGEventSetIntegerValueField(event, kCGMouseEventButtonNumber, 1);
                CGEventSetType(event, kCGEventRightMouseDown);
            } else if ([command isEqualToString:@"Open Link in New Tab"]) {
                inputState.simulating = COMMANDANDLEFTBUTTONDOWN;
                CGEventSetIntegerValueField(event, kCGMouseEventButtonNumber, 0);
                CGEventSetFlags(event, kCGEventFlagMaskCommand);
                CGEventSetType(event, kCGEventLeftMouseDown);
            } else if (command == nil) {
            } else { // command that will be done by this case must not create a new click event
                inputState.simulating = IGNOREMOUSE;
                dispatchCommand(gesture, device);
                return NULL;
            }
        }

        if (inputState.moveResizeFlag) {
            inputState.shouldExitMoveResize = 1;
            return NULL;
        }

    } else if (type == kCGEventLeftMouseUp || type == kCGEventRightMouseUp) {
        if (inputState.simulating == MIDDLEBUTTONDOWN) {
            CGEventSetIntegerValueField(event, kCGMouseEventButtonNumber, 2);
            CGEventSetType(event, kCGEventOtherMouseUp);
            inputState.simulating = 0;
            if (logLevel >= LOG_LEVEL_DEBUG) NSLog(@"Simulated MiddleMouseUp");
        } else if (inputState.simulating == LEFTBUTTONDOWN) {
            CGEventSetIntegerValueField(event, kCGMouseEventButtonNumber, 0);
            CGEventSetType(event, kCGEventLeftMouseUp);
            inputState.simulating = 0;
            if (logLevel >= LOG_LEVEL_DEBUG) NSLog(@"Simulated LeftMouseUp");
        } else if (inputState.simulating == RIGHTBUTTONDOWN) {
            CGEventSetIntegerValueField(event, kCGMouseEventButtonNumber, 1);
            CGEventSetType(event, kCGEventRightMouseUp);
            inputState.simulating = 0;
            if (logLevel >= LOG_LEVEL_DEBUG) NSLog(@"Simulated RightMouseUp");
        } else if (inputState.simulating == COMMANDANDLEFTBUTTONDOWN) {
            CGEventSetIntegerValueField(event, kCGMouseEventButtonNumber, 0);
            CGEventSetFlags(event, kCGEventFlagMaskCommand);
            CGEventSetType(event, kCGEventLeftMouseUp);
            inputState.simulating = 0;
            if (logLevel >= LOG_LEVEL_DEBUG) NSLog(@"Simulated CommandLeftMouseUp");
        } else if (inputState.simulating == IGNOREMOUSE) {
            inputState.simulating = 0;
            return NULL;
        }

    } else if (type == kCGEventScrollWheel) {
        if (inputState.magicMouseThreeFingerFlag || suppressStrokeScroll(event))
            return NULL;
        else if (inputState.autoScrollFlag) {
            int64_t sc = CGEventGetIntegerValueField(event, kCGScrollWheelEventDeltaAxis1);
            if (sc*inputState.autoScrollFlag <= 0)
                return NULL;
        } else if (inputState.disableHorizontalScroll)
            CGEventSetIntegerValueField(event, kCGScrollWheelEventDeltaAxis2, 0);
        else if ((inputState.trackpadNFingers == 3 || inputState.trackpadNFingers == 4) && inputState.simulating == MIDDLEBUTTONDOWN)
            return NULL;
    } else if (type == kCGEventMouseMoved) {
        double pointerUntil = inputState.strokePointerUntil;
        if (inputState.quickTabSwitching) {
            requestTabSelection();
        } else if (inputState.simulating == MIDDLEBUTTONDOWN) {
            CGEventSetIntegerValueField(event, kCGMouseEventButtonNumber, 2);
            CGEventSetType(event, kCGEventOtherMouseDragged);
        } else if (pointerUntil && enTPAll && enCharRegTP && enTwoDrawing && !inputState.moveResizeFlag &&
                   inputState.isTrackpadRecognizing != 1 && inputTime() < pointerUntil) {
            return NULL;
        }
    } else if (type == kCGEventLeftMouseDragged || type == kCGEventRightMouseDragged) {
        if (inputState.simulating == MIDDLEBUTTONDOWN) {
            CGEventSetIntegerValueField(event, kCGMouseEventButtonNumber, 2);
            CGEventSetType(event, kCGEventOtherMouseDragged);
        }
    } else if (type == kCGEventTapDisabledByUserInput) {
        if (eventTap) CGEventTapEnable(eventTap, true);
        return NULL;
    } else if (type == kCGEventTapDisabledByTimeout) {
        dispatch_async(dispatch_get_main_queue(), ^{
            if (recreatingEventTap || !eventTap) return;
            recreatingEventTap = TRUE;
            NSLog(@"Received kCGEventTapDisabledByTimeout; attempting to recreate CGEventTap. In Jitouch preferences, choose General → Open Settings… and allow Jitouch to control your Mac.");
            CFMachPortInvalidate(eventTap);
            CFRelease(eventTap);
            eventTap = [me createEventTap];
            if (eventTap == nil) {
                NSLog(@"Could not create CGEventTap. Scheduling retries.");
                eventTapTries = 0;
                [NSTimer scheduledTimerWithTimeInterval:1.0 target:me selector:@selector(createEventTapTimer:) userInfo:nil repeats:NO];
            } else {
                recreatingEventTap = FALSE;
            }
        });
        return NULL;
    }

    const int button = charRegMouseButton;
    if (enCharRegMM && !inputState.isTrackpadRecognizing && (button == 0 || button == 1)) {
        CGEventType nType = CGEventGetType(event);

        CGEventType mouseDown, mouseUp, mouseDrag;
        if (button == 0) {
            mouseDown = kCGEventOtherMouseDown;
            mouseUp = kCGEventOtherMouseUp;
            mouseDrag = kCGEventOtherMouseDragged;
        } else {
            mouseDown = kCGEventRightMouseDown;
            mouseUp = kCGEventRightMouseUp;
            mouseDrag = kCGEventRightMouseDragged;
        }
        if (!freePass) {
            if (nType == mouseDown) {
                return NULL;
            } else if ((nType == mouseDrag) &&
                       (!inputState.simulating || (inputState.simulating == MIDDLEBUTTONDOWN && inputState.simulatingByDevice != TRACKPAD)))
            {
                CGPoint tmp = CGEventGetLocation(event);

                if (!inputState.isMouseRecognizing) {
                    inputState.isMouseRecognizing = 1;
                    mouseRecognizer(tmp.x, -tmp.y, 0);
                } else {
                    if (mouseRecognizer(tmp.x, -tmp.y, 1))
                        inputState.isMouseRecognizing = 2;
                }
                return NULL;
            } else if (nType == mouseUp) {
                if (inputState.isMouseRecognizing == 2) {
                    CGPoint tmp = CGEventGetLocation(event);
                    mouseRecognizer((float)tmp.x, -(float)tmp.y, 2);
                } else {
                    cancelMouseStroke();
                    freePass = 1;
                    CGEventRef eventRef;

                    CGEventRef ourEvent = CGEventCreate(NULL);
                    CGPoint location = CGEventGetLocation(ourEvent);
                    CFRelease(ourEvent);

                    if (button == 0) { // Middle
                        eventRef = CGEventCreateMouseEvent(NULL, kCGEventOtherMouseDown, location, kCGMouseButtonCenter);
                        CGEventSetIntegerValueField(eventRef, kCGMouseEventButtonNumber, 2);
                        CGEventPost(kCGSessionEventTap, eventRef);
                        CFRelease(eventRef);

                        eventRef = CGEventCreateMouseEvent(NULL, kCGEventOtherMouseUp, location, kCGMouseButtonCenter);
                        CGEventPost(kCGSessionEventTap, eventRef);
                        CFRelease(eventRef);
                    } else {
                        eventRef = CGEventCreateMouseEvent(NULL, kCGEventRightMouseDown, location, kCGMouseButtonRight);
                        CGEventPost(kCGSessionEventTap, eventRef);
                        CFRelease(eventRef);

                        eventRef = CGEventCreateMouseEvent(NULL, kCGEventRightMouseUp, location, kCGMouseButtonRight);
                        CGEventPost(kCGSessionEventTap, eventRef);
                        CFRelease(eventRef);
                    }
                }
                inputState.isMouseRecognizing = 0;
                return NULL;
            }
        } else if (nType == mouseUp)
            freePass = 0;
    }

    return event;
}

- (CFMachPortRef)createEventTap {
    CGEventMask eventMask;
    CFRunLoopSourceRef runLoopSource;

    eventMask = CGEventMaskBit(kCGEventScrollWheel) |
    CGEventMaskBit(kCGEventMouseMoved) |
    CGEventMaskBit(kCGEventLeftMouseDown) |
    CGEventMaskBit(kCGEventLeftMouseUp) |
    CGEventMaskBit(kCGEventRightMouseDown) |
    CGEventMaskBit(kCGEventRightMouseUp) |
    CGEventMaskBit(kCGEventOtherMouseDown) |
    CGEventMaskBit(kCGEventOtherMouseUp) |
    CGEventMaskBit(kCGEventLeftMouseDragged) |
    CGEventMaskBit(kCGEventRightMouseDragged) |
    CGEventMaskBit(kCGEventOtherMouseDragged);
    //CGEventMaskBit(kCGEventKeyUp) |
    //CGEventMaskBit(kCGEventKeyDown);
    CFMachPortRef eventTap = CGEventTapCreate(kCGSessionEventTap, kCGHeadInsertEventTap, 0, eventMask, CGEventCallback, NULL);

    if (eventTap != nil) {
        runLoopSource = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, eventTap, 0);
        if (!runLoopSource) {
            CFMachPortInvalidate(eventTap);
            CFRelease(eventTap);
            return NULL;
        }
        CFRunLoopAddSource(CFRunLoopGetMain(), runLoopSource, kCFRunLoopCommonModes);
        CFRelease(runLoopSource);
        CGEventTapEnable(eventTap, true);
    }

    return eventTap;
}

static int eventTapTries = 0;

- (void)retryEventTapIfNeeded {
    if (eventTap || recreatingEventTap) return;
    recreatingEventTap = TRUE;
    eventTapTries = 0;
    [self createEventTapTimer:nil];
}

- (void)createEventTapTimer:(NSTimer *)timer {
    CFMachPortRef newEventTap = nil;
    newEventTap = [me createEventTap];
    if (newEventTap == nil) {
        if (logLevel >= LOG_LEVEL_DEBUG) NSLog(@"Could not create CGEventTap (try %d)", eventTapTries);
        eventTapTries++;
        if (eventTapTries < 300) {
            [NSTimer scheduledTimerWithTimeInterval:1.0 target:me selector:@selector(createEventTapTimer:) userInfo:nil repeats:NO];
        } else {
            recreatingEventTap = FALSE;
            NSLog(@"Could not create CGEventTap after 5 minutes. Check the Mac control permission in Jitouch preferences.");
        }
    } else {
        NSLog(@"CGEventTap created");
        eventTap = newEventTap;
        recreatingEventTap = FALSE;
    }
}

#pragma mark - Init

- (id)init {
    if (logLevel >= LOG_LEVEL_INFO) NSLog(@"Initializing.");
    if (self = [super init]) {
        me = self;
        cursorWindow = [[CursorWindow alloc] init];

        initializeCommands();
        initializeStrokeInput();

        startDevices();

        notifications = IONotificationPortCreate(kIOMainPortDefault);
        CFRunLoopSourceRef source = notifications ? IONotificationPortGetRunLoopSource(notifications) : NULL;
        if (source) {
            CFRunLoopAddSource(CFRunLoopGetMain(), source, kCFRunLoopDefaultMode);
            // Each registration consumes its own matching dictionary.
            CFMutableDictionaryRef added = IOServiceNameMatching("AppleMultitouchDevice");
            if (added && IOServiceAddMatchingNotification(notifications, kIOFirstMatchNotification, added,
                    multitouchDeviceAdded, NULL, &addedDevices) == KERN_SUCCESS) {
                // startDevices already registered the devices present at launch.
                io_service_t device;
                while ((device = IOIteratorNext(addedDevices))) IOObjectRelease(device);
            }
            CFMutableDictionaryRef removed = IOServiceNameMatching("AppleMultitouchDevice");
            if (removed && IOServiceAddMatchingNotification(notifications, kIOTerminatedNotification, removed,
                    multitouchDeviceRemoved, NULL, &removedDevices) == KERN_SUCCESS)
                multitouchDeviceRemoved(NULL, removedDevices);
        }

        eventTap = [me createEventTap];
        if (eventTap == nil) {
            NSLog(@"Could not create CGEventTap. In Jitouch preferences, choose General → Open Settings… and allow Jitouch to control your Mac.");
            recreatingEventTap = TRUE;
            eventTapTries = 0;
            [NSTimer scheduledTimerWithTimeInterval:1.0 target:me selector:@selector(createEventTapTimer:) userInfo:nil repeats:NO];
        }

    }
    return self;
}

- (void)reload {
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(), ^{ [self reload]; });
        return;
    }
    if (logLevel >= LOG_LEVEL_INFO) NSLog(@"Reloading gestures.");
    reloadDevices(^{ startDevices(); [self retryEventTapIfNeeded]; });
}

#pragma mark -

- (void)dealloc {
    reloadGeneration++;
    if (addedDevices) IOObjectRelease(addedDevices);
    if (removedDevices) IOObjectRelease(removedDevices);
    if (notifications) IONotificationPortDestroy(notifications);
    addedDevices = removedDevices = IO_OBJECT_NULL;
    notifications = NULL;
    if (eventTap) {
        CFMachPortInvalidate(eventTap);
        CFRelease(eventTap);
        eventTap = NULL;
    }
    stopDevices();
    cursorWindow = nil;
    releaseCommands();
    releaseStrokeInput();
}

@end
