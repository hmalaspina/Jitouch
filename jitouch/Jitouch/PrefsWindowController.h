//
//  PrefsWindowController.h
//  Jitouch
//
//  In-app preferences window (Phase A).
//  UI is built programmatically (no XIB) and replicates the prefpane mappings.
//

#import <Cocoa/Cocoa.h>

@interface PrefsWindowController : NSWindowController <NSOutlineViewDataSource, NSOutlineViewDelegate, NSWindowDelegate> {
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

    // C4a/C4b: "−" (remove mapping) and "+" (add mapping) buttons of the
    // device tabs' bottom bars ("+" left of "−", macOS convention). Each
    // button is tagged with its device (TRACKPAD/MAGICMOUSE/CHARRECOGNITION)
    // so a single action per button type (removeCommand: / addCommand:)
    // serves all three tabs.
    // Not retained (MRC): buttons are owned by the view hierarchy.
    NSButton *trackpadRemoveButton;
    NSButton *magicMouseRemoveButton;
    NSButton *recognitionRemoveButton;
    NSButton *trackpadAddButton;
    NSButton *magicMouseAddButton;
    NSButton *recognitionAddButton;

    // C4b: transient "Add Mapping" modal panel and its gesture popup. Only
    // valid while the panel's modal loop runs. Not retained: the panel owns
    // its view hierarchy and is released when the loop ends.
    NSPanel *addPanel;
    NSPopUpButton *addGesturePopup;
}

+ (PrefsWindowController *)sharedController;

// Shows the preferences window (created lazily on first call).
- (void)showWindow:(id)sender;

@end
