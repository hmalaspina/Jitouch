//
//  Settings.m
//  Jitouch
//
//  Copyright 2021 Supasorn Suwajanakorn and Sukolsak Sakshuwong. All rights reserved.
//

#import "Settings.h"
#import "GestureCatalog.h" // TRACKPAD / MAGICMOUSE / CHARRECOGNITION device constants
#import <CoreFoundation/CFPreferences.h>
#import <CoreFoundation/CoreFoundation.h>

#define kGesture @"Gesture"
#define kCommand @"Command"
#define kIsAction @"IsAction"
#define ModifierFlags @"ModifierFlags"
#define kKeyCode @"KeyCode"
#define kEnable @"Enable"

#define ADD_GESTURE(a, gesture, command) [a addObject:[NSDictionary dictionaryWithObjectsAndKeys:gesture, @"Gesture", command, @"Command", @YES, @"IsAction", @0, @"ModifierFlags", @0, @"KeyCode", [NSNumber numberWithInt:NSControlStateValueOn], @"Enable", nil]];

NSString * const JTSettingsSaveFailed = @"JTSettingsSaveFailed";
NSMutableDictionary *settings;
static NSArray *commandMaps;

//General
_Atomic(float) clickSpeed;
_Atomic(float) stvt;
_Atomic(int) enAll;
_Atomic(int) logLevel;

//Trackpad
_Atomic(int) enTPAll;
_Atomic(int) enHanded;

//Magic Mouse
_Atomic(int) enMMAll;
_Atomic(int) enMMHanded;

//Character Recognition
_Atomic(int) enCharRegTP;
_Atomic(int) enCharRegMM;
_Atomic(float) charRegIndexRingDistance;
_Atomic(int) charRegMouseButton;
_Atomic(int) enOneDrawing, enTwoDrawing;

NSMutableArray *trackpadCommands;
NSMutableArray *magicMouseCommands;
NSMutableArray *recognitionCommands;

@implementation Settings

// Keep related changes together. A failed sync can still leave pending
// writes in CFPreferences, so restore the previous domain values as well.
+ (BOOL)synchronizePreferences {
    return CFPreferencesAppSynchronize(appID);
}

+ (BOOL)writeValues:(NSDictionary *)values {
    NSArray *keys = values.allKeys;
    NSDictionary *old = (NSDictionary *)CFPreferencesCopyMultiple((CFArrayRef)keys, appID,
        kCFPreferencesCurrentUser, kCFPreferencesAnyHost);
    CFPreferencesSetMultiple((CFDictionaryRef)values, NULL, appID,
                             kCFPreferencesCurrentUser, kCFPreferencesAnyHost);
    BOOL saved = [self synchronizePreferences];
    if (!saved) {
        NSMutableArray *missing = [NSMutableArray arrayWithArray:keys];
        [missing removeObjectsInArray:old.allKeys ?: @[]];
        CFPreferencesSetMultiple((CFDictionaryRef)old, (CFArrayRef)missing, appID,
                                 kCFPreferencesCurrentUser, kCFPreferencesAnyHost);
        NSLog(@"Failed to save Jitouch preferences");
        [NSNotificationCenter.defaultCenter postNotificationName:JTSettingsSaveFailed object:nil];
    }
    [old release];
    return saved;
}

+ (BOOL)setValues:(NSDictionary *)values {
    if (![self writeValues:values]) return NO;
    [settings addEntriesFromDictionary:values];
    return YES;
}

+ (BOOL)setKey:(NSString *)key withInt:(int)value {
    return [self setKey:key with:@(value)];
}

+ (BOOL)setKey:(NSString *)key with:(id)value {
    return [self setValues:@{key:value}];
}

+ (BOOL)isAppleScript:(NSString *)path {
    NSString *extension = path.pathExtension.lowercaseString;
    return [extension isEqual:@"scpt"] || [extension isEqual:@"scptd"];
}

+ (NSURL *)websiteURL:(NSString *)address {
    if (![address isKindOfClass:NSString.class]) return nil;
    NSURL *url = [NSURL URLWithString:address];
    if (!url.host.length || url.user || url.password || url.port.integerValue > 65535 ||
        (![url.scheme.lowercaseString isEqual:@"https"] && ![url.scheme.lowercaseString isEqual:@"http"])) return nil;
    return url;
}

