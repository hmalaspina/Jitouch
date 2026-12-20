//
//  GestureCatalog.h
//  Jitouch
//
//  Gesture and action names are stored in user preferences.

#import <Cocoa/Cocoa.h>

// Device identifiers — same values as Gesture.m:25-27.
// (Defined here because Gesture.m keeps them private to its translation unit.)
#define TRACKPAD 0
#define MAGICMOUSE 1
#define CHARRECOGNITION 2

@interface GestureCatalog : NSObject

// Gesture names for a device (TRACKPAD, MAGICMOUSE or CHARRECOGNITION).
+ (NSArray<NSString *> *)gesturesForDevice:(int)device;

// These gestures are handled directly by the engine, outside normal action dispatch.
+ (NSString *)fixedCommandForGesture:(NSString *)gesture device:(int)device;

// Builtin command names for a device, for use in a popup menu.
// The "---" entries represent separators.
+ (NSArray<NSString *> *)commandsForDevice:(int)device;

@end
