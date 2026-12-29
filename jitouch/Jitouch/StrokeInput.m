//
//  StrokeInput.m
//
//  Copyright 2021 Supasorn Suwajanakorn and Sukolsak Sakshuwong. All rights reserved.
//  Modified work Copyright 2021 Aaron Kollasch. All rights reserved.
//

#import "GestureInternal.h"

static JTStrokeOverlay *gestureWindow;
// Each callback stream owns its recognizer's mutable stroke state.
static JTStrokeRecognizer *trackpadStroke;
static JTStrokeRecognizer *mouseDrawing;
// Mouse drawing and its timer belong to the main event tap.
static BOOL mouseDrawingCancelled;
static unsigned mouseStroke;
static NSTimer *mouseHintTimer;

#ifdef JITOUCH_TESTS
JTStrokeRecognizer *JTMouseRecognizerForTesting(void) { return mouseDrawing; }
BOOL JTMouseStrokeCancelled(void) { return mouseDrawingCancelled; }
BOOL JTHasHintTimer(void) { return mouseHintTimer != nil; }
#endif

static void stopMouseHint(void) {
    [mouseHintTimer invalidate];
    mouseHintTimer = nil;
}

void initializeStrokeInput(void) {
    gestureWindow = [[JTStrokeOverlay alloc] init];
    trackpadStroke = [[JTStrokeRecognizer alloc] init];
    mouseDrawing = [[JTStrokeRecognizer alloc] init];
}

void releaseStrokeInput(void) {
    stopMouseHint();
    gestureWindow = nil;
    trackpadStroke = mouseDrawing = nil;
}

void cancelMouseStroke(void) {
    stopMouseHint();
    mouseStroke++;
    [gestureWindow clear];
}

void turnOffCharacters(void) {
    stopMouseHint();
    mouseDrawingCancelled = YES;
    mouseStroke++;
    @autoreleasepool {
    [gestureWindow clear];
    }
    inputState.isTrackpadRecognizing = 0;
    inputState.isMouseRecognizing = 0;
    inputState.cancelTrackpadRecognition = 0;
}

#pragma mark - Character Recognizer

static float hintDeltaY, hintWidth, hintHeight;
static const float hintWaitTime = 0.3f;

static void updateMouseDrawing(dispatch_block_t update) {
    unsigned stroke = mouseStroke;
    dispatch_async(dispatch_get_main_queue(), ^{
        if (stroke == mouseStroke && !mouseDrawingCancelled && enAll && enCharRegMM) update();
    });
}

int mouseRecognizer(float x, float y, int step) {
    static float lpos[2];
    static const float dst = 5;

    static float firstPos[2];
    static float top, bottom, left, right;

    static int distCounter = 0;
    int returnValue = 0;
    if (step == 0) {
        stopMouseHint();
        mouseDrawingCancelled = NO;
        mouseStroke++;
        @autoreleasepool {
            lpos[0] = x;
            lpos[1] = y;
            firstPos[0] = lpos[0];
            firstPos[1] = lpos[1];
            [mouseDrawing reset];
            top = -10000;
            bottom = 10000;
            left = 10000;
            right = -10000;
            distCounter = 0;

            updateMouseDrawing(^{
                [gestureWindow setHintText:nil];
                [gestureWindow setUpWindowForMagicMouse];
                [gestureWindow addRelativePointX:0 Y:0];
            });
        };

    } else if (step == 1) {
        if (mouseDrawingCancelled) return 1;
        if (y > top)
            top = y;
        if (y < bottom)
            bottom = y;
        if (x > right)
            right = x;
        if (x < left)
            left = x;
        if (lenSqr(lpos[0], lpos[1], x, y) > dst) {
            @autoreleasepool {
                float deg = atan2(y - lpos[1], x - lpos[0]);
                if (![mouseDrawing advance:deg]) {
                    // Consume this drag through mouse-up without replaying a click.
                    mouseDrawingCancelled = YES;
                    stopMouseHint();
                    [gestureWindow clear];
                    return 1;
                }
                lpos[0] = x;
                lpos[1] = y;

                float dx = x - firstPos[0], dy = y - firstPos[1];
                updateMouseDrawing(^{
                    [gestureWindow addRelativePointX:dx Y:dy];
                    [gestureWindow setHintText:nil];
                });

                if (distCounter >= 0) {
                    distCounter++;
                    if (distCounter >= 3) {
                        updateMouseDrawing(^{
                            [gestureWindow show];
                        });
                        distCounter = -1;
                        returnValue = 1;
                    }
                }
                stopMouseHint();
                mouseHintTimer = [NSTimer scheduledTimerWithTimeInterval:hintWaitTime repeats:NO block:^(NSTimer *timer) {
                    NSString *hint = [mouseDrawing resultWithDeltaY:hintDeltaY width:hintWidth height:hintHeight];
                    [gestureWindow setHintText:hint];
                }];
                hintDeltaY = y - firstPos[1];
                hintWidth = right - left;
                hintHeight = top - bottom;
            }
        }
    } else if (step == 2) {
        mouseStroke++;
        stopMouseHint();
        [gestureWindow clear];
        if (mouseDrawingCancelled) return 0;
        NSString *command = [mouseDrawing resultWithDeltaY:y - firstPos[1] width:right - left height:top - bottom];
        dispatchCommand(command, CHARRECOGNITION);
        return 1;
    }
    return returnValue;
}

