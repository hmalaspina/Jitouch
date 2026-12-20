//
//  GestureCatalog.m
//  Jitouch
//
//  Shared catalog of gestures and commands per device (Phase B, C1).
//  Lists copied verbatim from the prefpane (see GestureCatalog.h).
//

#import "GestureCatalog.h"

@implementation GestureCatalog

+ (NSString *)fixedCommandForGesture:(NSString *)gesture device:(int)device {
    if ((device == TRACKPAD && [gesture isEqual:@"One-Fix One-Slide"]) ||
        (device == MAGICMOUSE && [gesture isEqual:@"V-Shape"]))
        return @"Move / Resize";
    if (device == TRACKPAD && ([gesture isEqual:@"Left-Side Scroll"] || [gesture isEqual:@"Right-Side Scroll"]))
        return @"Auto Scroll";
    return nil;
}

+ (NSArray<NSString *> *)gesturesForDevice:(int)device {
    switch (device) {
        case TRACKPAD:
            // prefpane/TrackpadTab.m allGestures (commented-out entries excluded)
            return [NSArray arrayWithObjects:
                    @"One-Fix Left-Tap",
                    @"One-Fix Right-Tap",
                    @"One-Fix One-Slide",
                    @"One-Fix Two-Slide-Up",
                    @"One-Fix Two-Slide-Down",
                    @"One-Fix-Press Two-Slide-Up",
                    @"One-Fix-Press Two-Slide-Down",
                    @"Two-Fix Index-Double-Tap",
                    @"Two-Fix Middle-Double-Tap",
                    @"Two-Fix Ring-Double-Tap",
                    @"Two-Fix One-Slide-Up",
                    @"Two-Fix One-Slide-Down",
                    @"Two-Fix One-Slide-Left",
                    @"Two-Fix One-Slide-Right",
                    @"Three-Finger Tap",
                    @"Three-Finger Click",
                    @"Three-Finger Pinch-In",
                    @"Three-Finger Pinch-Out",
                    @"Three-Swipe-Up",
                    @"Three-Swipe-Down",
                    @"Three-Swipe-Left",
                    @"Three-Swipe-Right",
                    @"Four-Finger Tap",
                    @"Four-Finger Click",
                    @"Four-Swipe-Up",
                    @"Four-Swipe-Down",
                    @"Four-Swipe-Left",
                    @"Four-Swipe-Right",
                    @"Pinky-To-Index",
                    @"Index-To-Pinky",
                    @"Left-Side Scroll",
                    @"Right-Side Scroll",
                    @"All Unassigned Gestures",
                    nil];

        case MAGICMOUSE:
            // prefpane/MagicMouseTab.m allGestures
            return [NSArray arrayWithObjects:
                    @"Middle-Fix Index-Near-Tap",
                    @"Middle-Fix Index-Far-Tap",
                    @"Index-Fix Middle-Near-Tap",
                    @"Index-Fix Middle-Far-Tap",
                    @"Middle-Fix Index-Slide-Out",
                    @"Middle-Fix Index-Slide-In",
                    @"Index-Fix Middle-Slide-Out",
                    @"Index-Fix Middle-Slide-In",
                    @"Three-Swipe-Left",
                    @"Three-Swipe-Right",
                    @"Three-Swipe-Up",
                    @"Three-Swipe-Down",
                    @"Three-Finger Click",
                    @"V-Shape",
                    @"Middle Click",
                    @"Two-Fix One-Slide-Up",
                    @"Two-Fix One-Slide-Down",
                    @"Two-Fix One-Slide-Left",
                    @"Two-Fix One-Slide-Right",
                    @"Thumb",
                    @"All Unassigned Gestures",
                    nil];

        case CHARRECOGNITION:
            // prefpane/RecognitionTab.m allGestures
            return [NSArray arrayWithObjects:
                    @"A", @"B", @"C", @"D", @"E", @"F", @"G", @"H", @"J", @"K", @"L", @"M", @"N", @"O", @"P", @"Q", @"R", @"S", @"T", @"U", @"V", @"W", @"X", @"Y", @"Z",
                    @"Up", @"Down",
                    @"Left", @"Right",
                    @"Left-Right", @"Right-Left",
                    @"Up-Left", @"Up-Right",
                    @"Left-Up", @"Right-Up",
                    @"/ Up", @"/ Down",
                    @"\\ Up", @"\\ Down",
                    @"All Unassigned Gestures",
                    nil];
    }
    return [NSArray array];
}

