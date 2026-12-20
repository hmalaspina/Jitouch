//
//  MouseGestures.m
//
//  Copyright 2021 Supasorn Suwajanakorn and Sukolsak Sakshuwong. All rights reserved.
//  Modified work Copyright 2021 Aaron Kollasch. All rights reserved.
//

#import "GestureInternal.h"

static BOOL thumbMiddleDown;
static os_unfair_lock thumbButtonLock = OS_UNFAIR_LOCK_INIT;
static _Atomic(unsigned) mouseGeneration;
static void postMiddleButton(CGEventType type);
static void releaseThumbButton(void) {
    os_unfair_lock_lock(&thumbButtonLock);
    if (thumbMiddleDown) {
        thumbMiddleDown = NO;
        postMiddleButton(kCGEventOtherMouseUp);
        inputState.simulating = 0;
    }
    os_unfair_lock_unlock(&thumbButtonLock);
}

void turnOffMagicMouse(void) {
    mouseGeneration++;
    releaseThumbButton();
    inputState.middleClickFlag = 0;
    inputState.magicMouseThreeFingerFlag = 0;
    inputState.simulating = 0;
    inputState.disableHorizontalScroll = 0;
    inputState.quickTabSwitching = 0;
    [cursorWindow orderOut:nil];
}

#pragma mark - Magic Mouse

static void gestureMagicMouseSwipeThreeFingers(Finger *data, int nFingers, double timestamp, int thumbPresent) {
    static double beforeendtime = -10;
    static double endtime = -1;
    static float startx[3], starty[3];
    static int lastNFingers;
    int step = 0;

    if (thumbPresent) {
        Finger tmp = data[thumbPresent - 1];
        data[thumbPresent - 1] = data[--nFingers];
        data[nFingers] = tmp;
    }

    if (lastNFingers != 3 && nFingers == 3) {
        step = 1;
        if (endtime - beforeendtime < 0.01) { //gap created by hardware (so short human can't do)
            step = 2;
        }
    } else if (lastNFingers == 3 && nFingers == 3) {
        step = 2;
    } else if (lastNFingers == 3 && nFingers != 3) {
        step = 3;
    }

    if (step == 1) { //start three fingers

        for (int i = 0; i < nFingers; i++) {
            startx[i] = data[i].px;
            starty[i] = data[i].py;
        }

        beforeendtime = timestamp;

        inputState.trigger = 0;

    } else if (step == 2) { //continue three fingers

        float sumx = 0.0f;
        float sumy = 0.0f;
        int moveRight = 0;
        int moveLeft = 0;
        int moveDown = 0;
        int moveVeryDown = 0;
        int moveUp = 0;
        for (int i = 0; i < nFingers; i++) {
            sumx += data[i].px - startx[i];
            sumy += data[i].py - starty[i];
            if (data[i].px - startx[i] > 0.01) moveRight++; //it's harder to swipe right than to swipe left
            else if (data[i].px - startx[i] < -0.015) moveLeft++;
            if (data[i].py - starty[i] < -0.03) moveDown++;
            if (data[i].py - starty[i] < -0.04) moveVeryDown++;
            else if (data[i].py - starty[i] > 0.03) moveUp++;
        }

        if (moveDown < 3 && moveUp < 3) {
            if (moveLeft == 3 && sumx < -0.25) {
                if (!inputState.trigger) {
                    dispatchCommand(@"Three-Swipe-Left", MAGICMOUSE);
                    inputState.trigger = 1;
                }
            } else if (moveRight >= 3 && sumx > 0.22) {
                if (!inputState.trigger) {
                    dispatchCommand(@"Three-Swipe-Right", MAGICMOUSE);
                    inputState.trigger = 1;
                }
            }
        } else if (moveVeryDown == 3) {
            if (sumy < -0.17) {
                if (!inputState.trigger) {
                    dispatchCommand(@"Three-Swipe-Down", MAGICMOUSE);
                    inputState.trigger = 1;
                }
            }
        } else if (moveUp == 3) {
            if (sumy > 0.25) {
                if (!inputState.trigger) {
                    dispatchCommand(@"Three-Swipe-Up", MAGICMOUSE);
                    inputState.trigger = 1;
                }
            }
        }
        beforeendtime = timestamp;
        endtime = timestamp;

    } else if (step == 3) { //end three fingers
        endtime = timestamp;
        inputState.trigger = 0;
    }

    lastNFingers = nFingers;

    if (thumbPresent) {
        Finger tmp = data[thumbPresent - 1];
        data[thumbPresent - 1] = data[nFingers];
        data[nFingers] = tmp;
    }
}