// Returns the default commands tree for a device (TRACKPAD, MAGICMOUSE or
// CHARRECOGNITION — constants from GestureCatalog.h): a single
// "All Applications" rule (empty Path) holding the device's default
// gesture->command mappings, built with the ADD_GESTURE macro above (the
// lists live ONLY here, the *Default wrappers below reuse them). Autoreleased
// with immutable containers — callers needing a mutable tree round-trip it
// through plist serialization (see PrefsWindowController mutableCommandTreeCopy:).
// Returns nil for an unknown device.
+ (NSArray *)defaultCommandsForDevice:(int)device {
    NSMutableArray *gestures1 = [[[NSMutableArray alloc] init] autorelease];
    switch (device) {
        case TRACKPAD:
            ADD_GESTURE(gestures1, @"One-Fix Left-Tap", @"Previous Tab");
            ADD_GESTURE(gestures1, @"One-Fix Right-Tap", @"Next Tab");
            ADD_GESTURE(gestures1, @"One-Fix One-Slide", @"Move / Resize");
            ADD_GESTURE(gestures1, @"One-Fix Two-Slide-Down", @"Close / Close Tab");
            ADD_GESTURE(gestures1, @"One-Fix-Press Two-Slide-Down", @"Quit");
            ADD_GESTURE(gestures1, @"Two-Fix Index-Double-Tap", @"Refresh");
            ADD_GESTURE(gestures1, @"Three-Finger Tap", @"Middle Click");
            ADD_GESTURE(gestures1, @"Pinky-To-Index", @"Zoom");
            ADD_GESTURE(gestures1, @"Index-To-Pinky", @"Minimize");
            //ADD_GESTURE(gestures1, @"Left-Side Scroll", @"Auto Scroll");
            break;
        case MAGICMOUSE:
            ADD_GESTURE(gestures1, @"Middle-Fix Index-Near-Tap", @"Next Tab");
            ADD_GESTURE(gestures1, @"Middle-Fix Index-Far-Tap", @"Previous Tab");
            ADD_GESTURE(gestures1, @"Middle-Fix Index-Slide-Out", @"Close / Close Tab");
            ADD_GESTURE(gestures1, @"Middle-Fix Index-Slide-In", @"Refresh");
            ADD_GESTURE(gestures1, @"Three-Swipe-Up", @"Show Desktop");
            ADD_GESTURE(gestures1, @"Three-Swipe-Down", @"Mission Control");
            ADD_GESTURE(gestures1, @"V-Shape", @"Move / Resize");
            ADD_GESTURE(gestures1, @"Middle Click", @"Middle Click");
            break;
        case CHARRECOGNITION:
            ADD_GESTURE(gestures1, @"B", @"Launch Browser");
            ADD_GESTURE(gestures1, @"F", @"Launch Finder");
            ADD_GESTURE(gestures1, @"N", @"New");
            ADD_GESTURE(gestures1, @"O", @"Open");
            ADD_GESTURE(gestures1, @"S", @"Save");
            ADD_GESTURE(gestures1, @"T", @"New Tab");
            ADD_GESTURE(gestures1, @"Up", @"Copy");
            ADD_GESTURE(gestures1, @"Down", @"Paste");

            ADD_GESTURE(gestures1, @"/ Up", @"Maximize");
            ADD_GESTURE(gestures1, @"Left", @"Maximize Left");
            ADD_GESTURE(gestures1, @"Right", @"Maximize Right");
            ADD_GESTURE(gestures1, @"/ Down", @"Un-Maximize");
            break;
        default:
            return nil; // gestures1 is autoreleased: the pool cleans it up
    }
    NSDictionary *app1 = [NSDictionary dictionaryWithObjectsAndKeys:
                          @"All Applications", @"Application",
                          @"", @"Path",
                          gestures1, @"Gestures",
                          nil];
    return [NSArray arrayWithObject:app1];
}

// Seed only absent keys. An empty commands array or a disabled switch is a
// user choice, including when migrating from the old preference pane.
+ (NSDictionary *)defaults {
    return @{
        @"enAll": @1, @"ClickSpeed": @0.25f, @"Sensitivity": @4.6666f,
        @"ShowIcon": @1, @"Revision": @(kCurrentRevision), @"LogLevel": @0,
        @"enTPAll": @1, @"Handed": @0, @"enMMAll": @1, @"MMHanded": @0,
        @"enCharRegTP": @0, @"enCharRegMM": @0, @"charRegMouseButton": @0,
        @"charRegIndexRingDistance": @0.33f, @"enOneDrawing": @0, @"enTwoDrawing": @1,
        @"TrackpadCommands": [self defaultCommandsForDevice:TRACKPAD],
        @"MagicMouseCommands": [self defaultCommandsForDevice:MAGICMOUSE],
        @"RecognitionCommands": [self defaultCommandsForDevice:CHARRECOGNITION]
    };
}

