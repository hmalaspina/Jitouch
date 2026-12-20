//
//  Settings.m
//  Jitouch
//
//  Copyright 2021 Supasorn Suwajanakorn and Sukolsak Sakshuwong. All rights reserved.
//

#import "Settings.h"
#import "Jitouch-Swift.h"
#import "GestureDevice.h"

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

+ (BOOL)synchronizePreferences {
    return CFPreferencesAppSynchronize(appID);
}

+ (BOOL)writeValues:(NSDictionary *)values {
    BOOL saved = [JTPreferenceStore writeValues:values domain:(__bridge NSString *)appID synchronize:^BOOL{
        return [self synchronizePreferences];
    }];
    if (!saved) {
        NSLog(@"Failed to save Jitouch preferences");
        [NSNotificationCenter.defaultCenter postNotificationName:JTSettingsSaveFailed object:nil];
    }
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
    return path && [JTPreferenceStore isAppleScript:path];
}

+ (NSURL *)websiteURL:(NSString *)address {
    return [address isKindOfClass:NSString.class] ? [JTPreferenceStore websiteURL:address] : nil;
}

+ (NSArray *)defaultCommandsForDevice:(int)device {
    return [JTPreferenceStore defaultCommandsForDevice:device];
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

    charRegIndexRingDistance = [settings[@"charRegIndexRingDistance"] floatValue];
    charRegMouseButton = [settings[@"charRegMouseButton"] intValue];
}

+ (void)publishSettings {
    [self applyScalarSettings];
    trackpadCommands = [settings objectForKey:@"TrackpadCommands"];
    magicMouseCommands = [settings objectForKey:@"MagicMouseCommands"];
    recognitionCommands = [settings objectForKey:@"RecognitionCommands"];


    // Build off-lock. Published maps are never mutated, even during an edit.
    NSMutableArray *next = [[NSMutableArray alloc] initWithCapacity:3];
    for (NSArray *commands in @[trackpadCommands, magicMouseCommands, recognitionCommands]) {
        JTCommandResolver *resolver = [[JTCommandResolver alloc] initWithCommands:commands];
        [next addObject:resolver];
    }
    // Release the old map after dropping the lock.
    __attribute__((objc_precise_lifetime)) NSArray *previous;
    @synchronized ([Settings class]) {
        previous = commandMaps;
        commandMaps = next;
    }
    (void)previous;
}

+ (JTCommandResolver *)resolverForDevice:(int)device {
    if (device < TRACKPAD || device > CHARRECOGNITION) return nil;
    @synchronized ([Settings class]) {
        return commandMaps[device];
    }
}

+ (NSString *)globalCommandForGesture:(NSString *)gesture device:(int)device
                     needsApplication:(BOOL *)needsApplication {
    JTCommandResolver *resolver = [self resolverForDevice:device];
    *needsApplication = gesture && [resolver needsApplicationForGesture:gesture];
    if (!gesture || *needsApplication) return nil;
    return [resolver mappingForApplication:nil gesture:gesture includeUnassigned:NO][@"Command"];
}

+ (NSDictionary *)mappingForDevice:(int)device application:(NSString *)app
                          gesture:(NSString *)gesture includeUnassigned:(BOOL)includeUnassigned {
    if (!gesture) return nil;
    return [[self resolverForDevice:device] mappingForApplication:app gesture:gesture
                                             includeUnassigned:includeUnassigned];
}

+ (BOOL)gesturesEnabled { return enAll != 0; }
+ (BOOL)showsIcon { return [settings[@"ShowIcon"] boolValue]; }
+ (BOOL)toggleGestures {
    int next = !enAll;
    if (![self setKey:@"enAll" withInt:next]) return NO;
    enAll = next;
    return YES;
}

+ (void)loadSettings {
    NSDictionary *values = [JTPreferenceStore loadDomain:(__bridge NSString *)appID seed:^(NSDictionary *missing) {
        [self writeValues:missing];
    }];
    settings = [values mutableCopy];
    [self publishSettings];
}

@end