+ (NSArray<NSString *> *)commandsForDevice:(int)device {
    switch (device) {
        case TRACKPAD:
            // prefpane/TrackpadTab.m builtinCommands (base list, before per-app filtering)
            return [NSArray arrayWithObjects:
                    @"Previous Tab",
                    @"Next Tab",
                    @"Open Link in New Tab",
                    @"Close / Close Tab",
                    @"Open Recently Closed Tab",
                    @"Select Tab Above Cursor",
                    @"Refresh",
                    @"Quit",
                    @"Hide",
                    @"---",
                    @"Full Screen",
                    @"Minimize",
                    @"Zoom",
                    @"Maximize",
                    @"Maximize Left",
                    @"Maximize Right",
                    @"Un-Maximize",
                    @"---",
                    @"Show Desktop",
                    @"Dashboard",
                    @"Mission Control",
                    @"Launchpad",
                    @"Application Windows",
                    @"Application Switcher",
                    @"---",
                    @"Scroll to Top",
                    @"Scroll to Bottom",
                    @"---",
                    @"Left Click",
                    @"Middle Click",
                    @"Right Click",
                    @"---",
                    @"Play / Pause",
                    @"Next",
                    @"Previous",
                    @"Volume Up",
                    @"Volume Down",
                    @"---",
                    @"Launch Browser",
                    @"Launch Finder",
                    @"Open File...",
                    @"Open Website...",
                    nil];

        case MAGICMOUSE:
            // prefpane/MagicMouseTab.m builtinCommands (base list, before per-app filtering)
            return [NSArray arrayWithObjects:
                    @"Previous Tab",
                    @"Next Tab",
                    @"Open Link in New Tab",
                    @"Close / Close Tab",
                    @"Open Recently Closed Tab",
                    @"Select Tab Above Cursor",
                    @"Quick Tab Switching",
                    @"Refresh",
                    @"Quit",
                    @"Hide",
                    @"---",
                    @"Full Screen",
                    @"Minimize",
                    @"Zoom",
                    @"Maximize",
                    @"Maximize Left",
                    @"Maximize Right",
                    @"Un-Maximize",
                    @"---",
                    @"Show Desktop",
                    @"Dashboard",
                    @"Mission Control",
                    @"Launchpad",
                    @"Application Windows",
                    @"Application Switcher",
                    @"---",
                    @"Scroll to Top",
                    @"Scroll to Bottom",
                    @"---",
                    @"Left Click",
                    @"Middle Click",
                    @"Right Click",
                    @"---",
                    @"Play / Pause",
                    @"Next",
                    @"Previous",
                    @"Volume Up",
                    @"Volume Down",
                    @"---",
                    @"Launch Browser",
                    @"Launch Finder",
                    @"Open File...",
                    @"Open Website...",
                    nil];

        case CHARRECOGNITION:
            // prefpane/RecognitionTab.m builtinCommands (base list)
            return [NSArray arrayWithObjects:
                    @"New Tab",
                    @"Close / Close Tab",
                    @"Open Recently Closed Tab",
                    @"Refresh",
                    @"Quit",
                    @"Hide",
                    @"---",
                    @"Full Screen",
                    @"Minimize",
                    @"Zoom",
                    @"Maximize",
                    @"Maximize Left",
                    @"Maximize Right",
                    @"Un-Maximize",
                    @"---",
                    @"Show Desktop",
                    @"Dashboard",
                    @"Mission Control",
                    @"Launchpad",
                    @"Application Windows",
                    @"Application Switcher",
                    @"---",
                    @"New",
                    @"Open",
                    @"Save",
                    @"Copy",
                    @"Paste",
                    @"---",
                    @"Play / Pause",
                    @"Next",
                    @"Previous",
                    @"Volume Up",
                    @"Volume Down",
                    @"---",
                    @"Launch Browser",
                    @"Launch Finder",
                    @"Open File...",
                    @"Open Website...",
                    nil];
    }
    return [NSArray array];
}

@end
