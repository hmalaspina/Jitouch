//
//  GestureCatalog.h
//  Jitouch
//
//  Shared catalog of gestures and commands per device (Phase B, C1).
//  Strings and order are copied verbatim from the prefpane tabs:
//    - gestures:  allGestures     (TrackpadTab.m ~49-84, MagicMouseTab.m ~50-72, RecognitionTab.m ~50-64)
//    - commands:  builtinCommands (TrackpadTab.m ~402-445, MagicMouseTab.m ~362-406, RecognitionTab.m ~352-392)
//

#import <Cocoa/Cocoa.h>

// Device identifiers — same values as Gesture.m:25-27.
// (Defined here because Gesture.m keeps them private to its translation unit.)
#define TRACKPAD 0
#define MAGICMOUSE 1
#define CHARRECOGNITION 2

@interface GestureCatalog : NSObject

// Gesture names for a device (TRACKPAD, MAGICMOUSE or CHARRECOGNITION).
// Matches the prefpane's allGestures arrays exactly, same order.
+ (NSArray<NSString *> *)gesturesForDevice:(int)device;

// These gestures are handled directly by the engine, outside normal action dispatch.
+ (NSString *)fixedCommandForGesture:(NSString *)gesture device:(int)device;

// Builtin command names for a device, for use in a popup menu.
// Matches the prefpane's builtinCommands arrays exactly, same order,
// including "---" separators. Dynamic entries added by the prefpane
// (open file / open URL, per-app filtering) are not part of this base list.
+ (NSArray<NSString *> *)commandsForDevice:(int)device;

@end