+ (void)applyScalarSettings {
    //General
    enAll = [[settings objectForKey:@"enAll"] intValue];
    clickSpeed = [[settings objectForKey:@"ClickSpeed"] floatValue];
    stvt = [[settings objectForKey:@"Sensitivity"] floatValue];
    logLevel = [[settings objectForKey:@"LogLevel"] intValue];

    //Trackpad
    enTPAll = [[settings objectForKey:@"enTPAll"] intValue];
    enHanded = [[settings objectForKey:@"Handed"] intValue];

    //Magic Mouse
    enMMAll = [[settings objectForKey:@"enMMAll"] intValue];
    enMMHanded = [[settings objectForKey:@"MMHanded"] intValue];

    //Recognition
    enCharRegTP = [[settings objectForKey:@"enCharRegTP"] intValue];
    enCharRegMM = [[settings objectForKey:@"enCharRegMM"] intValue];
    enOneDrawing = [[settings objectForKey:@"enOneDrawing"] intValue];
    enTwoDrawing = [[settings objectForKey:@"enTwoDrawing"] intValue];

    if (![settings objectForKey:@"charRegIndexRingDistance"])
        charRegIndexRingDistance = 0.3;
    else
        charRegIndexRingDistance = [[settings objectForKey:@"charRegIndexRingDistance"] floatValue];

    if (![settings objectForKey:@"charRegMouseButton"])
        charRegMouseButton = 0;
    else
        charRegMouseButton = [[settings objectForKey:@"charRegMouseButton"] intValue];
}

+ (void)loadSettings2:(NSDictionary*)newSettings {
    if (!newSettings)
        return;

    if (settings != newSettings) {
        [settings release];
        settings = [[NSMutableDictionary alloc] initWithDictionary:newSettings];
    }

    [self applyScalarSettings];
    trackpadCommands = [settings objectForKey:@"TrackpadCommands"];
    magicMouseCommands = [settings objectForKey:@"MagicMouseCommands"];
    recognitionCommands = [settings objectForKey:@"RecognitionCommands"];


    // Build off-lock. Published maps are never mutated, even during an edit.
    NSArray *next = [[NSArray alloc] initWithObjects:
        [self commandMap:trackpadCommands], [self commandMap:magicMouseCommands],
        [self commandMap:recognitionCommands], nil];
    NSArray *previous;
    @synchronized ([Settings class]) {
        previous = commandMaps;
        commandMaps = next;
    }
    [previous release];
}

+ (NSDictionary *)commandMap:(NSArray *)commands {
    NSMutableDictionary *map = [NSMutableDictionary dictionary];
    NSMutableSet *overrides = [NSMutableSet set];
    for (NSDictionary *app in commands) {
        NSString *name = app[@"Application"];
        if ([name isEqualToString:@"Chrome"]) name = @"Google Chrome";
        if ([name isEqualToString:@"Word"]) name = @"Microsoft Word";
        NSMutableDictionary *gestures = [NSMutableDictionary dictionary];
        for (NSDictionary *entry in app[@"Gestures"])
            gestures[entry[@"Gesture"]] = [[entry copy] autorelease];
        map[name] = gestures;
        // A disabled per-app mapping also overrides the global click filter.
        if (![name isEqual:@"All Applications"]) [overrides addObjectsFromArray:gestures.allKeys];
    }
    return @{@"applications":map, @"overrides":overrides};
}

+ (NSString *)globalCommandForGesture:(NSString *)gesture device:(int)device
                     needsApplication:(BOOL *)needsApplication {
    *needsApplication = NO;
    if (!gesture || device < TRACKPAD || device > CHARRECOGNITION) return nil;
    @synchronized ([Settings class]) {
        NSDictionary *snapshot = commandMaps[device];
        *needsApplication = [snapshot[@"overrides"] containsObject:gesture];
        if (*needsApplication) return nil;
        NSDictionary *entry = snapshot[@"applications"][@"All Applications"][gesture];
        if (![entry[@"Enable"] boolValue]) return nil;
        return [[entry[@"Command"] retain] autorelease];
    }
}

+ (NSDictionary *)mappingForDevice:(int)device application:(NSString *)app
                          gesture:(NSString *)gesture includeUnassigned:(BOOL)includeUnassigned {
    if (!gesture || device < TRACKPAD || device > CHARRECOGNITION) return nil;
    @synchronized ([Settings class]) {
        NSDictionary *map = commandMaps[device][@"applications"];
        NSDictionary *specific = app ? map[app] : nil;
        NSDictionary *entry = specific[gesture];
        // Preserve the click filter's explicit disabled override. Dispatched
        // actions also consult the per-application catch-all before falling back.
        if (includeUnassigned && ![entry[@"Enable"] boolValue])
            entry = specific[@"All Unassigned Gestures"];
        if (!entry || (includeUnassigned && ![entry[@"Enable"] boolValue]))
            entry = map[@"All Applications"][gesture];
        if (![entry[@"Enable"] boolValue]) return nil;
        return [[entry retain] autorelease];
    }
}

