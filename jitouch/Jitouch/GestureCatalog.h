//
//  GestureCatalog.h
//  Jitouch
//
//  Gesture and action names are stored in user preferences.

#import <Cocoa/Cocoa.h>

#import "GestureDevice.h"

@interface GestureCatalog : NSObject

// Gesture names for a device (TRACKPAD, MAGICMOUSE or CHARRECOGNITION).
+ (NSArray<NSString *> *)gesturesForDevice:(int)device;

// These gestures are handled directly by the engine, outside normal action dispatch.
+ (NSString *)fixedCommandForGesture:(NSString *)gesture device:(int)device;

// Builtin command names for a device, for use in a popup menu.
// The "---" entries represent separators.
+ (NSArray<NSString *> *)commandsForDevice:(int)device;

@end
