//
//  Settings.h
//  Jitouch
//
//  Copyright 2021 Supasorn Suwajanakorn and Sukolsak Sakshuwong. All rights reserved.
//

#import <Cocoa/Cocoa.h>

#ifndef JITOUCH_PREFERENCES_DOMAIN
#define JITOUCH_PREFERENCES_DOMAIN "com.jitouch.Jitouch"
#endif
#define appID CFSTR(JITOUCH_PREFERENCES_DOMAIN)

extern NSMutableDictionary *settings;

//General
extern _Atomic(float) clickSpeed;
extern _Atomic(float) stvt;
extern _Atomic(int) enAll;
extern _Atomic(int) logLevel;
typedef enum log_level_t : int {
    LOG_LEVEL_ERROR = -1,
    LOG_LEVEL_DEFAULT = 0,
    LOG_LEVEL_INFO = 1,
    LOG_LEVEL_DEBUG = 2,
    LOG_LEVEL_TRACE = 3,
} log_level_t;

//Trackpad
extern _Atomic(int) enTPAll;
extern _Atomic(int) enHanded;

//Magic Mouse
extern _Atomic(int) enMMAll;
extern _Atomic(int) enMMHanded;

//Character Recognition
extern _Atomic(int) enCharRegTP;
extern _Atomic(int) enCharRegMM;
extern _Atomic(float) charRegIndexRingDistance;
extern _Atomic(int) charRegMouseButton;
extern _Atomic(int) enOneDrawing, enTwoDrawing;

extern NSMutableArray *trackpadCommands;
extern NSMutableArray *magicMouseCommands;
extern NSMutableArray *recognitionCommands;

extern NSString * const JTSettingsSaveFailed;

@interface Settings : NSObject

// Callback threads may keep the returned mapping for their autorelease pool.
+ (NSDictionary *)mappingForDevice:(int)device application:(NSString *)app
                          gesture:(NSString *)gesture includeUnassigned:(BOOL)includeUnassigned;
// Exact click filters can skip application discovery unless there is an override.
+ (NSString *)globalCommandForGesture:(NSString *)gesture device:(int)device
                     needsApplication:(BOOL *)needsApplication;
+ (void)loadSettings NS_SWIFT_NAME(loadPreferences());
+ (BOOL)gesturesEnabled;
+ (BOOL)showsIcon;
+ (BOOL)toggleGestures;
+ (void)applyScalarSettings;
+ (BOOL)setValues:(NSDictionary *)values;
+ (BOOL)isAppleScript:(NSString *)path;
+ (NSURL *)websiteURL:(NSString *)address;

+ (BOOL)setKey:(NSString*)aKey withInt:(int)aValue;

+ (BOOL)setKey:(NSString*)aKey with:(id)aValue;
+ (NSArray *)defaultCommandsForDevice:(int)device;
+ (void)publishSettings;

@end