static BOOL integerInRange(id value, double minimum, double maximum) {
    if (![value isKindOfClass:NSNumber.class]) return NO;
    double number = [value doubleValue];
    return number >= minimum && number <= maximum && number == trunc(number);
}

static BOOL validMapping(id entry) {
    if (![entry isKindOfClass:NSDictionary.class]) return NO;
    for (NSString *key in @[@"Gesture", @"Command"])
        if (![entry[key] isKindOfClass:NSString.class] || ![entry[key] length]) return NO;
    if (!integerInRange(entry[@"Enable"], 0, 1) || !integerInRange(entry[@"IsAction"], 0, 1)) return NO;
    if ((![entry[@"IsAction"] boolValue] || entry[@"KeyCode"]) &&
        !integerInRange(entry[@"KeyCode"], 0, USHRT_MAX)) return NO;
    if (entry[@"ModifierFlags"] && !integerInRange(entry[@"ModifierFlags"], 0, UINT_MAX)) return NO;
    id path = entry[@"OpenFilePath"];
    if (path && (![path isKindOfClass:NSString.class] || ![path isAbsolutePath])) return NO;
    return !entry[@"OpenURL"] || (!path && [Settings websiteURL:entry[@"OpenURL"]]);
}

+ (NSArray *)validatedCommands:(id)commands {
    if (![commands isKindOfClass:NSArray.class]) return @[];
    NSMutableArray *result = [NSMutableArray array];
    for (NSDictionary *app in commands) {
        if (![app isKindOfClass:NSDictionary.class] ||
            ![app[@"Application"] isKindOfClass:NSString.class] || ![app[@"Application"] length] ||
            (app[@"Path"] && ![app[@"Path"] isKindOfClass:NSString.class]) ||
            ![app[@"Gestures"] isKindOfClass:NSArray.class]) continue;
        NSMutableArray *entries = [NSMutableArray array];
        for (NSDictionary *entry in app[@"Gestures"])
            if (validMapping(entry)) [entries addObject:entry];
        NSMutableDictionary *copy = [[app mutableCopy] autorelease];
        copy[@"Gestures"] = entries;
        [result addObject:copy];
    }
    return result;
}

+ (void)loadSettings {
    NSDictionary *saved = (NSDictionary *)CFPreferencesCopyMultiple(NULL, appID,
        kCFPreferencesCurrentUser, kCFPreferencesAnyHost);
    NSDictionary *defaults = [self defaults];
    NSMutableDictionary *values = [defaults mutableCopy];
    [values removeObjectsForKeys:saved.allKeys ?: @[]];
    if (values.count) [self writeValues:values];
    if (saved) [values addEntriesFromDictionary:saved];

    // Repair only the runtime copy. Preserve the original plist for recovery.
    for (NSString *key in defaults) {
        id value = values[key];
        if ([defaults[key] isKindOfClass:NSArray.class]) {
            values[key] = [self validatedCommands:value];
        } else if ([key isEqual:@"Revision"]) {
            if (!integerInRange(value, 0, INT_MAX)) values[key] = defaults[key];
        } else if ([key isEqual:@"LogLevel"]) {
            if (!integerInRange(value, LOG_LEVEL_ERROR, LOG_LEVEL_TRACE)) values[key] = defaults[key];
        } else if ([key isEqual:@"ClickSpeed"] || [key isEqual:@"Sensitivity"] ||
                   [key isEqual:@"charRegIndexRingDistance"]) {
            float number = [value isKindOfClass:NSNumber.class] ? [value floatValue] : NAN;
            BOOL valid = [key isEqual:@"ClickSpeed"] ? (number >= 0.099999f && number <= 0.4f) :
                         [key isEqual:@"Sensitivity"] ? (number >= 4 && number <= 10) :
                         (number >= 0.05f && number <= 0.6f);
            if (!valid) values[key] = defaults[key];
        } else if (!integerInRange(value, 0, 1)) {
            values[key] = @0;
        }
    }
    if (![values[@"LastTab"] isKindOfClass:NSString.class]) [values removeObjectForKey:@"LastTab"];
    [self loadSettings2:values];
    [values release];
    [saved release];
}

@end
