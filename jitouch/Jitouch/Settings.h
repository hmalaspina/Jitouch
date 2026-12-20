//
//  Settings.h
//  Jitouch
//
//  Copyright 2021 Supasorn Suwajanakorn and Sukolsak Sakshuwong. All rights reserved.
//

#import <Cocoa/Cocoa.h>

#define kCurrentRevision 26
#define kAcceptableOldestRevision 13
#ifndef JITOUCH_PREFERENCES_DOMAIN
#define JITOUCH_PREFERENCES_DOMAIN "com.jitouch.Jitouch"
#endif
#define appID CFSTR(JITOUCH_PREFERENCES_DOMAIN)

extern NSMutableDictionary *settings;
extern NSMutableDictionary *trackpadMap;
extern NSMutableDictionary *magicMouseMap;
extern NSMutableDictionary *recognitionMap;

//General
extern float clickSpeed;
extern float stvt;
extern int enAll;
extern int logLevel;
typedef enum log_level_t : int {
    LOG_LEVEL_ERROR = -1,
    LOG_LEVEL_DEFAULT = 0,
    LOG_LEVEL_INFO = 1,
    LOG_LEVEL_DEBUG = 2,
    LOG_LEVEL_TRACE = 3,
} log_level_t;

//Trackpad
extern int enTPAll;
extern int enHanded;

//Magic Mouse
extern int enMMAll;
extern int enMMHanded;

//Character Recognition
extern int enCharRegTP;
extern int enCharRegMM;
extern float charRegIndexRingDistance;
extern int charRegMouseButton;
extern int enOneDrawing, enTwoDrawing;

extern NSMutableArray *trackpadCommands;
extern NSMutableArray *magicMouseCommands;
extern NSMutableArray *recognitionCommands;

extern BOOL hasloaded;

extern BOOL isPrefPane;


@interface Settings : NSObject

+ (void)loadSettings;

+ (void)noteSettingsUpdated2;
+ (void)setKey:(NSString*)aKey withInt:(int)aValue;

+ (void)setKey:(NSString*)aKey with:(id)aValue;
+ (NSArray *)defaultCommandsForDevice:(int)device;
+ (void)loadSettings:(id)sender;
+ (void)loadSettings2:(NSDictionary*)newSettings;

@end
