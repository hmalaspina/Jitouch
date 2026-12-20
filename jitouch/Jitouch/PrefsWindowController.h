//
//  PrefsWindowController.h
//  Jitouch
//
//  In-app preferences window (Phase A).
//  UI is built programmatically (no XIB) and replicates the prefpane mappings.
//  UI-1: System Settings-style shell (icon sidebar + hidden tab bar); the
//  section contents themselves are unchanged (their restyle is UI-2).
//

#import <Cocoa/Cocoa.h>

@class ShortcutCaptureField; // C6a: private capture field class, defined in the .m

@interface PrefsWindowController : NSWindowController <NSOutlineViewDataSource, NSOutlineViewDelegate, NSWindowDelegate, NSOpenSavePanelDelegate> {
    NSTabView *mainTabView;

    // UI-1: sidebar shell (System Settings-style navigation). Fixed-width
    // sidebar on the left of the content area; one borderless button per
    // section, tagged with its tab index (0 = General). The selected row's
    // rounded gray background is drawn through the button's layer.
    // Not retained (MRC): views are owned by the view hierarchy.
    NSView *sidebarView;
    NSButton *sidebarGeneralButton;
    NSButton *sidebarTrackpadButton;
    NSButton *sidebarMagicMouseButton;
    NSButton *sidebarRecognitionButton;

    // General tab controls. UI-1.5 (reversible essay): the three binary
    // controls are NSSwitch toggles (state = NSControlStateValueOn/Off)
    // instead of the prefpane's segmented control / checkboxes.
    NSSwitch *swAll;
    NSSwitch *swShowIcon;
    NSSlider *sdClickSpeed;
    NSSlider *sdSensitivity;
    NSSwitch *swCharRegTP;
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

    // C4a/C4b/C5a/C5c: "−" (remove mapping/app rule), "+" (add mapping),
    // "+ App" (add application rule) and "Defaults" (restore the device's
    // default commands tree) buttons of the device tabs' bottom bars, in that
    // order. Each button is tagged with its device
    // (TRACKPAD/MAGICMOUSE/CHARRECOGNITION) so a single action per button
    // type (removeCommand: / addCommand: / addApplication: / restoreDefaults:)
    // serves all three tabs. "+ App" and "Defaults" are always enabled.
    // Not retained (MRC): buttons are owned by the view hierarchy.
    NSButton *trackpadRemoveButton;
    NSButton *magicMouseRemoveButton;
    NSButton *recognitionRemoveButton;
    NSButton *trackpadAddButton;
    NSButton *magicMouseAddButton;
    NSButton *recognitionAddButton;
    NSButton *trackpadAddAppButton;
    NSButton *magicMouseAddAppButton;
    NSButton *recognitionAddAppButton;
    NSButton *trackpadDefaultsButton;
    NSButton *magicMouseDefaultsButton;
    NSButton *recognitionDefaultsButton;

    // C4b/C5a/C6a: transient modal panels ("Add Mapping", "Add Application",
    // "Keyboard Shortcut") and their fields. Only valid while a panel's modal
    // loop runs. Not retained: each panel owns its view hierarchy and is
    // released when its loop ends.
    NSPanel *addPanel;
    NSPopUpButton *addGesturePopup;
    NSPanel *appPanel;
    NSPopUpButton *appPopup;
    NSPanel *shortcutPanel;
    ShortcutCaptureField *shortcutField;
}

+ (PrefsWindowController *)sharedController;

// Shows the preferences window (created lazily on first call).
- (void)showWindow:(id)sender;

@end
