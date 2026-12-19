//
//  PrefsWindowController.h
//  Jitouch
//
//  In-app preferences window (Phase A).
//  UI is built programmatically (no XIB) and replicates the prefpane mappings.
//

#import <Cocoa/Cocoa.h>

@interface PrefsWindowController : NSWindowController {
    NSTabView *mainTabView;

    // General tab controls
    NSSegmentedControl *scAll;
    NSButton *cbShowIcon;
    NSSlider *sdClickSpeed;
    NSSlider *sdSensitivity;
    NSButton *cbCharRegTP;
    NSSlider *sdFingerSpacing;
    NSPopUpButton *loggingMode;
}

+ (PrefsWindowController *)sharedController;

// Shows the preferences window (created lazily on first call).
- (void)showWindow:(id)sender;

@end
