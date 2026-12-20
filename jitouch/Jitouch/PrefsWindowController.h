//
//  PrefsWindowController.h
//  Jitouch
//
//  In-app preferences, built programmatically with AppKit.

#import <Cocoa/Cocoa.h>

@class ShortcutCaptureField; // C6a: private capture field class, defined in the .m

@interface PrefsWindowController : NSWindowController <NSOutlineViewDataSource, NSOutlineViewDelegate, NSWindowDelegate, NSOpenSavePanelDelegate> {
    NSTabView *mainTabView;

    // The view hierarchy owns the controls (MRC).
    NSSwitch *swAll;
    NSSwitch *swShowIcon;
    NSSwitch *swLaunchAtLogin;
    NSTextField *accessibilityStatus;
    NSSlider *sdClickSpeed;
    NSSlider *sdSensitivity;
    NSSwitch *swCharRegTP;
    NSSlider *sdFingerSpacing;
    NSPopUpButton *loggingMode;
    NSMutableDictionary *deviceControls; // preference key → control

    // Device tabs (Phase B/C3): config trees. Gesture rows are editable
    // (Command popup, Enable switch); app rows are read-only indicators.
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

- (void)refreshFromSettingsIncludingMappings:(BOOL)includeMappings;

// Shows the preferences window (created lazily on first call).
- (void)showWindow:(id)sender;

@end
