//
//  PrefsWindowController.h
//  Jitouch
//
//  AppKit window and mapping editors for the SwiftUI settings panels.

#import <Cocoa/Cocoa.h>

@class JTSettingsModel, JTDevicePanel;
@class ShortcutCaptureField; // C6a: private capture field class, defined in the .m

@interface PrefsWindowController : NSWindowController <NSOutlineViewDataSource, NSOutlineViewDelegate, NSWindowDelegate, NSOpenSavePanelDelegate> {
    NSTabView *mainTabView;

    JTSettingsModel *settingsModel;
    NSMutableArray<JTDevicePanel *> *devicePanels;

    // The SwiftUI device panels host the AppKit mapping editors.
    NSOutlineView *trackpadOutlineView;
    NSOutlineView *magicMouseOutlineView;
    NSOutlineView *recognitionOutlineView;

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
