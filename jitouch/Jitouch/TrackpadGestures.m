//
//  TrackpadGestures.m
//
//  Copyright 2021 Supasorn Suwajanakorn and Sukolsak Sakshuwong. All rights reserved.
//  Modified work Copyright 2021 Aaron Kollasch. All rights reserved.
//

#import "GestureInternal.h"

// suppress four-finger tap if pinky-to-index or index-to-pinky gestures were triggered
static BOOL trackpadTab4Triggered = FALSE;
static int trackpadTab4Step[2] = {0, 0};
static BOOL fourFingerTapTriggered = FALSE;
static float cosineBetweenVectors(float v0x, float v0y, float v1x, float v1y) {
    return (v0x*v1x + v0y*v1y) / sqrtf((v0x*v0x + v0y*v0y) * (v1x*v1x + v1y*v1y));
}

void turnOffTrackpad(void) {
    inputState.oneFixTapGeneration++;
    inputState.trackpadNFingers = 0;
    inputState.trackpadClicked = 0;
    inputState.trackpadHasTwoFingers = NO;
    inputState.lastTwoFingerTime = 0;
    inputState.lastThreeFingerTime = 0;
    inputState.lastStrokeScrollTime = 0;
    inputState.strokePointerUntil = 0;
    inputState.autoScrollFlag = 0;
    inputState.moveResizeFlag = inputState.shouldExitMoveResize = 0;
}

#pragma mark - Trackpad

