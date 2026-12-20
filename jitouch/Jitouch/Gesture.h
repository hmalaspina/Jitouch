//
//  Gesture.h
//  Jitouch
//
//  Copyright 2021 Supasorn Suwajanakorn and Sukolsak Sakshuwong. All rights reserved.
//

#import <Cocoa/Cocoa.h>

@interface Gesture : NSObject

- (id)init;

- (void)reload;
- (void)retryEventTapIfNeeded;

@end

void turnOffGestures(void);

// Snapshot shared with the preferences panel. Only complete taps count.
enum { JTFingerSpacingTaps = 10 };
typedef struct {
    int count;
    float widestMiddle;
    float narrowestRing;
} JTFingerSpacingProgress;

void JTBeginFingerSpacingCalibration(void);
JTFingerSpacingProgress JTFingerSpacingSnapshot(void);
void JTEndFingerSpacingCalibration(void);