static void gestureMagicMouseTwoFingers(Finger *data, int nFingers, double timestamp, int thumbPresent) {
    static double beforeendtime = -10;
    static double endtime = -1;
    static float startx[3], starty[3];
    static int lastNFingers;
    int step = 0;

    if (thumbPresent) {
        Finger tmp = data[thumbPresent - 1];
        data[thumbPresent - 1] = data[--nFingers];
        data[nFingers] = tmp;
    }

    if (lastNFingers != 2 && nFingers == 2) {
        step = 1;
        if (endtime - beforeendtime < 0.01) { //gap created by hardware (so short human can't do)
            step = 2;
        }
    } else if (lastNFingers == 2 && nFingers == 2) {
        step = 2;
    } else if (lastNFingers == 2 && nFingers != 2) {
        step = 3;
    }

    if (step == 1) { //start two fingers

        if (data[0].px > data[1].px) {
            Finger tmp = data[0];
            data[0] = data[1];
            data[1] = tmp;
        }

        for (int i = 0; i < nFingers; i++) {
            startx[i] = data[i].px;
            starty[i] = data[i].py;
        }

        beforeendtime = timestamp;

        inputState.trigger = 0;

    } else if (step == 2) { //continue two fingers
        if (data[0].px > data[1].px) {
            Finger tmp = data[0];
            data[0] = data[1];
            data[1] = tmp;
        }

        float diffx[2], diffy[2];
        diffx[0] = data[0].px - startx[0];
        diffy[0] = data[0].py - starty[0];
        diffx[1] = data[1].px - startx[1];
        diffy[1] = data[1].py - starty[1];
        float dis0 = lenSqr(data[0].px, data[0].py, startx[0], starty[0]);
        float dis1 = lenSqr(data[1].px, data[1].py, startx[1], starty[1]);

        if (!inputState.trigger) {
            if (dis1 < 0.002 && dis0 > 0.06 && fabs(diffy[0]) < 0.05) {
                if (diffx[0] < 0) {
                    dispatchCommand(@"Middle-Fix Index-Slide-Out", MAGICMOUSE);
                    inputState.trigger = 1;
                } else {
                    dispatchCommand(@"Middle-Fix Index-Slide-In", MAGICMOUSE);
                    inputState.trigger = 1;
                }

            } else if (dis0 < 0.002 && dis1 > 0.02 && fabs(diffy[1]) < 0.05) {
                if (diffx[1] < 0) {
                    dispatchCommand(@"Index-Fix Middle-Slide-In", MAGICMOUSE);
                    inputState.trigger = 1;
                } else {
                    dispatchCommand(@"Index-Fix Middle-Slide-Out", MAGICMOUSE);
                    inputState.trigger = 1;
                }
            } else if (dis0 > 0.01 && dis1 > 0.01 && (dis0 > 0.02 || dis1 > 0.02) &&
                       fabs(diffy[0]) < 0.1 &&  fabs(diffy[1]) < 0.1) {
                if (diffx[0] < 0 && diffx[1] > 0) {
                    dispatchCommand(@"Pinch Out", MAGICMOUSE);
                    inputState.trigger = 1;
                } else if (diffx[0] > 0 && diffx[1] < 0) {
                    dispatchCommand(@"Pinch In", MAGICMOUSE);
                    inputState.trigger = 1;
                }
            }
        }

        beforeendtime = timestamp;
        endtime = timestamp;

    } else if (step == 3) { //end two fingers
        endtime = timestamp;
        inputState.trigger = 0;
    }

    lastNFingers = nFingers;

    if (thumbPresent) {
        Finger tmp = data[thumbPresent - 1];
        data[thumbPresent - 1] = data[nFingers];
        data[nFingers] = tmp;
    }
}