static void gestureTrackpadChangeSpace(const Finger *data, int nFingers) {
    static int step = 0;
    static float fing[3][2];
    // Min id
    static int mini;
    static int move = 0;
    static float last[2];
    if (step == 0 && nFingers == 2) {
        if (lenSqrF(data, 0, 1) < 0.1) {
            step = 1;
        }
    } else if (step == 1) {
        if (nFingers == 2 && lenSqrF(data, 0, 1) >= 0.1) {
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
                            dispatchCommand(@"Two-Fix One-Slide-Right", TRACKPAD);
                        else
                            dispatchCommand(@"Two-Fix One-Slide-Left", TRACKPAD);
                    } else {
                        if (fing[mini][1] < data[mini].py)
                            dispatchCommand(@"Two-Fix One-Slide-Up", TRACKPAD);
                        else
                            dispatchCommand(@"Two-Fix One-Slide-Down", TRACKPAD);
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

static void gestureTrackpadTab4(const Finger *data, int nFingers, double timestamp, int dir) {
    static double sttime[2] = {-1, -1};
    static int lastNFingers[2] = {0};
    static float avgX[2], avgY[2];
    float avgX2, avgY2;
    static int step[2];
    if (fourFingerTapTriggered)
        step[dir] = 0;
    if (step[dir] == 0) {
        if (nFingers == 1) {
            sttime[dir] = timestamp;
            step[dir] = 1;
            avgX[dir] = data[0].px;
            avgY[dir] = data[0].py;
            lastNFingers[dir] = 1;
        }
    } else if (step[dir] == 4) {
        if (timestamp - sttime[dir] > clickSpeed)
            step[dir] = 0;
        if (nFingers == 4) {
            avgX2 = avgY2 = 0;
            for (int i = 0; i < nFingers; i++) {
                avgX2 += data[i].px;
                avgY2 += data[i].py;
            }
            avgX2 /= nFingers;
            avgY2 /= nFingers;
            if (fabs(avgX2+avgY2 - avgX[dir] - avgY[dir]) > 0.1)
                step[dir] = 0;
        } else if (nFingers > 4)
            step[dir] = 0;
        else if (nFingers == 0) {
            trackpadTab4Triggered = TRUE;
            if (dir == 1) {
                dispatchCommand(@"Pinky-To-Index", TRACKPAD);
            } else{
                dispatchCommand(@"Index-To-Pinky", TRACKPAD);
            }
            step[dir] = 0;
        }

    } else if (step[dir] >= 1) {
        if (timestamp - sttime[dir] > clickSpeed) // decreased
            step[dir] = 0;
        if (nFingers == lastNFingers[dir] + 1) {
            avgX2 = avgY2 = 0;
            for (int i = 0; i < nFingers; i++) {
                avgX2 += data[i].px;
                avgY2 += data[i].py;
            }
            avgX2 /= nFingers;
            avgY2 /= nFingers;
            if (dir ^ (avgX2 + avgY2 > avgX[dir] + avgY[dir])) {
                step[dir]++;
                avgX[dir] = avgX2;
                avgY[dir] = avgY2;
                sttime[dir] = timestamp;
            }
        } else if (nFingers < lastNFingers[dir])
            step[dir] = 0;
        lastNFingers[dir] = nFingers;
    }
    trackpadTab4Step[dir] = step[dir];
}

static void gestureTrackpadFourFingerTap(const Finger *data, int nFingers, double timestamp) {
    static double sttime = -1;
    static int step = 0;
    static double fing[4][2];
    static double fourFingerTapTime;
    fourFingerTapTriggered = FALSE;
    if (nFingers > 4)
        step = 2;
    else if (trackpadTab4Triggered) {
        step = 0;
        sttime = -1;
    }
    else if (step == 0 && nFingers == 4) {
        if (sttime == -1) {
            sttime = timestamp;
            step = 1;
            inputState.trackpadClicked = 0;
            for (int i = 0; i < 4; i++) {
                fing[i][0] = data[i].px;
                fing[i][1] = data[i].py;
            }
        }
    } else if (step == 1) {
        if (nFingers <= 1) {
            if (sttime != -1 && timestamp-sttime <= clickSpeed) {
                if (trackpadTab4Step[0] == 4 || trackpadTab4Step[1] == 4) {
                    // dispatch only if TrackpadTab4 is not triggered from the same gesture
                    fourFingerTapTime = timestamp;
                    step = 3;
                }
                else if (!inputState.trackpadClicked) {
                    dispatchCommand(@"Four-Finger Tap", TRACKPAD);
                    step = 0;
                    sttime = -1;
                }
            } else {
                step = 0;
                sttime = -1;
            }
        } else if (nFingers == 4) {
            if (lenSqr(fing[0][0], fing[0][1], data[0].px, data[0].py) > 0.001 ||
               lenSqr(fing[1][0], fing[1][1], data[1].px, data[1].py) > 0.001 ||
               lenSqr(fing[2][0], fing[2][1], data[2].px, data[2].py) > 0.001 ||
               lenSqr(fing[3][0], fing[3][1], data[3].px, data[3].py) > 0.001 ) {
                step = 2;
            }
        }
    } else if (step == 2 && nFingers <= 1) {
        step = 0;
        sttime  = -1;
    } else if (step == 3) {
        if ((trackpadTab4Step[0] != 4 && trackpadTab4Step[1] != 4) ||
            timestamp-fourFingerTapTime > clickSpeed/2) {
            if (!inputState.trackpadClicked)
                dispatchCommand(@"Four-Finger Tap", TRACKPAD);
            fourFingerTapTriggered = TRUE;
            step = 0;
            sttime = -1;
        }
    }
}

// TODO: clicking (not just tapping) should return to the normal mode
static int gestureTrackpadMoveResize(const Finger *data, int nFingers, double timestamp) {
    static int step = 0, step2, min;
    static float fing[2][2], fing2[2][2];
    static double sttime = -1;
    static int type = 0;
    static CFTypeRef cWindow = nil;
    static CGFloat baseX, baseY, appX, appY;
    static char firstTime;

    if (type) {
        if (step2 == 0) {
            if (firstTime) {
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
                    return 0;
                } else {

                    int imageType = type - 1;
                    dispatch_async(dispatch_get_main_queue(), ^{
                        if (!enAll || !enTPAll) return;
                        cursorImageType = imageType;
                        @autoreleasepool {
                            [cursorWindow display];
                            [[cursorWindow contentView] setNeedsDisplay:YES];
                            setCursorWindowAtMouse();
                            [cursorWindow setLevel:NSScreenSaverWindowLevel];
                            [cursorWindow makeKeyAndOrderFront:nil];
                        }
                    });

                    inputState.moveResizeFlag = 1;
                }
            }
            firstTime = 0;
            if (nFingers == 1) {
                sttime = -1;
                step2 = 1;
            }
        } else if (step2 == 1) {
            if (nFingers == 1 && !inputState.shouldExitMoveResize) {
                CGFloat x, y;
                getMousePosition(&x, &y);
                dispatch_async(dispatch_get_main_queue(), ^{
                    @autoreleasepool {
                        setCursorWindowAtMouse();
                    }
                });
                if (type == 1) {
                    setWindowPos2(cWindow, x, y, baseX, baseY, appX, appY);
                } else if (type == 2) {
                    if (!setWindowSize2(cWindow, x, y, baseX, baseY)) {
                        type = 0;
                        dispatch_async(dispatch_get_main_queue(), ^{
                            @autoreleasepool {
                                [cursorWindow orderOut:nil];
                            }
                        });
                        CFSafeRelease(cWindow);
                        cWindow = nil;

                        inputState.moveResizeFlag = 0;
                        //CGEventTapEnable(eventClick, false);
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
                if (sttime == -1) {
                    sttime = timestamp;
                    fing[0][0] = data[0].px;
                    fing[0][1] = data[0].py;
                }
                if (fing[0][0] != -1 && lenSqr(fing[0][0], fing[0][1], data[0].px, data[0].py) >= 0.001)
                    sttime = 0;

            } else if (nFingers == 2 && data[0].size >= 0.1 && data[1].size >= 0.1) {
                sttime = timestamp;
                step2 = 2;
                fing2[0][0] = data[0].px;
                fing2[0][1] = data[0].py;
                fing2[1][0] = data[1].px;
                fing2[1][1] = data[1].py;

            } else if ((nFingers == 0 && timestamp-sttime <= clickSpeed) || inputState.shouldExitMoveResize) { // tap or click to exit
                type = 0;
                CFSafeRelease(cWindow);
                cWindow = nil;
                dispatch_async(dispatch_get_main_queue(), ^{
                    @autoreleasepool {
                        [cursorWindow orderOut:nil];
                    }
                });

                inputState.moveResizeFlag = 0;
                //CGEventTapEnable(eventClick, false);

                inputState.shouldExitMoveResize = 0;
            } else if (nFingers == 0)
                sttime = -1;
        } else if (step2 == 2) {
            if (nFingers != 2 ||
               timestamp - sttime > clickSpeed ||
               lenSqr(fing2[0][0], fing2[0][1], data[0].px, data[0].py) > 0.001 ||
               lenSqr(fing2[1][0], fing2[1][1], data[1].px, data[1].py) > 0.001
               ) {
                step2 = 3;
            }
            if (nFingers == 1) {
                firstTime = 1;
                step2 = 0;
                type = (type == 1) ? 2 : 1;
            }
        } else if (step2 == 3 && nFingers == 1) {
            step2 = 0;
        }
    }
    if (step == 0 && nFingers == 1) {
        step = 1;
    } else if (step == 1) {
        if (nFingers == 2) {
            if (lenSqr(data[0].px, data[0].py, data[1].px, data[1].py) > 0.2)
                step = 0;
            else {
                min = 0;
                if (data[1].px+data[1].py<data[min].px+data[min].py)
                    min = 1;
                fing[0][0] = data[min].px;
                fing[0][1] = data[min].py;
                fing[1][0] = data[!min].px;
                fing[1][1] = data[!min].py;
                step = 2;
                sttime = timestamp;
            }
        } else if (nFingers == 3)
            step = 0;
    } else if (step == 2) {
        if (nFingers != 2 || timestamp- sttime > clickSpeed * 2)
            step = 0;
        else {
            if (lenSqr(fing[0][0], fing[0][1], data[min].px, data[min].py) > 0.0001
               || CGEventSourceButtonState(kCGEventSourceStateHIDSystemState, kCGMouseButtonLeft)) {
                step = 0;
            }

            if (data[!min].px > data[min].px && lenSqr(data[!min].px, data[!min].py, fing[1][0], fing[1][1]) >= 0.012) {

                // Intensive calculation - please keep to minimum :p
                float v[3][2], tmp;

                v[1][0] = data[!min].px - fing[1][0];
                v[1][1] = data[!min].py - fing[1][1];
                tmp = sqrt(v[1][0]*v[1][0] + v[1][1]*v[1][1]);
                if (tmp == 0) tmp = 1e-10;
                v[1][0] /= tmp;
                v[1][1] /= tmp;

                v[2][0] = data[!min].px - fing[0][0];
                v[2][1] = data[!min].py - fing[0][1];
                tmp = sqrt(v[2][0]*v[2][0] + v[2][1]*v[2][1]);
                if (tmp == 0) tmp = 1e-10;
                v[2][0] /= tmp;
                v[2][1] /= tmp;

                // Dot product
                if (fabs(v[2][0]*v[1][0] + v[2][1]*v[1][1]) <= 0.8) {
                    sttime = timestamp;
                    step2 = step = 0;
                    firstTime = 1;

                    if (type) {
                        type = 0;
                        CFSafeRelease(cWindow);
                        cWindow = nil;
                        dispatch_async(dispatch_get_main_queue(), ^{
                            @autoreleasepool {
                                [cursorWindow orderOut:nil];
                            }
                        });

                        inputState.moveResizeFlag = 0;
                    } else if (data[!min].py < fing[1][1]) {
                        if ([JTCommandAction continuous:commandForGesture(@"One-Fix One-Slide", TRACKPAD)] == JTActionKindMoveResize && !isMouseOnEmptySpace())
                            type = 1;
                    } else {
                        if ([JTCommandAction continuous:commandForGesture(@"One-Fix One-Slide", TRACKPAD)] == JTActionKindMoveResize && !isMouseOnEmptySpace())
                            type = 2;
                    }
                } else
                    step = 0;
            }
        }
    }

    return type || step >= 3;
}

static void gestureTrackpadOneFixTwoSlide(const Finger *data, int nFingers, double timestamp) {
    static int ena = 0, min;
    static int find[3], findc;
    static float avgy, avgx;
    static double waitFor4;
    static int reset = 0;
    static int lastNFingers;
    static CGFloat fixX, fixY;
    static float fing[3][2];
    if (!reset && (nFingers >= 3 && nFingers <= 4)) {
        if (lastNFingers != nFingers)
            ena = 0;
        if (!ena) {
            min = 0;
            for (int i = 0; i < nFingers; i++) {
                if (data[i].px+data[i].py<data[min].px+data[min].py)
                    min = i;
            }
            fixX = data[min].px;
            fixY = data[min].py;
            findc = 0;
            avgy = 0;
            avgx = 0;
            for (int i = 0; i < nFingers; i++)
                if (min != i) {
                    fing[findc][0] = data[i].px;
                    fing[findc][1] = data[i].py;
                    find[findc++] = i;
                    avgx += data[i].px;
                    avgy += data[i].py;
                }
            avgx /= findc;
            avgy /= findc;
            if (nFingers == 3) {
                if (fabs(fixX - avgx) >= 0.35)
                    waitFor4 = timestamp;
                else
                    waitFor4 = -1;
            } else if (nFingers == 4) {
                if (fabs(fixX - avgx) >= 0.45)
                    reset = 1;
                else
                    waitFor4 = -1;
            }
            ena = 1;
        } else {
            if (waitFor4 != -1 && timestamp - waitFor4 > clickSpeed)
                reset = 1;
            double avgx2 = 0, avgy2 = 0;
            for (int i = 0; i < findc; i++) {
                avgx2 += data[find[i]].px;
                avgy2 += data[find[i]].py;
            }
            avgx2 /= findc;
            avgy2 /= findc;

            if (lenSqr(fixX, fixY, data[min].px, data[min].py) > 0.001) {
                reset = 1;
            } else {
                // Reuse variables
                if (nFingers == 3 && waitFor4 == -1 &&
                   lenSqr(avgx, avgy, avgx2, avgy2) >= 0.018 &&
                   lenSqr(data[find[0]].px, data[find[0]].py, fing[0][0], fing[0][1]) >= 0.01 &&
                   lenSqr(data[find[1]].px, data[find[1]].py, fing[1][0], fing[1][1]) >= 0.01) {
                    getMousePosition(&fixX, &fixY);
                    CFTypeRef tmpRef = activateWindowAtPosition(fixX, fixY);
                    CFSafeRelease(tmpRef);

                    if (CGEventSourceButtonState(kCGEventSourceStateHIDSystemState, kCGMouseButtonLeft)) {
                        if (avgy2 > avgy) { //one fix two slide up
                            dispatchCommand(@"One-Fix-Press Two-Slide-Up", TRACKPAD);
                        } else { //one fix two slide down
                            dispatchCommand(@"One-Fix-Press Two-Slide-Down", TRACKPAD);
                        }

                        CGEventRef eventRef;

                        CGEventRef ourEvent = CGEventCreate(NULL);
                        CGPoint location = CGEventGetLocation(ourEvent);
                        CFRelease(ourEvent);

                        eventRef = CGEventCreateMouseEvent(NULL, kCGEventLeftMouseUp, location, kCGMouseButtonLeft);
                        CGEventSetIntegerValueField(eventRef, kCGMouseEventButtonNumber, 0);
                        CGEventPost(kCGSessionEventTap, eventRef);
                        CFRelease(eventRef);
                    } else {
                        if (avgy2 > avgy) { //one fix two slide up
                            dispatchCommand(@"One-Fix Two-Slide-Up", TRACKPAD);
                        } else { //one fix two slide down
                            dispatchCommand(@"One-Fix Two-Slide-Down", TRACKPAD);
                        }
                    }

                    reset = 1;
                }

                //No longer works in Snow Leopard
                /*
                if (nFingers == 4 && //one fix three slide
                   lenSqr(avgx, avgy, avgx2, avgy2) >= 0.013) {
                    dispatchCommand(@"One-Fix Three-Slide", TRACKPAD);
                    reset = 1;
                }
                 */
            }
        }
        lastNFingers = nFingers;
    } else if (nFingers <= 1 || nFingers > 4) {
        ena = 0;
        reset = 0;
        lastNFingers = nFingers;
    }
}

static void gestureTrackpadThreeFingerTap(const Finger *data, int nFingers, double timestamp) {
    static double sttime = -1;
    static int step = 0;
    static double fing[3][2];
    static int idf[3];
    if (nFingers > 3)
        step = 2;
    else if (step == 0 && nFingers == 3) {
        if (sttime == -1) {
            sttime = timestamp;
            step = 1;
            inputState.trackpadClicked = 0;
            for (int i = 0; i < 3; i++) {
                fing[i][0] = data[i].px;
                fing[i][1] = data[i].py;
            }
            idf[0] = 0;
            idf[2] = 2;
            for (int i = 0; i < 3; i++) {
                if (data[i].px + data[i].py < data[idf[0]].px + data[idf[0]].py)
                    idf[0] = i;
                if (data[i].px + data[i].py > data[idf[2]].px + data[idf[2]].py)
                    idf[2] = i;
            }
            idf[1] = 3 - idf[0] - idf[2];
            for (int i = 0; i < 3; i++)
                idf[i] = data[idf[i]].identifier;
        }
    } else if (step == 1) {
        if (nFingers <= 1) {
            if (sttime != -1 && timestamp-sttime <= clickSpeed) {
                if (!inputState.trackpadClicked)
                    dispatchCommand(@"Three-Finger Tap", TRACKPAD);
            }
            step = 0;
            sttime = -1;
        } else if (nFingers == 3) {
            if (lenSqr(fing[0][0], fing[0][1], data[0].px, data[0].py) > 0.001 ||
               lenSqr(fing[1][0], fing[1][1], data[1].px, data[1].py) > 0.001 ||
               lenSqr(fing[2][0], fing[2][1], data[2].px, data[2].py) > 0.001) {
                step = 2;
            }
        }
    } else if (step == 2 && nFingers <= 1) {
        step = 0;
        sttime  = -1;
    }
}

// Only the trackpad callback accesses this state, under trackpadLock.
static struct {
    enum { TapIdle, TapAnchored, TapTouching, TapConfirming } phase;
    MTDeviceRef device;
    unsigned generation;
    int anchorID, tapID;
    MTPoint anchor, tap;
    double anchorSince, tapStart, confirmAt;
    BOOL firm, left;
} oneFix;

static void gestureTrackpadOneFixOneTap(MTDeviceRef device, const Finger *data, int nFingers, double timestamp) {
    const double leadTime = 0.060;
    const double confirmTime = 0.030;
    unsigned generation = inputState.oneFixTapGeneration;
    if (oneFix.device != device || oneFix.generation != generation)
        oneFix.phase = TapIdle;

    if (nFingers == 0 || nFingers > 2) {
        oneFix.phase = TapIdle;
        return;
    }

    if (nFingers == 1) {
        if (data[0].state == MTTouchStateBreakTouch) {
            oneFix.phase = TapIdle;
            return;
        }
        if (oneFix.phase == TapIdle || data[0].identifier != oneFix.anchorID) {
            oneFix.phase = TapAnchored;
            oneFix.device = device;
            oneFix.generation = generation;
            oneFix.anchorID = data[0].identifier;
            oneFix.anchorSince = timestamp;
            return;
        }
        if (oneFix.phase == TapAnchored) return;
        if (lenSqr(data[0].px, data[0].py, oneFix.anchor.x, oneFix.anchor.y) > 0.001) {
            oneFix.phase = TapIdle;
            return;
        }

        // A two-finger tap often ends with a few frames of just one contact.
        // Confirm only if the original anchor stays down on its own.
        if (oneFix.phase == TapTouching) {
            if (!oneFix.firm || timestamp - oneFix.tapStart > clickSpeed) {
                oneFix.phase = TapIdle;
                return;
            }
            oneFix.phase = TapConfirming;
            oneFix.confirmAt = timestamp + confirmTime;
        } else if (timestamp >= oneFix.confirmAt) {
            oneFix.phase = TapAnchored;
            if (oneFix.generation == inputState.oneFixTapGeneration)
                dispatchCommand(oneFix.left ? @"One-Fix Left-Tap" : @"One-Fix Right-Tap", TRACKPAD);
        }
        return;
    }

    // The driver can reorder contacts between frames.
    int fixed = data[0].identifier == oneFix.anchorID ? 0 : 1;
    const Finger *anchor = &data[fixed];
    const Finger *tap = &data[1 - fixed];
    if (oneFix.phase == TapIdle || oneFix.phase == TapConfirming ||
        anchor->identifier != oneFix.anchorID || anchor->state == MTTouchStateBreakTouch ||
        tap->identifier == oneFix.anchorID) {
        oneFix.phase = TapIdle;
        return;
    }
    if (oneFix.phase == TapAnchored) {
        if (timestamp - oneFix.anchorSince < leadTime ||
            (enCharRegTP && fabs(anchor->px - tap->px) > charRegIndexRingDistance) ||
            lenSqrF(data, 0, 1) >= 0.15) {
            oneFix.phase = TapIdle;
            return;
        }
        oneFix.phase = TapTouching;
        oneFix.tapStart = timestamp;
        oneFix.tapID = tap->identifier;
        oneFix.anchor = anchor->normalized.pos;
        oneFix.tap = tap->normalized.pos;
        oneFix.firm = NO;
        oneFix.left = enHanded ^ (tap->py - anchor->py < anchor->px - tap->px);
    } else if (tap->identifier != oneFix.tapID ||
               lenSqr(anchor->px, anchor->py, oneFix.anchor.x, oneFix.anchor.y) > 0.001 ||
               lenSqr(tap->px, tap->py, oneFix.tap.x, oneFix.tap.y) > 0.001) {
        oneFix.phase = TapIdle;
        return;
    }
    if (tap->size > stvt / 10) oneFix.firm = YES;
}

static BOOL mouseIsOverBrowser(void) {
    CFTypeRef axui = axuiUnderMouse();
    NSString *application = nameOfAxui(axui);
    BOOL isBrowser = [application isEqualToString:@"Safari"] || [application isEqualToString:@"Firefox"];
    CFSafeRelease(axui);
    return isBrowser;
}

static void gestureTrackpadSwipeThreeFingers(const Finger *data, int nFingers) {
    static float startx[3], starty[3];
    static int lastNFingers;
    int step = 0;
    static int type = 0;
    static int l, r;

    if (lastNFingers != 3 && nFingers == 3) {
        step = 1;
    } else if (lastNFingers == 3 && nFingers == 3) {
        step = 2;
    } else if (lastNFingers == 3 && nFingers != 3) {
        step = 3;
    }

    if (step == 1) { //start three fingers
        l = 0; r = 0;
        for (int i = 0; i < nFingers; i++) {
            startx[i] = data[i].px;
            starty[i] = data[i].py;
            if (data[i].px+data[i].py < data[l].px+data[l].py) {
                l = i;
            } else if (data[i].px+data[i].py > data[r].px+data[r].py) {
                r = i;
            }
        }
        type = 0;
    } else if (step == 2) { //continue three fingers
        float sumx = 0.0f;
        float sumy = 0.0f;
        int moveDown = 0;
        int moveUp = 0;
        int moveLeft = 0;
        int moveRight = 0;
        for (int i = 0; i < nFingers; i++) {
            sumx += data[i].px - startx[i];
            sumy += data[i].py - starty[i];
            if (data[i].py - starty[i] < -0.08) moveDown++;
            else if (data[i].py - starty[i] > 0.08) moveUp++;
            if (data[i].px - startx[i] < -0.06) moveLeft++;
            else if (data[i].px - startx[i] > 0.06) moveRight++;
        }

        if (moveDown == 3 && type != 1) {
            if (sumy < -0.35) {
                type = 1;
                dispatchCommand(@"Three-Swipe-Down", TRACKPAD);
                for (int i = 0; i < nFingers; i++) {
                    startx[i] = data[i].px;
                    starty[i] = data[i].py;
                }
            }
        } else if (moveUp == 3 && type != 2) {
            if (sumy > 0.35) {
                type = 2;
                dispatchCommand(@"Three-Swipe-Up", TRACKPAD);
                for (int i = 0; i < nFingers; i++) {
                    startx[i] = data[i].px;
                    starty[i] = data[i].py;
                }
            }
        } else if (moveLeft == 3 && type != 3) {
            if (sumx < -0.30) {
                type = 3;
                // TODO: should check if the ACTIVE app is Safari or Firefox and,
                // if so, check if the mouse cursor is on its active WINDOW
                // that is, is it able to receive multi-touch events?
                if (!mouseIsOverBrowser()) {
                    dispatchCommand(@"Three-Swipe-Left", TRACKPAD);
                    for (int i = 0; i < nFingers; i++) {
                        startx[i] = data[i].px;
                        starty[i] = data[i].py;
                    }
                }
            }
        } else if (moveRight == 3 && type != 4) {
            if (sumx > 0.30) {
                type = 4;
                if (!mouseIsOverBrowser()) {
                    dispatchCommand(@"Three-Swipe-Right", TRACKPAD);
                    for (int i = 0; i < nFingers; i++) {
                        startx[i] = data[i].px;
                        starty[i] = data[i].py;
                    }
                }
            }
        } else {
            //3 finger pinch
            float deltalx = startx[l]-data[l].px;
            float deltaly = starty[l]-data[l].py;
            float deltarx = startx[r]-data[r].px;
            float deltary = starty[r]-data[r].py;

            float lenl = deltalx*deltalx + deltaly*deltaly;
            float lenr = deltarx*deltarx + deltary*deltary;

            float startlen = lenSqr(startx[l], starty[l], startx[r], starty[r]);
            float curlen = lenSqr(data[l].px, data[l].py, data[r].px, data[r].py);

            float deltacosine = cosineBetweenVectors(
                                                     startx[l] - data[l].px,
                                                     starty[l] - data[l].py,
                                                     startx[r] - data[r].px,
                                                     starty[r] - data[r].py
                                                     );
            if (deltacosine < 0.1 && lenl > 0.005 && lenr > 0.003) { //ring finger is harder to move
                if (curlen-startlen > 0.455 * charRegIndexRingDistance && type != 5) {
                    dispatchCommand(@"Three-Finger Pinch-Out", TRACKPAD);
                    type = 5;

                    l = 0; r = 0;
                    for (int i = 0; i < nFingers; i++) {
                        startx[i] = data[i].px;
                        starty[i] = data[i].py;
                        if (data[i].px + data[i].py < data[l].px + data[l].py) {
                            l = i;
                        } else if (data[i].px + data[i].py > data[r].px + data[r].py) {
                            r = i;
                        }
                    }
                } else if (curlen-startlen < -0.455 * charRegIndexRingDistance && type != 6) {
                    dispatchCommand(@"Three-Finger Pinch-In", TRACKPAD);
                    type = 6;

                    l = 0; r = 0;
                    for (int i = 0; i < nFingers; i++) {
                        startx[i] = data[i].px;
                        starty[i] = data[i].py;
                        if (data[i].px+data[i].py < data[l].px+data[l].py) {
                            l = i;
                        } else if (data[i].px+data[i].py > data[r].px+data[r].py) {
                            r = i;
                        }
                    }
                }
            }
        }

    } else if (step == 3) { //end three fingers
        type = 0;
    }

    lastNFingers = nFingers;
}

static void gestureTrackpadSwipeFourFingers(const Finger *data, int nFingers) {
    static float startx[4], starty[4];
    static int lastNFingers;
    int step = 0;
    static int type = 0;

    if (lastNFingers != 4 && nFingers == 4) {
        step = 1;
    } else if (lastNFingers == 4 && nFingers == 4) {
        step = 2;
    } else if (lastNFingers == 4 && nFingers != 4) {
        step = 3;
    }

    if (step == 1) { //start four fingers
        for (int i = 0; i < nFingers; i++) {
            startx[i] = data[i].px;
            starty[i] = data[i].py;
        }
        type = 0;
    } else if (step == 2) { //continue four fingers
        float sumx = 0.0f;
        float sumy = 0.0f;
        int moveDown = 0;
        int moveUp = 0;
        int moveLeft = 0;
        int moveRight = 0;
        for (int i = 0; i < nFingers; i++) {
            sumx += data[i].px - startx[i];
            sumy += data[i].py - starty[i];
            if (data[i].py - starty[i] < -0.08) moveDown++;
            else if (data[i].py - starty[i] > 0.08) moveUp++;
            if (data[i].px - startx[i] < -0.07) moveLeft++;
            else if (data[i].px - startx[i] > 0.07) moveRight++;
        }

        if (moveDown == 4) {
            if (sumy < -0.46 && type != 1) {
                type = 1;
                dispatchCommand(@"Four-Swipe-Down", TRACKPAD);
                for (int i = 0; i < nFingers; i++) {
                    startx[i] = data[i].px;
                    starty[i] = data[i].py;
                }
            }
        } else if (moveUp == 4 && type != 2) {
            if (sumy > 0.46) {
                type = 2;
                dispatchCommand(@"Four-Swipe-Up", TRACKPAD);
                for (int i = 0; i < nFingers; i++) {
                    startx[i] = data[i].px;
                    starty[i] = data[i].py;
                }
            }
        } else if (moveLeft == 4 && type != 3) {
            if (sumx < -0.40) {
                type = 3;
                dispatchCommand(@"Four-Swipe-Left", TRACKPAD);
                for (int i = 0; i < nFingers; i++) {
                    startx[i] = data[i].px;
                    starty[i] = data[i].py;
                }
            }
        } else if (moveRight == 4 && type != 4) {
            if (sumx > 0.40) {
                type = 4;
                dispatchCommand(@"Four-Swipe-Right", TRACKPAD);
                for (int i = 0; i < nFingers; i++) {
                    startx[i] = data[i].px;
                    starty[i] = data[i].py;
                }
            }
        }

    } else if (step == 3) { //end four fingers
        type = 0;
    }

    lastNFingers = nFingers;
}

static void gestureTrackpadTwoFixOneDoubleTap(const Finger *data, int nFingers, double timestamp) {
    static int step = 0;
    static double sttime;
    static float fing[3][2];
    static int idf[3];
    int i, j;
    if (nFingers <= 1 || nFingers > 3)
        step = 0;
    if (step == 0 && nFingers == 2) {
        step = 1;
    } else if (step == 1 && nFingers == 3 && data[0].size > 0.15 && data[1].size > 0.15 && data[2].size > 0.15) {
        for (i = 0; i < 3; i++) {
            fing[i][0] = data[i].px;
            fing[i][1] = data[i].py;
        }
        idf[0] = 0;
        idf[2] = 2;
        for (i = 0; i < 3; i++) {
            if (data[i].px+data[i].py < data[idf[0]].px+data[idf[0]].py)
                idf[0] = i;
            if (data[i].px+data[i].py > data[idf[2]].px+data[idf[2]].py)
                idf[2] = i;
        }
        idf[1] = 3 - idf[0] - idf[2];
        for (i = 0; i < 3; i++)
            idf[i] = data[idf[i]].identifier;

        sttime = timestamp;
        step = 2;
    } else if (step == 2 || step == 4) {
        if (timestamp - sttime > clickSpeed)
            step = 0;
        if (nFingers == 2) {
            if (step == 2) {
                sttime = timestamp;
                step = 3;
            } else if (step == 4) {
                for (i = 0; i < 3; i++) {
                    for (j = 0; j < 2; j++)
                        if (data[j].identifier == idf[i])
                            break;
                    if (j == 2) {
                        if (i == 0)
                            dispatchCommand(@"Two-Fix Index-Double-Tap", TRACKPAD);
                        else if (i == 1)
                            dispatchCommand(@"Two-Fix Middle-Double-Tap", TRACKPAD);
                        else
                            dispatchCommand(@"Two-Fix Ring-Double-Tap", TRACKPAD);
                        break;
                    }
                }

                step = 0;
            }
        }
    } else if (step == 3) {
        if (timestamp - sttime > clickSpeed)
            step = 0;
        if (nFingers == 3 && data[0].size > 0.15 && data[1].size > 0.15 && data[2].size > 0.15) {
            for (i = 0; i < 3; i++) {
                for (j = 0; j < 3; j++) {
                    if (lenSqr(fing[j][0], fing[j][1], data[i].px, data[i].py) < 0.001)
                        break;
                }
                if (j == 3) break;
            }
            if (i < 3)
                step = 0;
            else {
                step = 4;
                sttime = timestamp;
            }
        }
    }
}

static void gestureTrackpadAutoScroll(const Finger *data, int nFingers, double timestamp) {
    static double sttime;
    static int step = 0;
    static float midY;
    static int startAlready = 0;
    static int shouldCheck = 1, chk[2];
    if (nFingers != 2) {
        step = 0;
        inputState.autoScrollFlag = 0;
        shouldCheck = 1;
        return;
    }

    if (step == 0) {
        float x0 = enHanded ? 1 - data[0].px : data[0].px;
        float x1 = enHanded ? 1 - data[1].px : data[1].px;
        BOOL left = MIN(x0, x1) < 0.08;
        BOOL right = MAX(x0, x1) > 0.92;
        if ((left || right) && shouldCheck) {
            chk[0] = [JTCommandAction continuous:commandForGesture(@"Left-Side Scroll", TRACKPAD)] == JTActionKindAutoScroll;
            chk[1] = [JTCommandAction continuous:commandForGesture(@"Right-Side Scroll", TRACKPAD)] == JTActionKindAutoScroll;
            shouldCheck = 0;
        }
        if ((left && chk[0]) || (right && chk[1])) {
            step = 1;
            startAlready = 0;
            midY = (data[0].py + data[1].py) / 2;
        }
    } else if (step == 1) {
        if (timestamp > sttime) {
            float avgY = (data[0].py + data[1].py) / 2;
            float speedf = -((midY - avgY) * (midY - avgY) * (midY - avgY) * 50 * 8);
            if (!startAlready && fabs(speedf) < 0.1)
                speedf = 0;
            else
                startAlready = 1;

            int speed = (int)(speedf < 0 ? floorf(speedf) : ceilf(speedf));
            inputState.autoScrollFlag = speed == 0 ? 0 : (speed > 0 ? 1 : -1);
            CGEventRef eventRef = CGEventCreateScrollWheelEvent(NULL, kCGScrollEventUnitPixel, 1, speed);
            if (eventRef) {
                CGEventPost(kCGHIDEventTap, eventRef);
                CFRelease(eventRef);
            }
            sttime = timestamp + 0.01;
        }
    }
}

// The device callback and the preferences panel share this lock. No UI work
// or settings writes occur on the multitouch thread.
static os_unfair_lock trackpadLock = OS_UNFAIR_LOCK_INIT;
static struct {
    BOOL active;
    MTDeviceRef device;
    BOOL invalidTap;
    float pendingDistance;
    JTFingerSpacingProgress progress;
} spacingSession;

void JTBeginFingerSpacingCalibration(void) {
    os_unfair_lock_lock(&trackpadLock);
    turnOffTrackpad();
    spacingSession = (typeof(spacingSession)){ .active = YES, .progress.narrowestRing = 1 };
    os_unfair_lock_unlock(&trackpadLock);
}

JTFingerSpacingProgress JTFingerSpacingSnapshot(void) {
    os_unfair_lock_lock(&trackpadLock);
    JTFingerSpacingProgress result = spacingSession.progress;
    os_unfair_lock_unlock(&trackpadLock);
    return result;
}

void JTEndFingerSpacingCalibration(void) {
    os_unfair_lock_lock(&trackpadLock);
    spacingSession = (typeof(spacingSession)){0};
    os_unfair_lock_unlock(&trackpadLock);
}

static void sampleFingerSpacing(MTDeviceRef device, const Finger *data, int count) {
    JTFingerSpacingProgress *progress = &spacingSession.progress;
    if (progress->count >= 2 * JTFingerSpacingTaps ||
        (spacingSession.device && spacingSession.device != device)) return;

    int touches = 0;
    float x[2];
    for (int i = 0; i < count; i++) {
        if (data[i].state != MTTouchStateMakeTouch && data[i].state != MTTouchStateTouching) continue;
        if (touches < 2) x[touches] = data[i].px;
        touches++;
    }
    if (touches > 2) {
        spacingSession.invalidTap = YES;
    } else if (touches == 2 && !spacingSession.pendingDistance) {
        float distance = fabsf(x[0] - x[1]);
        if (distance > 0 && distance < 1) {
            spacingSession.device = device;
            spacingSession.pendingDistance = distance;
        }
    } else if (!touches) {
        // Wait for both fingers to lift, even if they arrive or leave separately.
        float distance = spacingSession.pendingDistance;
        if (distance > 0 && !spacingSession.invalidTap) {
            if (progress->count < JTFingerSpacingTaps)
                progress->widestMiddle = fmaxf(progress->widestMiddle, distance);
            else
                progress->narrowestRing = fminf(progress->narrowestRing, distance);
            progress->count++;
        }
        spacingSession.pendingDistance = 0;
        spacingSession.invalidTap = NO;
    }
}

static int trackpadCallbackImpl(MTDeviceRef device, Finger *data, int nFingers, double timestamp, int frame);
int trackpadCallback(MTDeviceRef device, Finger *data, int nFingers, double timestamp, int frame) {
    if (nFingers < 0 || (nFingers && !data)) return 0;
    @autoreleasepool {
        os_unfair_lock_lock(&trackpadLock);
        int result = 0;
        if (spacingSession.active)
            sampleFingerSpacing(device, data, nFingers);
        else if (enAll && enTPAll)
            result = trackpadCallbackImpl(device, data, nFingers, timestamp, frame);
        os_unfair_lock_unlock(&trackpadLock);
        return result;
    }
}

static int trackpadCallbackImpl(MTDeviceRef device, Finger *data, int nFingers, double timestamp, int frame) {
    if (DEBUG && logLevel >= LOG_LEVEL_TRACE) NSLog(@"TrackpadCallback %p", device);
    inputState.trackpadNFingers = nFingers;
    if (nFingers == 2) {
        inputState.twoFingersDistance = lenSqrF(data, 0, 1);
    } else if (nFingers > 2) {
        inputState.twoFingersDistance = 100;
        inputState.lastThreeFingerTime = inputTime();
        inputState.lastTwoFingerTime = 0;
    } else {
        inputState.twoFingersDistance = 100;
    }
    if (inputState.twoFingersDistance < 0.3f && inputTime() - inputState.lastThreeFingerTime > 0.05) {
        inputState.trackpadHasTwoFingers = TRUE;
        inputState.lastTwoFingerTime = inputTime();
    } else {
        inputState.trackpadHasTwoFingers = FALSE;
    }

    static int thumbId = -1;
    if (nFingers == 0) {
        thumbId = -1;
    }

    if (enAll && enTPAll) {
        if (enCharRegTP && !inputState.isMouseRecognizing) {
            // IMPORTANT : DO NOT CHANGE ORDER
            if (enTwoDrawing)
                trackpadRecognizerTwo(data, nFingers, timestamp);
            if (enOneDrawing)
                trackpadRecognizerOne(data, nFingers, timestamp);
        }

        // remove hovering and other touch events
        for (int i = 0; i < nFingers; i++) {
            if (
                ! (
                    data[i].state == MTTouchStateMakeTouch ||
                    data[i].state == MTTouchStateTouching ||
                    data[i].state == MTTouchStateBreakTouch
                  )
                ) {
                if (DEBUG && logLevel >= LOG_LEVEL_TRACE) NSLog(@"Filtered %d %d %f %f", data[i].identifier, data[i].state, data[i].px, data[i].py);
                data[i--] = data[--nFingers];
            }
        }

        // detect thumb & palm resting
        int cl, cli, tl, tli;
        float mY, mX;
        cl = 0;
        tl = 0;
        mY = 1;

        mX = 1 - enHanded;
        for (int i = 0; i < nFingers; i++) {
            if (enHanded) {
                if (data[i].px > 1 - 0.1) {
                    tl++;
                    tli = i;
                } else if (data[i].px > mX) {
                    mX = data[i].px;
                }
            } else {
                if (data[i].px < 0.1) {
                    tl++;
                    tli = i;
                } else if (data[i].px < mX) {
                    mX = data[i].px;
                }
            }
        }
        if (tl == 1 && nFingers > 1 && fabs(mX - data[tli].px) >= 0.25) {
            if (DEBUG && logLevel >= LOG_LEVEL_TRACE) NSLog(@"Filtered %d %d %f %f", data[tli].identifier, data[tli].state, data[tli].px, data[tli].py);
            data[tli] = data[--nFingers];
        }

        if (thumbId != -1) {
            int tmp = 1;
            for (int i = 0; i < nFingers; i++) {
                if (data[i].identifier == thumbId) {
                    if (DEBUG && logLevel >= LOG_LEVEL_TRACE) NSLog(@"Filtered thumb %d %d %f %f", data[i].identifier, data[i].state, data[i].px, data[i].py);
                    data[i] = data[--nFingers];
                    tmp = 0;
                    break;
                }
            }
            if (tmp) {
                thumbId = -1;
            }
        } else {
            for (int i = 0; i < nFingers; i++) {
                if (data[i].py < 0.1 || data[i].majorAxis - data[i].minorAxis >= 5.5) {
                    cl++;
                    cli = i;
                } else if (data[i].py<mY)
                    mY = data[i].py;
            }
            if (cl == 1 && nFingers > 1 && mY-data[cli].py >= 0.4) {
                thumbId = data[cli].identifier;
                if (DEBUG && logLevel >= LOG_LEVEL_TRACE) NSLog(@"Filtered %d %d %f %f", data[cli].identifier, data[cli].state, data[cli].px, data[cli].py);
                data[cli] = data[--nFingers];
            }
        }

        if (DEBUG && logLevel >= LOG_LEVEL_TRACE) {
            for (int i = 0; i < nFingers; i++) {
                NSLog(@"MTTouch %d %d %f %f", data[i].identifier, data[i].state, data[i].px, data[i].py);
            }
        }

        if (enHanded)
            for (int i = 0; i < nFingers; i++)
                data[i].px = 1 - data[i].px;

        BOOL moving = gestureTrackpadMoveResize(data, nFingers, timestamp);
        if (moving || inputState.isTrackpadRecognizing) oneFix.phase = TapIdle;
        if (!moving) {
            if (!inputState.isTrackpadRecognizing) {
                gestureTrackpadAutoScroll(data, nFingers, timestamp);

                gestureTrackpadOneFixOneTap(device, data, nFingers, timestamp);

                gestureTrackpadThreeFingerTap(data, nFingers, timestamp);

                gestureTrackpadOneFixTwoSlide(data, nFingers, timestamp);
                gestureTrackpadChangeSpace(data, nFingers);

                gestureTrackpadTab4(data, nFingers, timestamp, 0);
                gestureTrackpadTab4(data, nFingers, timestamp, 1);
                gestureTrackpadFourFingerTap(data, nFingers, timestamp);
                trackpadTab4Triggered = FALSE;

                gestureTrackpadSwipeThreeFingers(data, nFingers);
                gestureTrackpadSwipeFourFingers(data, nFingers);
            }
            gestureTrackpadTwoFixOneDoubleTap(data, nFingers, timestamp);
        }
    }

    return 0;
}
