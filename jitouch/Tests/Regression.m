#import "Settings.h"
#import "GestureCatalog.h"
#import <assert.h>

static void testPreferences(void) {
    [Settings loadSettings];
    assert(enAll && enTPAll && enMMAll && [settings[@"ShowIcon"] boolValue]);
    assert(trackpadCommands.count && magicMouseCommands.count && recognitionCommands.count);
    assert([trackpadCommands isEqual:[Settings defaultCommandsForDevice:TRACKPAD]]);
    [Settings setKey:@"Sensitivity" with:@9];
    [Settings setKey:@"ClickSpeed" with:@0.15f];
    [Settings setKey:@"charRegIndexRingDistance" with:@0.51f];
    [Settings setKey:@"LogLevel" withInt:2];
    [Settings setKey:@"enAll" withInt:0];
    [Settings setKey:@"TrackpadCommands" with:@[]];
    [Settings loadSettings2:settings];
    assert(stvt == 9 && clickSpeed == 0.15f && charRegIndexRingDistance == 0.51f);
    assert(logLevel == 2 && !enAll && trackpadCommands.count == 0);

    CFPreferencesSetAppValue(CFSTR("ShowIcon"), NULL, appID);
    assert(CFPreferencesAppSynchronize(appID));
    [Settings loadSettings];
    assert([settings[@"ShowIcon"] boolValue] && !enAll && stvt == 9);
    assert(trackpadCommands && !trackpadCommands.count);
    puts("PASS preferences: first launch, edits, reload and partial defaults");
}

int main(void) {
    @autoreleasepool {
        assert([(NSString *)appID hasPrefix:@"com.jitouch.tests."]);
        testPreferences();
        CFPreferencesSetMultiple(NULL, (CFArrayRef)settings.allKeys, appID,
                                 kCFPreferencesCurrentUser, kCFPreferencesAnyHost);
        CFPreferencesAppSynchronize(appID);
    }
    return 0;
}