static int gestureMagicMouseV(const Finger *data, int nFingers) {
    static CGFloat baseX, baseY, appX, appY;
    static CFTypeRef cWindow;
    static int type = 0, firstTouch = 1, reset = 0;
    int init = 0;
    static float fing[2][2];
    static float lastMouseX = -99999, lastMouseY = -99999;

    if (cWindow == NULL) {
        if (nFingers == 2) {
            int min = data[0].px > data[1].px;
            if (firstTouch) {
                fing[0][0] = data[0].px;
                fing[0][1] = data[0].py;
                fing[1][0] = data[1].px;
                fing[1][1] = data[1].py;
                firstTouch = 0;
            }
            // If fingers change too much, need to start over.
            if (!reset && (lenSqr(fing[0][0], fing[0][1], data[0].px, data[0].py) > 0.0005 || lenSqr(fing[1][0], fing[1][1], data[1].px, data[1].py) > 0.0005))
                reset = 1;

            // Check gesture.
            if (!reset &&
               ((data[min].py > 0.9 && data[min].px <= 0.18) || (data[min].py > 0.8 && data[min].px <= 0.15)) &&
               ((data[!min].py > 0.9 && data[!min].px >= 0.82) || (data[!min].py > 0.8 && data[!min].px >= 0.85)) &&
               [JTCommandAction continuous:commandForGesture(@"V-Shape", MAGICMOUSE)] == JTActionKindMoveResize) {
                init = 1;
                type = 1;
            }
        } else if (nFingers == 0) {
            firstTouch = 1;
            reset = 0;
        }

    } else {
        // Halt.
        if (nFingers == 0 || nFingers > 2) {
            CFSafeRelease(cWindow);
            cWindow = nil;
            dispatch_async(dispatch_get_main_queue(), ^{
                @autoreleasepool {
                    [cursorWindow orderOut:nil];
                }
            });
            type = 0;
            firstTouch = 1;
            reset = 0;
        // Move or resize.
        } else if (nFingers <= 2) {
            if (type != 3-nFingers) {
                type = 3-nFingers;
                init = 1;
            }
        }
    }

    if (init) {
        getMousePosition(&baseX, &baseY);
        dispatch_async(dispatch_get_main_queue(), ^{
            @autoreleasepool {
                [cursorWindow orderOut:nil];
            }
        });
        if (cWindow == nil)
            cWindow = activateWindowAtPosition(baseX, baseY);

        if (!getWindowPos(cWindow, &appX, &appY)) {
            CFSafeRelease(cWindow);
            cWindow = NULL;
            type = 0;
        } else {

            int imageType = type - 1;
            dispatch_async(dispatch_get_main_queue(), ^{
                if (!enAll || !enMMAll) return;
                cursorImageType = imageType;
                @autoreleasepool {
                    [cursorWindow display];
                    [[cursorWindow contentView] setNeedsDisplay:YES];
                    setCursorWindowAtMouse();
                    [cursorWindow setLevel:NSScreenSaverWindowLevel];
                    [cursorWindow makeKeyAndOrderFront:nil];
                }
            });
        }
    }
    if (type) {
        CGFloat x, y;
        getMousePosition(&x, &y);
        if (init || x != lastMouseX || y != lastMouseY) {
            setCursorWindowAtMouse();
            if (type == 1) {
                setWindowPos2(cWindow, x, y, baseX, baseY, appX, appY);
            } else if (type == 2) {
                if (!setWindowSize2(cWindow, x, y, baseX, baseY)) {
                    CFSafeRelease(cWindow);
                    cWindow = nil;
                    dispatch_async(dispatch_get_main_queue(), ^{
                        @autoreleasepool {
                            [cursorWindow orderOut:nil];
                        }
                    });
                    type = 0;
                    firstTouch = 1;
                    reset = 0;
                } else {
                    float nx = x, ny = y;
                    if (x >= appX + 3)
                        baseX = x;
                    else
                        nx = appX + 3;
                    if (y >= appY + 3)
                        baseY = y;
                    else
                        ny = appY + 3;
                    if (nx != x || ny != y) {
                        mouseClick(8, nx, ny);
                    }
                }
            }
            lastMouseX = x;
            lastMouseY = y;
        }
    }

    return 0;
}