void updateTrackpadDrawing(unsigned generation, dispatch_block_t update) {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (generation == inputState.gestureGeneration && enAll && enTPAll && enCharRegTP && !inputState.isMouseRecognizing)
            update();
    });
}

void trackpadRecognizerOne(const Finger *data, int nFingers, double timestamp) {
    static float lpos[2];
    static int step = 0;
    static unsigned previousGeneration;
    unsigned generation = inputState.gestureGeneration;
    if (generation != previousGeneration) {
        step = 0;
        previousGeneration = generation;
    }
    static const float dst = 0.0002;

    static float firstY;
    static float top, bottom, left, right;
    static double sttime = -1;
    static float fing[2][2];
    static int fixId;

    static double hintTime;
    static CGFloat mx, my;

    if (step == 0 && nFingers == 1) {
        step = 1;
        fixId = data[0].identifier;
        sttime = -1;
    } else if (step == 1 && nFingers == 2) {
        if (nFingers == 2) {
            if (fabs(data[0].px-data[1].px) > charRegIndexRingDistance && fabs(data[0].py-data[1].py)< 0.5 && fabs(data[0].px-data[1].px) < 0.65 &&
               !CGEventSourceButtonState(kCGEventSourceStateHIDSystemState, kCGMouseButtonLeft)) {
                if (sttime < 0)
                    sttime = timestamp;
                if ((data[0].identifier == fixId || data[0].size > stvt / 10) &&
                   (data[1].identifier == fixId || data[1].size > stvt / 10)) {
                    step = 2;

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
            if (timestamp - sttime > clickSpeed || (inputState.isTrackpadRecognizing > 0 && inputState.isTrackpadRecognizing != 1)) {
                step = 0;
            } else {
                @autoreleasepool {
                    getMousePosition(&mx, &my);

                    step = 3;
                    inputState.isTrackpadRecognizing = 1;
                    lpos[0] = data[0].px;
                    lpos[1] = data[0].py;
                    firstY = lpos[1];

                    [trackpadStroke reset];
                    top = 0;
                    bottom = 1;
                    left = 1;
                    right = 0;

                    float drawX = data[0].px, drawY = data[0].py;
                    updateTrackpadDrawing(generation, ^{
                        [gestureWindow setHintText:nil];
                        [gestureWindow setUpWindowForTrackpad];
                        [gestureWindow addPointX:drawX Y:drawY];
                        [gestureWindow show];
                    });

                    step = 3;
                }
            }
        } else if (nFingers == 2) {
            if (lenSqr(data[0].px, data[0].py, fing[0][0], fing[0][1]) > 0.001 || lenSqr(data[1].px, data[1].py, fing[1][0], fing[1][1]) > 0.001)
                step = 0;
        } else {
            step = 0;
        }

    } else if (step == 3) {
        if (nFingers != 1 || inputState.cancelTrackpadRecognition) {
            step = 0;
            @autoreleasepool {
                mouseClick(8, mx, my);
                if (!inputState.cancelTrackpadRecognition && nFingers == 0) {
                    NSString *commandString = [trackpadStroke resultWithDeltaY:lpos[1] - firstY width:right - left height:top - bottom];
                    dispatchCommandForGeneration(commandString, CHARRECOGNITION, generation);
                }
                inputState.cancelTrackpadRecognition = 0;
                updateTrackpadDrawing(generation, ^{
                    [gestureWindow clear];
                });
            }
            inputState.isTrackpadRecognizing = 0;
        } else {
            if (hintTime > 0 && timestamp - hintTime >= hintWaitTime) {
                NSString *hint = [trackpadStroke resultWithDeltaY:lpos[1] - firstY width:right - left height:top - bottom];
                updateTrackpadDrawing(generation, ^{ [gestureWindow setHintText:hint]; });
                hintTime = -1;
            }

            if (data[0].py > top)
                top = data[0].py;
            if (data[0].py < bottom)
                bottom = data[0].py;
            if (data[0].px > right)
                right = data[0].px;
            if (data[0].px < left)
                left = data[0].px;
            if (lenSqr(lpos[0], lpos[1], data[0].px, data[0].py) > dst) {
                float deg = atan2(data[0].py - lpos[1], data[0].px - lpos[0]);
                if (![trackpadStroke advance:deg]) inputState.cancelTrackpadRecognition = 1;
                @autoreleasepool {
                    lpos[0] = data[0].px;
                    lpos[1] = data[0].py;
                    float drawX = data[0].px, drawY = data[0].py;
                    updateTrackpadDrawing(generation, ^{
                        [gestureWindow addPointX:drawX Y:drawY];
                    });
                }
                hintTime = timestamp;
                updateTrackpadDrawing(generation, ^{ [gestureWindow setHintText:nil]; });
            }

            mouseClick(8, 10000, 10000);
        }
    }
}

void trackpadRecognizerTwo(const Finger *data, int nFingers, double timestamp) {
    static float lpos[2];
    static int step = 0;
    static int contactIDs[2], remainingID;
    static BOOL holdingLastFinger;
    static unsigned previousGeneration;
    unsigned generation = inputState.gestureGeneration;
    if (generation != previousGeneration) {
        step = 0;
        holdingLastFinger = NO;
        previousGeneration = generation;
    }
    static const float dst = 0.0002;

    static float firstY;
    static float top, bottom, left, right;
    static float fing[2][2];
    static double sttime;

    static double hintTime;
    static int distCounter = 0;
    float x, y;

    // Renew only from contact frames. A missed lift or unplugged trackpad
    // must never leave the session's pointer blocked.
    const double pointerTimeout = 0.100;
    if (holdingLastFinger) {
        double now = inputTime();
        holdingLastFinger = nFingers == 1 && data[0].identifier == remainingID &&
                            data[0].state == MTTouchStateTouching && now < inputState.strokePointerUntil;
        inputState.strokePointerUntil = holdingLastFinger ? now + pointerTimeout : 0;
    }

    if (step == 0 && nFingers < 2) {
        step = 1;
    } else if (step == 1 && nFingers == 2) {
        int leftIndex = data[0].px > data[1].px;
        if (fabs(data[0].px-data[1].px) > charRegIndexRingDistance &&
           fabs(data[0].px-data[1].px) < 0.65 &&
           fabs(data[0].py-data[1].py)< 0.6  &&
           data[!leftIndex].py-data[leftIndex].py + data[!leftIndex].py > -0.12 &&
           data[0].py > 0.14 && data[1].py > 0.14 &&
           !CGEventSourceButtonState(kCGEventSourceStateHIDSystemState, kCGMouseButtonLeft) &&
           !(data[0].majorAxis >= 11 && data[1].majorAxis >= 11 && data[!leftIndex].angle > 1.5708 && data[leftIndex].angle < 1.5708 && data[!leftIndex].angle-data[leftIndex].angle > 0.5)) {
            @autoreleasepool {
                x = (data[0].px + data[1].px) / 2;
                y = (data[0].py + data[1].py) / 2;

                step = 3;
                contactIDs[0] = data[0].identifier;
                contactIDs[1] = data[1].identifier;
                inputState.strokePointerUntil = inputTime() + pointerTimeout;
                inputState.isTrackpadRecognizing = 2;
                lpos[0] = x;
                lpos[1] = y;
                firstY = lpos[1];
                fing[0][0] = data[0].px;
                fing[0][1] = data[0].py;
                fing[1][0] = data[1].px;
                fing[1][1] = data[1].py;
                [trackpadStroke reset];
                top = 0;
                bottom = 1;
                left = 1;
                right = 0;

                distCounter = 0;
                updateTrackpadDrawing(generation, ^{
                    [gestureWindow setHintText:nil];
                    [gestureWindow setUpWindowForTrackpad];
                    [gestureWindow addPointX:x Y:y];
                });

                hintTime = -1;
            };
        } else
            step = 0;
    } else if (step == 3) {

        if (nFingers != 2 || inputState.cancelTrackpadRecognition) {
            step = 0;
            holdingLastFinger = !inputState.cancelTrackpadRecognition && distCounter == -1 &&
                nFingers == 1 && data[0].state == MTTouchStateTouching &&
                (data[0].identifier == contactIDs[0] || data[0].identifier == contactIDs[1]);
            if (holdingLastFinger) remainingID = data[0].identifier;
            inputState.strokePointerUntil = holdingLastFinger ? inputTime() + pointerTimeout : 0;
            @autoreleasepool {
                if (!inputState.cancelTrackpadRecognition && distCounter == -1) {
                    if (nFingers != 3) {
                        NSString *command = [trackpadStroke resultWithDeltaY:lpos[1] - firstY width:right - left height:top - bottom];
                        // Arm before clearing isTrackpadRecognizing. Quartz can deliver
                        // the last scroll deltas after the contact callback finishes.
                        inputState.lastStrokeScrollTime = inputTime();
                        dispatchCommandForGeneration(command, CHARRECOGNITION, generation);
                    }
                }
                inputState.cancelTrackpadRecognition = 0;
                updateTrackpadDrawing(generation, ^{
                    [gestureWindow clear];
                });
            };
            inputState.isTrackpadRecognizing = 0;

        } else {
            inputState.strokePointerUntil = inputTime() + pointerTimeout;
            if (hintTime > 0 && timestamp - hintTime >= hintWaitTime) {
                NSString *hint = [trackpadStroke resultWithDeltaY:lpos[1] - firstY width:right - left height:top - bottom];
                updateTrackpadDrawing(generation, ^{ [gestureWindow setHintText:hint]; });
                hintTime = -1;
            }

            x = (data[0].px + data[1].px) / 2;
            y = (data[0].py + data[1].py) / 2;

            if (y > top)
                top = y;
            if (y < bottom)
                bottom = y;
            if (x > right)
                right = x;
            if (x < left)
                left = x;
            if (lenSqr(lpos[0], lpos[1], x, y) > dst) {
                float deg = atan2(y - lpos[1], x - lpos[0]);
                if (![trackpadStroke advance:deg]) inputState.cancelTrackpadRecognition = 1;
                @autoreleasepool {
                    if (distCounter >= 0) {
                        distCounter++;
                        if (distCounter >= 5) {
                            if (lenSqr(fing[0][0], fing[0][1], data[0].px, data[0].py) > 0.003 && lenSqr(fing[1][0], fing[1][1], data[1].px, data[1].py) > 0.003
                               && fabs(lenSqr(fing[0][0], fing[0][1], fing[1][0], fing[1][1])-lenSqr(data[0].px, data[0].py, data[1].px, data[1].py)) < 0.13) {
                                updateTrackpadDrawing(generation, ^{
                                    [gestureWindow show];
                                });
                                distCounter = -1;
                            } else {
                                inputState.cancelTrackpadRecognition = 1;
                            }
                        }
                    }

                    lpos[0] = x;
                    lpos[1] = y;
                    updateTrackpadDrawing(generation, ^{
                        [gestureWindow addPointX:x Y:y];
                    });

                    hintTime = timestamp;
                    updateTrackpadDrawing(generation, ^{
                        [gestureWindow setHintText:nil];
                    });
                };
            }
        }
    } else if (step == 4) {
        if (timestamp - sttime > clickSpeed || nFingers < 2 || nFingers > 3)
            step = 0;
        else if (nFingers == 2) {
            step = 5;
            sttime = timestamp;
        }
    } else if (step == 5) {
        if (timestamp - sttime > clickSpeed || nFingers < 2 || nFingers > 3)
            step = 0;
        if (nFingers == 3) {
            step = 0;
        }
    }
}
