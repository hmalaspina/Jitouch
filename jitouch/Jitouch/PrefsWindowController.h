//
//  PrefsWindowController.h
//  Jitouch
//
//  AppKit window and mapping editors for the SwiftUI settings panels.

#import <Cocoa/Cocoa.h>

@class JTSettingsModel, JTDevicePanel;
@interface PrefsWindowController : NSWindowController <NSOutlineViewDataSource, NSOutlineViewDelegate, NSWindowDelegate, NSOpenSavePanelDelegate> {
    NSTabView *mainTabView;

    JTSettingsModel *settingsModel;
    NSMutableArray<JTDevicePanel *> *devicePanels;

    // The SwiftUI device panels host the AppKit mapping editors.
    NSOutlineView *trackpadOutlineView;
    NSOutlineView *magicMouseOutlineView;
    NSOutlineView *recognitionOutlineView;
}

+ (PrefsWindowController *)sharedController;

- (void)refreshFromSettingsIncludingMappings:(BOOL)includeMappings;

// Shows the preferences window (created lazily on first call).
- (void)showWindow:(id)sender;

@end