static void gestureMagicMouseTwoFixOneSlide(Finger *data, int nFingers, double timestamp, int thumbPresent) {
    static int step = 0;
    static float fing[3][2];
    // Min id
    static int mini;
    static int move = 0;
    static float last[2];

    static int lastThumbPresent = 0;
    if (!thumbPresent && lastThumbPresent && nFingers == 3) {
        thumbPresent = lastThumbPresent;
    }
    if (thumbPresent) {
        Finger tmp = data[thumbPresent - 1];
        data[thumbPresent - 1] = data[--nFingers];
        data[nFingers] = tmp;
    }
    lastThumbPresent = thumbPresent;

    if (step == 0 && nFingers == 2) {
        if (lenSqrF(data, 0, 1) < 0.4) {
            step = 1;
        }
    } else if (step == 1) {
        if (nFingers == 2 && lenSqrF(data, 0, 1) >= 0.4) {
            step = 0;
        } else if (nFingers == 3) {
            mini = 0;
            for (int i = 0; i < 3; i++) {
                fing[i][0] = data[i].px;
                fing[i][1] = data[i].py;
                if (fing[i][0] + fing[i][1] < fing[mini][0] + fing[mini][1]) {
                    mini = i;
                }
            }
            step = 2;
            move = 0;
        }
    } else if (step == 2) {
        if (nFingers != 3) {
            step = 0;
        } else {
            for (int i = 0; i < 3; i++) {
                if (i != mini && lenSqr(data[i].px, data[i].py, fing[i][0], fing[i][1]) > 0.001) {
                    step = 0;
                }
            }
            if (!move) {
                if (lenSqr(data[mini].px, data[mini].py, fing[mini][0], fing[mini][1]) > 0.001) {
                    move = 1;
                    last[0] = fing[mini][0];
                    last[1] = fing[mini][1];
                }
            } else {

                if (
                    (
                     lenSqr(data[mini].px, data[mini].py, last[0], last[1]) < 0.000001 ||
                     data[mini].state == MTTouchStateBreakTouch
                    ) &&
                    (
                     fabs(data[mini].px - fing[mini][0]) >= 0.07 * charRegIndexRingDistance / 0.33 ||
                     fabs(data[mini].py - fing[mini][1]) >= 0.08 * charRegIndexRingDistance / 0.33
                    )
                ) {
                    float dx = fabs(fing[mini][0] - data[mini].px), dy = fabs(fing[mini][1] - data[mini].py);
                    if (dx > dy) {
                        if (fing[mini][0] < data[mini].px)
                            dispatchCommand(@"Two-Fix One-Slide-Right", MAGICMOUSE);
                        else
                            dispatchCommand(@"Two-Fix One-Slide-Left", MAGICMOUSE);
                    } else {
                        if (fing[mini][1] < data[mini].py)
                            dispatchCommand(@"Two-Fix One-Slide-Up", MAGICMOUSE);
                        else
                            dispatchCommand(@"Two-Fix One-Slide-Down", MAGICMOUSE);
                    }
                    move = 0;
                    fing[mini][0] = data[mini].px;
                    fing[mini][1] = data[mini].py;
                }
                last[0] = data[mini].px;
                last[1] = data[mini].py;
            }
        }
    }
}

