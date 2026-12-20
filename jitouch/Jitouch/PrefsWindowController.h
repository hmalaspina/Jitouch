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

    // C4a: "−" (remove mapping) buttons of the device tabs' bottom bars.
    // Each button is tagged with its device (TRACKPAD/MAGICMOUSE/CHARRECOGNITION)
    // so a single action (removeCommand:) serves all three tabs; a "+" button
    // will be added to the same bars in a later increment.
    // Not retained (MRC): buttons are owned by the view hierarchy.
    NSButton *trackpadRemoveButton;
    NSButton *magicMouseRemoveButton;
    NSButton *recognitionRemoveButton;
}

+ (PrefsWindowController *)sharedController;

// Shows the preferences window (created lazily on first call).
- (void)showWindow:(id)sender;

@end
