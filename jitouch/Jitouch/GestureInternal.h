#import "Gesture.h"
#import "Jitouch-Swift.h"
#import <math.h>
#import <unistd.h>
#import <os/lock.h>
#import <stdatomic.h>
#import <CoreFoundation/CoreFoundation.h>
#import <ApplicationServices/ApplicationServices.h>
#import <Foundation/Foundation.h>
#import <IOKit/IOKitLib.h>

#import "Settings.h"
#import "CursorWindow.h"
#import "CursorView.h"
#import "KeyUtility.h"

#import "GestureDevice.h"

#import "Multitouch.h"

#define px normalized.pos.x
#define py normalized.pos.y
#define HS(a)  ((a * 7907 + 7883) % 4493)
static inline void CFSafeRelease(CFTypeRef value) { if (value) CFRelease(value); }

#define MIDDLEBUTTONDOWN 1
#define LEFTBUTTONDOWN 2
#define RIGHTBUTTONDOWN 3
#define COMMANDANDLEFTBUTTONDOWN 4
//#define COMMANDDOWN 5
#define IGNOREMOUSE 6
#define IGNOREKEY 7

#ifndef DEBUG
#define DEBUG FALSE
#endif

// Shared by the event tap and contact streams. Private recognition state
// stays in the corresponding input module.
typedef struct {
    // Zero means inactive. A new thumb contact gets a new session number.
    _Atomic(unsigned) quickTabSwitching;
    _Atomic(BOOL) tabSelectionPending;
    _Atomic(int) middleClickFlag, magicMouseThreeFingerFlag;
    _Atomic(int) trackpadNFingers, trackpadClicked;
    _Atomic(int) autoScrollFlag;
    _Atomic(int) moveResizeFlag, shouldExitMoveResize;

    // distance between two fingers to suppress left click in next/prev tab gesture
    _Atomic(float) twoFingersDistance;
    _Atomic(BOOL) trackpadHasTwoFingers;
    // The event tap can cancel a pending one-finger tap without taking the contact lock.
    _Atomic(unsigned) oneFixTapGeneration;
    _Atomic(double) lastTwoFingerTime;
    _Atomic(double) lastThreeFingerTime;
    _Atomic(double) lastStrokeScrollTime;
    _Atomic(double) strokePointerUntil;
    _Atomic(int) trigger;

    _Atomic(int) disableHorizontalScroll;
    _Atomic(int) simulating, simulatingByDevice;
    _Atomic(int) isTrackpadRecognizing, isMouseRecognizing;
    _Atomic(int) cancelTrackpadRecognition;
    _Atomic(unsigned) gestureGeneration;
} JTInputState;

extern JTInputState inputState;
extern CursorWindow *cursorWindow;

static inline double lenSqr(double x1, double y1, double x2, double y2) {
    return (x1 - x2) * (x1 - x2) + (y1 - y2) * (y1 - y2);
}

static inline double lenSqrF(const Finger *data, int a, int b) {
    return lenSqr(data[a].px, data[a].py, data[b].px, data[b].py);
}

static inline double inputTime(void) {
    return clock_gettime_nsec_np(CLOCK_UPTIME_RAW) * 1e-9;
}

// GestureCommands
BOOL isOwnProcessElement(CFTypeRef ref);
void mouseClick(int a, CGFloat x, CGFloat y);
void getMousePosition(CGFloat *x, CGFloat *y);
BOOL getWindowPos(CFTypeRef window, CGFloat *x, CGFloat *y);
BOOL getWindowSize(CFTypeRef window, CGFloat *w, CGFloat *h);
int setWindowSize(CFTypeRef window, CGFloat w, CGFloat h);
void setWindowPos2(CFTypeRef window, CGFloat x, CGFloat y, CGFloat baseX, CGFloat baseY, CGFloat appX, CGFloat appY);
int setWindowSize2(CFTypeRef window, CGFloat x, CGFloat y, CGFloat baseX, CGFloat baseY);
NSRunningApplication *applicationForElement(AXUIElementRef element);
NSString *nameOfAxui(AXUIElementRef element);
CFTypeRef activateWindowAtPosition(CGFloat x, CGFloat y) CF_RETURNS_RETAINED;
BOOL tabSelectionActive(unsigned session);
CFTypeRef axuiUnderMouse(void) CF_RETURNS_RETAINED;
BOOL isMouseOnEmptySpace(void);
NSString* commandForGesture(NSString *gesture, int device);
dispatch_queue_t commandQueue(void);
void dispatchCommandForGeneration(NSString *gesture, int device, unsigned generation);
void dispatchCommand(NSString *gesture, int device);
BOOL confirmAppleScript(NSString *path);
void setCursorWindowAtMouse(void);
void requestTabSelection(void);
void initializeCommands(void);
void releaseCommands(void);

// TrackpadGestures
int trackpadCallback(MTDeviceRef device, Finger *data, int nFingers, double timestamp, int frame);
void turnOffTrackpad(void);

// MouseGestures
int magicMouseCallback(MTDeviceRef device, Finger *data, int nFingers, double timestamp, int frame);
void turnOffMagicMouse(void);

// StrokeInput
void initializeStrokeInput(void);
void releaseStrokeInput(void);
void cancelMouseStroke(void);
void turnOffCharacters(void);
void trackpadRecognizerTwo(const Finger *data, int nFingers, double timestamp);
void trackpadRecognizerOne(const Finger *data, int nFingers, double timestamp);
int mouseRecognizer(float x, float y, int step);
void updateTrackpadDrawing(unsigned generation, dispatch_block_t update);