// AX queries can block on Safari. Keep at most one follow-up queued and
// sample the latest pointer position when the worker is ready.
static void postMiddleButton(CGEventType type) {
    CGFloat x, y;
    getMousePosition(&x, &y);
    CGEventRef event = CGEventCreateMouseEvent(NULL, type, CGPointMake(x, y), kCGMouseButtonCenter);
    if (!event) return;
    CGEventSetIntegerValueField(event, kCGMouseEventButtonNumber, 2);
    CGEventPost(kCGSessionEventTap, event);
    CFRelease(event);
}

static int gestureMagicMouseThumb(const Finger *data, int nFingers) {
    static BOOL active;
    static unsigned session, previousGeneration;
    unsigned generation = mouseGeneration;
    if (generation != previousGeneration) {
        active = NO;
        previousGeneration = generation;
    }
    int tb = 0;
    for (int i = 1; i < nFingers; i++)
        if (data[i].py < data[tb].py) tb = i;

    if (nFingers > 0 && data[tb].py <= 0.6 && data[tb].px <= 0.15) {
        if (!active) {
            active = YES;
            NSString *command = commandForGesture(@"Thumb", MAGICMOUSE);
            if (generation != mouseGeneration || !enAll || !enMMAll) return 0;
            if ([JTCommandAction continuous:command] == JTActionKindQuickTabs) {
                inputState.quickTabSwitching = ++session;
                requestTabSelection();
            } else if ([command isEqual:@"Middle Click"]) {
                os_unfair_lock_lock(&thumbButtonLock);
                if (generation == mouseGeneration) {
                    thumbMiddleDown = YES;
                    inputState.simulating = MIDDLEBUTTONDOWN;
                    inputState.simulatingByDevice = MAGICMOUSE;
                    postMiddleButton(kCGEventOtherMouseDown);
                }
                os_unfair_lock_unlock(&thumbButtonLock);
            } else {
                dispatchCommand(@"Thumb", MAGICMOUSE);
            }
        }
        return tb + 1;
    }
    if (active) {
        active = NO;
        inputState.quickTabSwitching = 0;
        dispatch_async(dispatch_get_main_queue(), ^{
            if (!inputState.quickTabSwitching) [cursorWindow orderOut:nil];
        });
        // Pair the release with the original press, even if the pointer
        // has since crossed into an app with a different thumb mapping.
        releaseThumbButton();
    }
    return 0;
}

static void gestureMagicMouseMiddleClick(const Finger *data, int nFingers) {
    inputState.middleClickFlag = (nFingers == 2 && (data[0].px > 0.47
                                         || (data[0].px > 0.35 && (data[0].px - data[1].px == 0 || (data[0].py - data[1].py) / (data[0].px - data[1].px) >= 0.16)) ))
                    || (nFingers == 1 && data[0].majorAxis > 10 && fabs(data[0].angle-1.5708) > 0.7854);
}

