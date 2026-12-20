//
//  PrefsWindowController.h
//  Jitouch
//
//  In-app preferences window (Phase A).
//  UI is built programmatically (no XIB) and replicates the prefpane mappings.
//

#import <Cocoa/Cocoa.h>

@interface PrefsWindowController : NSWindowController <NSOutlineViewDataSource, NSOutlineViewDelegate> {
    NSTabView *mainTabView;

    // General tab controls
    NSSegmentedControl *scAll;
    NSButton *cbShowIcon;
    NSSlider *sdClickSpeed;
    NSSlider *sdSensitivity;
    NSButton *cbCharRegTP;
    NSSlider *sdFingerSpacing;
    NSPopUpButton *loggingMode;

    // Device tabs (Phase B/C3): config trees. Gesture rows are editable
    // (Command popup, Enable checkbox); app rows are read-only indicators.
    // Ivars are not retained (MRC): views are owned by the view hierarchy.
    NSOutlineView *trackpadOutlineView;
    NSOutlineView *magicMouseOutlineView;
    NSOutlineView *recognitionOutlineView;
    NSTextField *trackpadPlaceholder;
    NSTextField *magicMousePlaceholder;
    NSTextField *recognitionPlaceholder;
}

+ (PrefsWindowController *)sharedController;

// Shows the preferences window (created lazily on first call).
- (void)showWindow:(id)sender;

@end