static int gestureMagicMouseOneFixOneTap(const Finger *data, int nFingers, double timestamp) {
    static double sttime = -1;
    static float fing[2][2];
    static int step = 0;
    static int fixId;
    static float avgx, avgy;

    if (CGEventSourceButtonState(kCGEventSourceStateHIDSystemState, kCGMouseButtonLeft)) {
        sttime = -1;
    }

    if (step == 0 && nFingers == 1) {
        step = 1;
        fixId = data[0].identifier;
        sttime = -1;
    } else if (step == 1) {
        if (nFingers == 2) {
            if (fabs(data[0].py-data[1].py) < 0.25) {
                if (sttime < 0)
                    sttime = timestamp;
                if ((data[0].identifier == fixId || data[0].size > stvt / 10 + 0.2) &&
                   (data[1].identifier == fixId || data[1].size > stvt / 10 + 0.2)) {
                    step = 2;
                    avgx = (data[0].px + data[1].px) / 2;
                    avgy = (data[0].py + data[1].py) / 2;
                    fing[0][0] = data[0].px;
                    fing[0][1] = data[0].py;
                    fing[1][0] = data[1].px;
                    fing[1][1] = data[1].py;
                }
            } else
                step = 0;
        } else if (nFingers == 1) {
            sttime = -1;
            fixId = data[0].identifier;
        } else
            step = 0;
    } else if (step == 2) {
        if (nFingers == 1) {
            if (timestamp - sttime > clickSpeed)
                step = 0;
            else {
                if (data[0].identifier == fixId) {
                    if (avgx < data[0].px) {
                        if (fabs(avgx - data[0].px) > 0.22)
                            dispatchCommand(@"Middle-Fix Index-Far-Tap", MAGICMOUSE);
                        else
                            dispatchCommand(@"Middle-Fix Index-Near-Tap", MAGICMOUSE);
                    } else {
                        if (fabs(avgx - data[0].px) > 0.22)
                            dispatchCommand(@"Index-Fix Middle-Far-Tap", MAGICMOUSE);
                        else
                            dispatchCommand(@"Index-Fix Middle-Near-Tap", MAGICMOUSE);
                    }
                }
            }
            step = 0;
        } else if (nFingers == 2) {
            if (lenSqr(data[0].px, data[0].py, fing[0][0], fing[0][1]) > 0.0007 || lenSqr(data[1].px, data[1].py, fing[1][0], fing[1][1]) > 0.0007)
                step = 0;
        } else {
            step = 0;
        }
    }

    return 0;
}

static int magicMouseCallbackImpl(MTDeviceRef device, Finger *data, int nFingers, double timestamp, int frame);
int magicMouseCallback(MTDeviceRef device, Finger *data, int nFingers, double timestamp, int frame) {
    if (!enAll || !enMMAll || nFingers < 0 || (nFingers && !data)) return 0;
    // Multiple devices of one family share the recognizer state machines.
    static os_unfair_lock lock = OS_UNFAIR_LOCK_INIT;
    @autoreleasepool {
        os_unfair_lock_lock(&lock);
        int result = 0;
        if (enAll && enMMAll)
            result = magicMouseCallbackImpl(device, data, nFingers, timestamp, frame);
        os_unfair_lock_unlock(&lock);
        return result;
    }
}

static int magicMouseCallbackImpl(MTDeviceRef device, Finger *data, int nFingers, double timestamp, int frame) {
    int ignore = 0;

    if (nFingers > 1) {
        for (int i = 0; i < nFingers;) {
            if (data[i].py < 0.3 ||
                ((data[i].px < 0.001 || data[i].px > 0.999) && data[i].size < 0.375)) {
                data[i] = data[--nFingers];
                continue; // Check the replacement contact as well.
            }
            if (data[i].size > 5.5) {
                ignore = 1;
                break;
            }
            i++;
        }
    }

    if (enMMHanded) {
        for (int i = 0; i < nFingers; i++)
            data[i].px = 1 - data[i].px;
    }

    if (!ignore) {
        int thumbPresent = gestureMagicMouseThumb(data, nFingers);
        inputState.disableHorizontalScroll = (nFingers > 1);

        inputState.magicMouseThreeFingerFlag = (nFingers - (thumbPresent > 0 ? 1 : 0) == 3);

        gestureMagicMouseSwipeThreeFingers(data, nFingers, timestamp, thumbPresent);
        gestureMagicMouseTwoFingers(data, nFingers, timestamp, thumbPresent);
        gestureMagicMouseOneFixOneTap(data, nFingers, timestamp);
        gestureMagicMouseV(data, nFingers);
        gestureMagicMouseTwoFixOneSlide(data, nFingers, timestamp, thumbPresent);
        gestureMagicMouseMiddleClick(data, nFingers);
    }

    return 0;
}
