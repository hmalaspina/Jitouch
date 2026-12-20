//
//  PrefsWindowController.m
//  Jitouch
//
//  In-app preferences window (Phase A).
//  Control <-> setting mappings replicate the prefpane
//  (see prefpane/JitouchPref.m 'change:' / 'mainViewDidLoad' and Base.lproj/JitouchPref.xib).
//
//  MRC (non-ARC): controls are autoreleased then retained by the view hierarchy.
//  The window itself is intentionally not released: long-lived singleton,
//  a small leak is preferred over an over-release crash.
//
//  UI-1: System Settings-style shell — fixed-width icon sidebar on the left,
//  mainTabView kept as the section container with its tab bar hidden
//  (NSNoTabsBezelBorder); navigation is done through the sidebar only.
//
//  UI-1.5 (reversible essay): the General tab's three binary controls
//  (Enable, Show menu bar icon, Character recognition) are NSSwitch toggles
//  instead of the prefpane's segmented control / checkboxes. Wiring is
//  unchanged (same globals, keys and actions); only the controls differ.
//

#import "PrefsWindowController.h"
#import "Settings.h"
#import "GestureCatalog.h"
#import "Gesture.h"
#import "JitouchAppDelegate.h"
#import "KeyUtility.h" // C6a: codeToChar: fallback for the shortcut display string

// Slider ranges replicated from prefpane/Base.lproj/JitouchPref.xib
#define kClickSpeedSliderMin    0.1f    // XIB: min 0.1, max 0.4, 11 tick marks
#define kClickSpeedSliderMax    0.4f
#define kSensitivitySliderMin   4.0f    // XIB: min 4, max 10, 10 tick marks
#define kSensitivitySliderMax   10.0f
// Finger spacing: prefpane slider was 10..45 (value/100). Here a direct float
// range covering the default 0.33 and custom values (e.g. 0.15).
#define kFingerSpacingSliderMin 0.05f
#define kFingerSpacingSliderMax 0.6f
// C4a/C4b: bottom button bar of the device tabs ("+" add mapping,
// "−" remove mapping).
#define kDeviceBarHeight 32.0f
#define kDeviceBarGap    8.0f
// UI-1: sidebar shell metrics (System Settings style).
#define kSidebarWidth          200.0f
#define kSidebarRowHeight      32.0f
#define kSidebarRowSpacing     6.0f
#define kSidebarSideInset      10.0f
#define kSidebarTopInset       16.0f
#define kSidebarCornerRadius   6.0f
// Selected sidebar row background: systemGray with alpha (System Settings).
#define kSidebarSelectionAlpha 0.2f

#pragma mark - Shortcut capture field (C6a, private to this file)

// NSTextField subclass that captures a keyboard shortcut through the
// responder chain — NO event tap: the prefpane's global CGEventTap
// (KeyTextView becomeFirstResponder) is deliberately NOT reproduced here,
// because in the app it could interfere with the gesture engine's own taps.
// The field becomes first responder when the capture panel opens and captures
// keys via keyDown: (plain keys) and performKeyEquivalent: (modified combos,
// which AppKit dispatches as key equivalents BEFORE keyDown: — the classic
// shortcut-recorder pattern). flagsChanged: live-displays the modifiers
// currently held. Modifier-only presses are ignored; any other key records
// keyCode + device-independent modifierFlags and displays the capture string
// in the prefpane format (prefpane/KeyTextView.m handleEventKeyCode:flags:).
@interface ShortcutCaptureField : NSTextField {
    unsigned short capturedKeyCode;
    NSUInteger capturedModifierFlags;
    BOOL hasCapture;
    NSString *capturedDisplayString; // retained; restored when modifiers are released
}
@property (nonatomic, readonly) unsigned short capturedKeyCode;
@property (nonatomic, readonly) NSUInteger capturedModifierFlags;
@property (nonatomic, readonly) BOOL hasCapture;
@end

@implementation ShortcutCaptureField

@synthesize capturedKeyCode, capturedModifierFlags, hasCapture;

- (id)initWithFrame:(NSRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        [self setEditable:NO];
        [self setSelectable:NO];
        [self setBezeled:YES];
        [self setDrawsBackground:YES];
        [self setAlignment:NSTextAlignmentCenter];
        [self setFont:[NSFont systemFontOfSize:17]];
        [self setTextColor:[NSColor secondaryLabelColor]];
        [self setStringValue:@"Press keys…"]; // placeholder while empty
    }
    return self;
}

// Non-editable fields normally refuse first responder; the capture field must
// receive keyDown: events, so force it.
- (BOOL)acceptsFirstResponder {
    return YES;
}

// Common capture logic, shared by keyDown: and performKeyEquivalent:.
// Modifier-only presses are ignored (defensive: they normally arrive as
// flagsChanged:, not keyDown:). KeyCodes 54...62 are the left/right Command,
// Shift, CapsLock, Option and Control keys; 63 is fn.
- (void)captureKeyEvent:(NSEvent *)event {
    unsigned short keyCode = [event keyCode];
    if (keyCode >= 54 && keyCode <= 63)
        return;
    capturedKeyCode = keyCode;
    capturedModifierFlags = [event modifierFlags] & NSEventModifierFlagDeviceIndependentFlagsMask;
    hasCapture = YES;
    NSString *display = [self displayStringForEvent:event];
    [capturedDisplayString release];
    capturedDisplayString = [display retain];
    [self setTextColor:[NSColor labelColor]];
    [self setStringValue:display];
}

// Plain keys (no modifiers) arrive here directly.
- (void)keyDown:(NSEvent *)event {
    [self captureKeyEvent:event];
}

// Modified combos are dispatched as key equivalents BEFORE keyDown: (the
// classic shortcut-recorder problem — MASShortcut & co. override exactly
// this). Capture modified keyDowns here and consume them: combos like Cmd+T
// are captured, and Cmd-W / Cmd-Q never reach the menu while the field has
// focus (cancellation is then by clicking Cancel only — see the panel
// comment). Plain keys fall through to keyDown:.
- (BOOL)performKeyEquivalent:(NSEvent *)event {
    NSUInteger flags = [event modifierFlags] & (NSEventModifierFlagShift | NSEventModifierFlagControl | NSEventModifierFlagOption | NSEventModifierFlagCommand);
    if ([event type] == NSEventTypeKeyDown && flags != 0) {
        [self captureKeyEvent:event];
        return YES; // consumed: the window and the menu never see it
    }
    return [super performKeyEquivalent:event];
}

// Live display of the modifiers currently held (prefpane order ⌃ ⌥ ⇧ ⌘).
// Never sets hasCapture: a modifier alone is not a valid shortcut — only a
// real key capture does. When no modifier is held, restores the captured
// string (or the placeholder if nothing was captured yet).
- (void)flagsChanged:(NSEvent *)event {
    NSUInteger flags = [event modifierFlags] & NSEventModifierFlagDeviceIndependentFlagsMask;
    NSMutableString *modifiers = [NSMutableString string];
    if (flags & NSEventModifierFlagControl) [modifiers appendString:@"⌃"];
    if (flags & NSEventModifierFlagOption)  [modifiers appendString:@"⌥"];
    if (flags & NSEventModifierFlagShift)   [modifiers appendString:@"⇧"];
    if (flags & NSEventModifierFlagCommand) [modifiers appendString:@"⌘"];
    if ([modifiers length] > 0) {
        [self setTextColor:[NSColor labelColor]];
        [self setStringValue:modifiers];
    } else if (hasCapture) {
        [self setTextColor:[NSColor labelColor]];
        [self setStringValue:capturedDisplayString];
    } else {
        [self setTextColor:[NSColor secondaryLabelColor]];
        [self setStringValue:@"Press keys…"];
    }
}

- (void)dealloc {
    [capturedDisplayString release];
    [super dealloc];
}

// Builds the capture string in the prefpane format: modifiers in the order
// ⌃ ⌥ ⇧ ⌘ (Control, Option, Shift, Command), then the special key name by
// keyCode (arrows, return, tab, ...), or the key's character for normal keys.
// The character comes from the event (charactersIgnoringModifiers: layout-
// aware, the modern equivalent of the prefpane's UCKeyTranslate — KeyUtility's
// codeToChar: is US-layout-hardcoded with a numeric fallback, so it is only
// the last-resort fallback here), capitalized like the prefpane.
- (NSString *)displayStringForEvent:(NSEvent *)event {
    NSMutableString *display = [NSMutableString string];
    NSUInteger flags = capturedModifierFlags;
    if (flags & NSEventModifierFlagControl) [display appendString:@"⌃"];
    if (flags & NSEventModifierFlagOption)  [display appendString:@"⌥"];
    if (flags & NSEventModifierFlagShift)   [display appendString:@"⇧"];
    if (flags & NSEventModifierFlagCommand) [display appendString:@"⌘"];

    NSString *key = nil;
    switch (capturedKeyCode) {
        case 123: key = @"←"; break; // left arrow
        case 124: key = @"→"; break; // right arrow
        case 125: key = @"↓"; break; // down arrow
        case 126: key = @"↑"; break; // up arrow
        case 36:  key = @"↩"; break; // return
        case 48:  key = @"⇥"; break; // tab
        case 49:  key = @"Space"; break;
        case 51:  key = @"⌫"; break; // delete (backspace)
        case 53:  key = @"⎋"; break; // escape
        case 117: key = @"⌦"; break; // forward delete
        case 76:  key = @"⌅"; break; // enter (keypad)
        case 116: key = @"Page Up"; break;
        case 121: key = @"Page Down"; break;
        case 115: key = @"Home"; break;
        case 119: key = @"End"; break;
        case 122: key = @"F1"; break;
        case 120: key = @"F2"; break;
        case 99:  key = @"F3"; break;
        case 118: key = @"F4"; break;
        case 96:  key = @"F5"; break;
        case 97:  key = @"F6"; break;
        case 98:  key = @"F7"; break;
        case 100: key = @"F8"; break;
        case 101: key = @"F9"; break;
        case 109: key = @"F10"; break;
        case 103: key = @"F11"; break;
        case 111: key = @"F12"; break;
        default: break;
    }
    if (key == nil) {
        NSString *characters = [event charactersIgnoringModifiers];
        if ([characters length] > 0)
            key = [characters capitalizedString];
        else
            key = [KeyUtility codeToChar:capturedKeyCode]; // last-resort fallback
    }
    [display appendString:key];
    return display;
}

@end

@implementation PrefsWindowController

+ (PrefsWindowController *)sharedController {
    static PrefsWindowController *shared = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        shared = [[PrefsWindowController alloc] initWithWindow:nil];
    });
    return shared;
}

#pragma mark - Control factories (autoreleased; retained by the view hierarchy)

static NSTextField *PrefsLabel(NSString *title, NSRect frame) {
    NSTextField *label = [[[NSTextField alloc] initWithFrame:frame] autorelease];
    [label setStringValue:title];
    [label setBezeled:NO];
    [label setDrawsBackground:NO];
    [label setEditable:NO];
    [label setSelectable:NO];
    [label setAlignment:NSTextAlignmentRight];
    return label;
}

// UI-1.5 (reversible essay): NSSwitch factory for the General tab's binary
// settings. Sized to its intrinsic content size (54x24 on this system) with
// sizeToFit, trailing edge at rightEdgeX and vertically centered on centerY,
// so the row layout stays stable whatever the exact intrinsic size is.
static NSSwitch *PrefsSwitch(CGFloat rightEdgeX, CGFloat centerY, id target, SEL action) {
    NSSwitch *sw = [[[NSSwitch alloc] initWithFrame:NSZeroRect] autorelease];
    [sw sizeToFit];
    NSRect frame = [sw frame];
    frame.origin.x = rightEdgeX - frame.size.width;
    frame.origin.y = centerY - floor(frame.size.height / 2.0);
    [sw setFrame:frame];
    [sw setTarget:target];
    [sw setAction:action];
    return sw;
}

static NSSlider *PrefsSlider(NSRect frame, float minValue, float maxValue, int tickMarks, id target, SEL action) {
    NSSlider *slider = [[[NSSlider alloc] initWithFrame:frame] autorelease];
    [slider setMinValue:minValue];
    [slider setMaxValue:maxValue];
    if (tickMarks > 0) {
        [slider setNumberOfTickMarks:tickMarks];
        [slider setTickMarkPosition:NSTickMarkPositionBelow];
    }
    [slider setTarget:target];
    [slider setAction:action];
    return slider;
}

// Derives the display name of an .app bundle, replicating the prefpane's
// fallback chain (prefpane/ApplicationButton.m addApplication:): localized
// CFBundleDisplayName, then infoDictionary CFBundleDisplayName, CFBundleName,
// CFBundleExecutable. Returns nil for unreadable bundles (callers skip them).
static NSString *PrefsAppDisplayName(NSString *path) {
    NSBundle *bundle = [NSBundle bundleWithPath:path];
    NSDictionary *infoDict = [bundle localizedInfoDictionary];
    NSString *displayName = [infoDict objectForKey:@"CFBundleDisplayName"];
    if (!displayName) {
        infoDict = [bundle infoDictionary];
        displayName = [infoDict objectForKey:@"CFBundleDisplayName"];
    }
    if (!displayName)
        displayName = [infoDict objectForKey:@"CFBundleName"];
    if (!displayName)
        displayName = [infoDict objectForKey:@"CFBundleExecutable"];
    if (displayName && [displayName isEqualToString:@"RDC"])
        displayName = @"Remote Desktop Connection"; // prefpane workaround
    return displayName;
}

#pragma mark - Window / UI construction (programmatic, no XIB)

- (void)loadWindow {
    NSRect contentRect = NSMakeRect(0, 0, 780, 520);
    NSWindow *window = [[NSWindow alloc] initWithContentRect:contentRect
                                                  styleMask:(NSWindowStyleMaskTitled |
                                                             NSWindowStyleMaskClosable |
                                                             NSWindowStyleMaskMiniaturizable |
                                                             NSWindowStyleMaskResizable)
                                                    backing:NSBackingStoreBuffered
                                                      defer:NO];
    [window setTitle:@"Jitouch"]; // UI-1: modern shell title
    [window setMinSize:NSMakeSize(640, 460)];
    [window setReleasedWhenClosed:NO]; // singleton: window stays alive when closed
    [window center];
    [self setWindow:window];
    // Intentionally not released (MRC singleton, see header note).

    NSView *contentView = [window contentView];
    NSRect bounds = [contentView bounds];

    // UI-1: System Settings-style shell — two horizontal zones. Fixed-width
    // sidebar on the left (full height), content area on the right taking
    // every remaining pixel. Plain autoresizing, no NSSplitView: the sidebar
    // keeps its width when the window resizes while the content area grows
    // and shrinks in both directions (kept flexible for the UI-2 restyle of
    // the section contents).
    sidebarView = [[[NSView alloc] initWithFrame:NSMakeRect(0, 0, kSidebarWidth, bounds.size.height)] autorelease];
    [sidebarView setAutoresizingMask:NSViewHeightSizable]; // fixed width, full height
    [contentView addSubview:sidebarView];

    NSView *contentArea = [[[NSView alloc] initWithFrame:NSMakeRect(kSidebarWidth, 0, bounds.size.width - kSidebarWidth, bounds.size.height)] autorelease];
    [contentArea setAutoresizingMask:NSViewWidthSizable | NSViewHeightSizable];
    [contentView addSubview:contentArea];

    // Tab view — still the section container (extensible: more tabs can be
    // added in Phase B), but the tab bar is hidden (NSNoTabsBezelBorder):
    // navigation happens through the sidebar only.
    mainTabView = [[[NSTabView alloc] initWithFrame:NSInsetRect([contentArea bounds], 10, 10)] autorelease];
    [mainTabView setAutoresizingMask:NSViewWidthSizable | NSViewHeightSizable];
    [mainTabView setTabViewType:NSNoTabsBezelBorder];
    [contentArea addSubview:mainTabView];

    NSTabViewItem *generalItem = [[[NSTabViewItem alloc] initWithIdentifier:@"General"] autorelease];
    [generalItem setLabel:@"General"];
    NSView *generalView = [[[NSView alloc] initWithFrame:NSMakeRect(0, 0, 440, 300)] autorelease];
    [generalView setAutoresizingMask:NSViewWidthSizable | NSViewHeightSizable]; // remplit l'onglet
    [generalItem setView:generalView];
    [mainTabView addTabViewItem:generalItem];

    [self buildGeneralTab:generalView];

    // Device tabs (Phase B/C3): config trees fed by the Settings globals.
    // Gesture rows are editable (Command popup, Enable checkbox).
    // C4a/C4b/C5a/C5c: each tab also gets a bottom button bar with "+" (add
    // mapping), "−" (remove mapping/app rule), "+ App" (add application rule)
    // and "Defaults" (restore device defaults) buttons, tagged with their
    // device.
    trackpadOutlineView = [self addDeviceTabWithLabel:@"Trackpad" device:TRACKPAD placeholder:&trackpadPlaceholder addButton:&trackpadAddButton removeButton:&trackpadRemoveButton addAppButton:&trackpadAddAppButton defaultsButton:&trackpadDefaultsButton];
    magicMouseOutlineView = [self addDeviceTabWithLabel:@"Magic Mouse" device:MAGICMOUSE placeholder:&magicMousePlaceholder addButton:&magicMouseAddButton removeButton:&magicMouseRemoveButton addAppButton:&magicMouseAddAppButton defaultsButton:&magicMouseDefaultsButton];
    recognitionOutlineView = [self addDeviceTabWithLabel:@"Recognition" device:CHARRECOGNITION placeholder:&recognitionPlaceholder addButton:&recognitionAddButton removeButton:&recognitionRemoveButton addAppButton:&recognitionAddAppButton defaultsButton:&recognitionDefaultsButton];

    // UI-1: sidebar rows, then the initial selection (General).
    [self buildSidebar];
    [mainTabView selectTabViewItemAtIndex:0];
    [self updateSidebarSelection];

    [self syncUIFromSettings];
}

#pragma mark - Sidebar shell (UI-1)

// Creates one sidebar row: a borderless button whose template SF Symbol image
// hugs the left of its title (imageHugsTitle + left cell alignment position
// the image+title unit against the left edge, System Settings style). The row
// is tagged with its tab index so a single action (sidebarSectionClicked:)
// serves all rows; the rounded selection background is drawn through the
// button's layer (see updateSidebarSelection). Rows are glued to the sidebar
// top (flexible bottom margin) so they stay put when the window height
// changes. Symbol names were validated on this system: "trackpad" does not
// resolve, so the Trackpad row uses "rectangle.and.hand.point.up.left" (a
// hand pointing at a rectangle, the closest match to the System Settings
// Trackpad icon; "hand.point.up.left" is a valid simpler alternative). A nil
// image is skipped defensively so a bad name can never silently degrade a
// row. Returns the button (autoreleased; owned by the sidebar hierarchy).
- (NSButton *)sidebarButtonWithTitle:(NSString *)title symbolName:(NSString *)symbolName index:(NSInteger)index {
    CGFloat y = [sidebarView bounds].size.height - kSidebarTopInset - kSidebarRowHeight
                - index * (kSidebarRowHeight + kSidebarRowSpacing);
    NSRect frame = NSMakeRect(kSidebarSideInset, y,
                              [sidebarView bounds].size.width - 2 * kSidebarSideInset,
                              kSidebarRowHeight);
    NSButton *button = [[[NSButton alloc] initWithFrame:frame] autorelease];
    [button setButtonType:NSButtonTypeMomentaryPushIn]; // holds no state: the selection is managed in updateSidebarSelection
    [button setBordered:NO];
    [button setTitle:title];
    [button setImagePosition:NSImageLeft];
    [button setImageHugsTitle:YES]; // icon directly adjacent to the title, laid out as one unit
    [[button cell] setAlignment:NSTextAlignmentLeft]; // unit hugging the left edge
    [button setTag:index];
    [button setTarget:self];
    [button setAction:@selector(sidebarSectionClicked:)];
    [button setRefusesFirstResponder:YES]; // no focus ring on click, like System Settings rows
    [button setWantsLayer:YES];
    [[button layer] setCornerRadius:kSidebarCornerRadius];
    [button setAutoresizingMask:NSViewMinYMargin]; // glued to the sidebar top
    NSImage *image = [NSImage imageWithSystemSymbolName:symbolName accessibilityDescription:nil];
    if (image != nil) {
        [image setTemplate:YES]; // let the cell tint the icon with the button state
        [button setImage:image];
    }
    [sidebarView addSubview:button];
    return button;
}

// UI-1: builds the four sidebar section rows, in tab order.
- (void)buildSidebar {
    sidebarGeneralButton     = [self sidebarButtonWithTitle:@"General"     symbolName:@"gearshape"                         index:0];
    sidebarTrackpadButton    = [self sidebarButtonWithTitle:@"Trackpad"    symbolName:@"rectangle.and.hand.point.up.left" index:1];
    sidebarMagicMouseButton  = [self sidebarButtonWithTitle:@"Magic Mouse" symbolName:@"magicmouse"                        index:2];
    sidebarRecognitionButton = [self sidebarButtonWithTitle:@"Recognition" symbolName:@"character"                         index:3];
}

// The four sidebar row buttons, in tab order. Only called once buildSidebar
// has created all four (a nil entry would raise).
- (NSArray *)sidebarButtons {
    return @[sidebarGeneralButton, sidebarTrackpadButton, sidebarMagicMouseButton, sidebarRecognitionButton];
}

// UI-1: sidebar row click -> select the matching tab (the tab bar is hidden,
// the sidebar is the ONLY navigation) and refresh the row backgrounds.
- (IBAction)sidebarSectionClicked:(id)sender {
    NSInteger index = [sender tag];
    if (index < 0 || index >= [mainTabView numberOfTabViewItems])
        return;
    [mainTabView selectTabViewItemAtIndex:index];
    [self updateSidebarSelection];
}

// Highlights the row matching the tab view's current selection: rounded
// systemGray background on the selected row, transparent on the others
// (System Settings style). Called on row clicks and from showWindow: so the
// sidebar stays synced with the current tab when the window opens.
- (void)updateSidebarSelection {
    NSTabViewItem *selectedItem = [mainTabView selectedTabViewItem];
    NSInteger selectedIndex = (selectedItem != nil) ? [mainTabView indexOfTabViewItem:selectedItem] : NSNotFound;
    NSColor *selectedColor = [[NSColor systemGrayColor] colorWithAlphaComponent:kSidebarSelectionAlpha];
    for (NSButton *button in [self sidebarButtons]) {
        BOOL isSelected = ([button tag] == selectedIndex);
        [[button layer] setBackgroundColor:(isSelected ? selectedColor : [NSColor clearColor]).CGColor];
    }
}

- (void)buildGeneralTab:(NSView *)view {
    // Fixed-size design container (440x300), centered in the tab via flexible
    // margins on all 4 sides: the control block stays centered when the
    // window grows instead of sticking to the bottom-left corner.
    NSView *container = [[[NSView alloc] initWithFrame:NSMakeRect(0, 0, 440, 300)] autorelease];
    NSRect bounds = [view bounds];
    [container setFrameOrigin:NSMakePoint(floor((bounds.size.width - 440) / 2.0),
                                          floor((bounds.size.height - 300) / 2.0))];
    [container setAutoresizingMask:NSViewMinXMargin | NSViewMaxXMargin | NSViewMinYMargin | NSViewMaxYMargin];
    [view addSubview:container];

    // Enable — prefpane scAll. UI-1.5 (reversible essay): the Off/On segmented
    // control becomes an NSSwitch, trailing-aligned at the row's right edge
    // like the two switch rows below (placement choice, see PrefsSwitch).
    [container addSubview:PrefsLabel(@"Enable:", NSMakeRect(20, 258, 130, 22))];
    swAll = PrefsSwitch(420, 269, self, @selector(change:));
    [container addSubview:swAll];

    // Show menu bar icon — prefpane cbShowIcon. UI-1.5: the checkbox becomes a
    // plain label + an NSSwitch (a switch carries no title of its own). The
    // label sits at x=40, where the checkbox title used to start; the switch
    // is trailing-aligned at x=420, the old checkbox frame's right edge.
    NSTextField *showIconLabel = PrefsLabel(@"Show menu bar icon", NSMakeRect(40, 218, 320, 22));
    [showIconLabel setAlignment:NSTextAlignmentLeft];
    [container addSubview:showIconLabel];
    swShowIcon = PrefsSwitch(420, 229, self, @selector(change:));
    [container addSubview:swShowIcon];

    // Click speed — prefpane sdClickSpeed (slider = 0.5 - clickSpeed)
    [container addSubview:PrefsLabel(@"Click speed:", NSMakeRect(20, 180, 130, 22))];
    sdClickSpeed = PrefsSlider(NSMakeRect(160, 178, 200, 25),
                               kClickSpeedSliderMin, kClickSpeedSliderMax, 11, self, @selector(change:));
    [sdClickSpeed setAllowsTickMarkValuesOnly:YES];
    [container addSubview:sdClickSpeed];

    // Sensitivity — prefpane sdSensitivity (slider = stvt, direct)
    [container addSubview:PrefsLabel(@"Sensitivity:", NSMakeRect(20, 142, 130, 22))];
    sdSensitivity = PrefsSlider(NSMakeRect(160, 140, 200, 25),
                                kSensitivitySliderMin, kSensitivitySliderMax, 10, self, @selector(change:));
    [sdSensitivity setAllowsTickMarkValuesOnly:YES];
    [container addSubview:sdSensitivity];

    // Character recognition (trackpad) — prefpane cbTrackpad. UI-1.5: same
    // label + NSSwitch pattern as the "Show menu bar icon" row above.
    NSTextField *charRegLabel = PrefsLabel(@"Character recognition (trackpad)", NSMakeRect(40, 102, 320, 22));
    [charRegLabel setAlignment:NSTextAlignmentLeft];
    [container addSubview:charRegLabel];
    swCharRegTP = PrefsSwitch(420, 113, self, @selector(change:));
    [container addSubview:swCharRegTP];

    // Finger spacing (index-ring distance) — prefpane indexRing
    [container addSubview:PrefsLabel(@"Finger spacing:", NSMakeRect(20, 64, 130, 22))];
    sdFingerSpacing = PrefsSlider(NSMakeRect(160, 62, 200, 25),
                                  kFingerSpacingSliderMin, kFingerSpacingSliderMax, 0, self, @selector(change:));
    [container addSubview:sdFingerSpacing];

    // Log level — prefpane loggingMode (tags -1, 0, 1, 2, 3)
    [container addSubview:PrefsLabel(@"Log level:", NSMakeRect(20, 24, 130, 22))];
    loggingMode = [[[NSPopUpButton alloc] initWithFrame:NSMakeRect(160, 22, 130, 26) pullsDown:NO] autorelease];
    [loggingMode addItemsWithTitles:@[@"Error", @"Default", @"Info", @"Debug", @"Trace"]];
    [[loggingMode itemAtIndex:0] setTag:-1];
    [[loggingMode itemAtIndex:1] setTag:0];
    [[loggingMode itemAtIndex:2] setTag:1];
    [[loggingMode itemAtIndex:3] setTag:2];
    [[loggingMode itemAtIndex:4] setTag:3];
    [loggingMode setTarget:self];
    [loggingMode setAction:@selector(change:)];
    [container addSubview:loggingMode];
}

#pragma mark - Device tabs (Phase B/C3): config trees, editable gesture rows

// Adds a tab with an NSOutlineView (2 levels: applications -> gestures).
// Gesture rows are editable (Command popup, Enable checkbox); app rows are
// read-only indicators (per-row cell state in willDisplayCell:).
// C4a/C4b/C5a/C5c: a bottom button bar is added under the outline ("+" adds
// a mapping to the target app, "−" removes the selected mapping or app rule,
// "+ App" adds an application rule, "Defaults" restores the device defaults).
// Returns the outline view (autoreleased, retained by the view hierarchy);
// the "(aucune config)" placeholder label and the bar buttons are returned
// via placeholderOut / addButtonOut / removeButtonOut / addAppButtonOut /
// defaultsButtonOut.
- (NSOutlineView *)addDeviceTabWithLabel:(NSString *)label device:(int)device placeholder:(NSTextField **)placeholderOut addButton:(NSButton **)addButtonOut removeButton:(NSButton **)removeButtonOut addAppButton:(NSButton **)addAppButtonOut defaultsButton:(NSButton **)defaultsButtonOut {
    NSTabViewItem *item = [[[NSTabViewItem alloc] initWithIdentifier:label] autorelease];
    [item setLabel:label];
    NSView *view = [[[NSView alloc] initWithFrame:NSMakeRect(0, 0, 440, 300)] autorelease];
    [item setView:view];
    [mainTabView addTabViewItem:item];

    NSScrollView *scroll = [[[NSScrollView alloc] initWithFrame:NSInsetRect([view bounds], 10, 10)] autorelease];
    [scroll setAutoresizingMask:NSViewWidthSizable | NSViewHeightSizable];
    [scroll setHasVerticalScroller:YES];
    [scroll setHasHorizontalScroller:YES];
    [scroll setBorderType:NSBezelBorder];

    NSOutlineView *outline = [[[NSOutlineView alloc] initWithFrame:[scroll bounds]] autorelease];

    NSTableColumn *gestureCol = [[[NSTableColumn alloc] initWithIdentifier:@"Gesture"] autorelease];
    [[gestureCol headerCell] setStringValue:@"Gesture"];
    [gestureCol setWidth:190];
    [gestureCol setResizingMask:NSTableColumnAutoresizingMask | NSTableColumnUserResizingMask];
    [gestureCol setEditable:NO]; // gesture names stay read-only
    [outline addTableColumn:gestureCol];

    NSTableColumn *commandCol = [[[NSTableColumn alloc] initWithIdentifier:@"Command"] autorelease];
    [[commandCol headerCell] setStringValue:@"Command"];
    [commandCol setWidth:150];
    [commandCol setResizingMask:NSTableColumnUserResizingMask];
    // Popup listing the device's builtin commands + "-" (no command) at the
    // end, like the prefpane's action button. NSPopUpButtonCell's objectValue
    // is the selected item's INDEX (NSNumber), not its title: the data source
    // converts Command <-> index (see objectValueForTableColumn: and
    // outlineView:setObjectValue:forTableColumn:byItem:).
    NSPopUpButtonCell *commandCell = [[[NSPopUpButtonCell alloc] initTextCell:@"" pullsDown:NO] autorelease];
    [commandCell setControlSize:NSControlSizeSmall];
    [commandCell setFont:[NSFont systemFontOfSize:[NSFont systemFontSizeForControlSize:NSControlSizeSmall]]];
    NSMenu *commandMenu = [[[NSMenu alloc] initWithTitle:@""] autorelease];
    for (NSString *title in [GestureCatalog commandsForDevice:device]) {
        if ([title isEqualToString:@"---"])
            [commandMenu addItem:[NSMenuItem separatorItem]];
        else
            [commandMenu addItemWithTitle:title action:NULL keyEquivalent:@""];
    }
    [commandMenu addItem:[NSMenuItem separatorItem]];
    [commandMenu addItemWithTitle:@"-" action:NULL keyEquivalent:@""];
    // C6a: keyboard shortcut capture entry, handled in setObjectValue:.
    // The menu tail is now: separator, "-", separator, "Shortcut…" — dynamic
    // shortcut display items are inserted just before this tail (see
    // objectValueForTableColumn:).
    [commandMenu addItem:[NSMenuItem separatorItem]];
    [commandMenu addItemWithTitle:@"Shortcut…" action:NULL keyEquivalent:@""];
    [commandCell setMenu:commandMenu];
    [commandCol setDataCell:commandCell];
    [commandCol setEditable:YES];
    [outline addTableColumn:commandCol];

    NSTableColumn *enableCol = [[[NSTableColumn alloc] initWithIdentifier:@"Enable"] autorelease];
    [[enableCol headerCell] setStringValue:@"Enable"];
    [enableCol setWidth:50];
    [enableCol setMinWidth:40];
    [enableCol setResizingMask:NSTableColumnUserResizingMask];
    NSButtonCell *enableCell = [[[NSButtonCell alloc] init] autorelease];
    [enableCell setButtonType:NSButtonTypeSwitch];
    [enableCell setTitle:@""];
    [enableCell setControlSize:NSControlSizeSmall];
    [enableCell setAllowsMixedState:YES]; // app-level rows can show the mixed state
    [enableCol setDataCell:enableCell];
    [enableCol setEditable:YES];
    [outline addTableColumn:enableCol];

    [outline setOutlineTableColumn:gestureCol];
    [outline setDataSource:self];
    [outline setDelegate:self];
    [outline setRowHeight:26.0]; // UI-1: taller rows so the lists breathe; cells stay vertically centered (default NSCell behavior)
    [scroll setDocumentView:outline];
    [view addSubview:scroll];

    // C4a/C4b/C5a/C5c: bottom button bar ("+" add mapping, "−" remove
    // mapping/app rule, "+ App" add application rule, "Defaults" restore
    // device defaults). Also shrinks the scroll view to make room for the bar.
    [self buildDeviceButtonBarInView:view device:device scrollView:scroll addButton:addButtonOut removeButton:removeButtonOut addAppButton:addAppButtonOut defaultsButton:defaultsButtonOut];

    // Placeholder centering: NSTextField top-aligns its text inside a tall
    // frame, so use a standard 22pt-high label frame centered on the scroll
    // area, with all four margins flexible (same pattern as the General tab
    // container) — the label then stays centered when the tab grows or
    // shrinks. (History: fixed design frame with no autoresizing mask left it
    // off-center; a full-scroll-height frame stuck the text to the top.)
    NSRect sf = [scroll frame];
    CGFloat phHeight = 22.0;
    NSRect phFrame = NSMakeRect(sf.origin.x,
                                sf.origin.y + floor((sf.size.height - phHeight) / 2.0),
                                sf.size.width,
                                phHeight);
    NSTextField *placeholder = PrefsLabel(@"(aucune config)", phFrame);
    [placeholder setAlignment:NSCenterTextAlignment];
    [placeholder setAutoresizingMask:NSViewMinXMargin | NSViewMaxXMargin | NSViewMinYMargin | NSViewMaxYMargin];
    [placeholder setHidden:YES];
    [view addSubview:placeholder];
    if (placeholderOut) *placeholderOut = placeholder;

    return outline;
}

// C4a/C4b/C5a/C5c: builds the bottom button bar of a device tab and shrinks
// the scroll view above it. The bar holds the "+" button (adds a mapping to
// the target app), the "−" button (removes the selected mapping or app rule),
// the "+ App" button (adds an application rule) and the "Defaults" button
// (restores the device's default commands tree), in that order. Each button
// is tagged with its device so a single action per button type (addCommand: /
// removeCommand: / addApplication: / restoreDefaults:) serves all three tabs.
// Layout: the scroll view keeps fixed margins (width/height sizable, no
// flexible margin) so it stays glued above the bar when the window resizes;
// the bar sticks to the bottom of the tab (flexible top margin) and stretches
// horizontally.
// Returns the bar (autoreleased, retained by the view hierarchy); the buttons
// are returned via addButtonOut / removeButtonOut / addAppButtonOut /
// defaultsButtonOut.
- (NSView *)buildDeviceButtonBarInView:(NSView *)view device:(int)device scrollView:(NSScrollView *)scroll addButton:(NSButton **)addButtonOut removeButton:(NSButton **)removeButtonOut addAppButton:(NSButton **)addAppButtonOut defaultsButton:(NSButton **)defaultsButtonOut {
    // Move the scroll view's bottom edge up to make room for the bar.
    NSRect scrollFrame = [scroll frame];
    scrollFrame.origin.y += kDeviceBarHeight + kDeviceBarGap;
    scrollFrame.size.height -= kDeviceBarHeight + kDeviceBarGap;
    [scroll setFrame:scrollFrame];

    NSView *bar = [[[NSView alloc] initWithFrame:NSMakeRect(10, 10, [view bounds].size.width - 20, kDeviceBarHeight)] autorelease];
    [bar setAutoresizingMask:NSViewWidthSizable | NSViewMaxYMargin]; // stuck to the bottom, stretched in width
    [view addSubview:bar];

    NSButton *addButton = [[[NSButton alloc] initWithFrame:NSMakeRect(0, 4, 36, 24)] autorelease];
    [addButton setTitle:@"+"];
    [addButton setBezelStyle:NSBezelStyleRounded];
    [addButton setTag:device];
    [addButton setTarget:self];
    [addButton setAction:@selector(addCommand:)];
    [addButton setEnabled:NO]; // initial state: no selection
    [bar addSubview:addButton];
    if (addButtonOut) *addButtonOut = addButton;

    NSButton *removeButton = [[[NSButton alloc] initWithFrame:NSMakeRect(44, 4, 36, 24)] autorelease];
    [removeButton setTitle:@"−"];
    [removeButton setBezelStyle:NSBezelStyleRounded];
    [removeButton setTag:device];
    [removeButton setTarget:self];
    [removeButton setAction:@selector(removeCommand:)];
    [removeButton setEnabled:NO]; // initial state: no selection
    [bar addSubview:removeButton];
    if (removeButtonOut) *removeButtonOut = removeButton;

    // "+ App" (add application rule): always enabled, no selection needed.
    NSButton *addAppButton = [[[NSButton alloc] initWithFrame:NSMakeRect(88, 4, 60, 24)] autorelease];
    [addAppButton setTitle:@"+ App"];
    [addAppButton setBezelStyle:NSBezelStyleRounded];
    [addAppButton setTag:device];
    [addAppButton setTarget:self];
    [addAppButton setAction:@selector(addApplication:)];
    [bar addSubview:addAppButton];
    if (addAppButtonOut) *addAppButtonOut = addAppButton;

    // "Defaults" (restore the device's default commands tree, C5c): always
    // enabled, no selection needed.
    NSButton *defaultsButton = [[[NSButton alloc] initWithFrame:NSMakeRect(156, 4, 80, 24)] autorelease];
    [defaultsButton setTitle:@"Defaults"];
    [defaultsButton setBezelStyle:NSBezelStyleRounded];
    [defaultsButton setTag:device];
    [defaultsButton setTarget:self];
    [defaultsButton setAction:@selector(restoreDefaults:)];
    [bar addSubview:defaultsButton];
    if (defaultsButtonOut) *defaultsButtonOut = defaultsButton;

    return bar;
}

- (NSArray *)commandsForOutlineView:(NSOutlineView *)outlineView {
    if (outlineView == trackpadOutlineView) return trackpadCommands;
    if (outlineView == magicMouseOutlineView) return magicMouseCommands;
    if (outlineView == recognitionOutlineView) return recognitionCommands;
    return nil;
}

- (void)reloadDeviceOutlines {
    [trackpadOutlineView reloadData];
    [magicMouseOutlineView reloadData];
    [recognitionOutlineView reloadData];
    [trackpadPlaceholder setHidden:([trackpadCommands count] > 0)];
    [magicMousePlaceholder setHidden:([magicMouseCommands count] > 0)];
    [recognitionPlaceholder setHidden:([recognitionCommands count] > 0)];
    [self updateMappingButtons]; // C4a/C4b: the reload may have invalidated the selection
}

#pragma mark - NSOutlineViewDataSource

// Items: nil = root -> app dicts ({Application, Path, Gestures:[...]});
// app dict -> its gesture dicts ({Gesture, Command, Enable, ...}); gesture dict = leaf.
// An item is an app-level row iff it has a "Gestures" key.

- (NSInteger)outlineView:(NSOutlineView *)outlineView numberOfChildrenOfItem:(id)item {
    if (item == nil)
        return [[self commandsForOutlineView:outlineView] count];
    NSArray *gestures = [item objectForKey:@"Gestures"];
    return gestures ? [gestures count] : 0;
}

- (id)outlineView:(NSOutlineView *)outlineView child:(NSInteger)index ofItem:(id)item {
    if (item == nil)
        return [[self commandsForOutlineView:outlineView] objectAtIndex:index];
    return [[item objectForKey:@"Gestures"] objectAtIndex:index];
}

- (BOOL)outlineView:(NSOutlineView *)outlineView isItemExpandable:(id)item {
    if (item == nil) return NO;
    return ([item objectForKey:@"Gestures"] != nil);
}

- (id)outlineView:(NSOutlineView *)outlineView objectValueForTableColumn:(NSTableColumn *)tableColumn byItem:(id)item {
    NSString *identifier = [tableColumn identifier];
    BOOL isApp = ([item objectForKey:@"Gestures"] != nil);

    if ([identifier isEqualToString:@"Gesture"]) {
        return [item objectForKey:(isApp ? @"Application" : @"Gesture")];
    } else if ([identifier isEqualToString:@"Command"]) {
        // NSPopUpButtonCell's objectValue is the selected item's INDEX
        // (NSNumber), not its title: returning the raw command string would
        // make the popup select index 0 whatever the command.
        if (isApp)
            return nil; // blank popup, disabled in willDisplayCell:
        NSMenu *menu = [[tableColumn dataCell] menu];
        if (menu == nil)
            return nil;
        NSString *command = [item objectForKey:@"Command"];
        // C6a: shortcut rows (IsAction == NO) display their capture string,
        // which is not a builtin command. Make sure the menu has an item
        // titled with it, inserted just before the trailing group
        // (separator, "-", separator, "Shortcut…"). Dynamic items carry their
        // combo in representedObject — both the marker distinguishing them
        // from builtin items and the data re-applied when clicked (see
        // setObjectValue:). Intra-session accumulation is accepted: the menu
        // doubles as a clickable history of known combos.
        NSNumber *isAction = [item objectForKey:@"IsAction"];
        if (isAction != nil && ![isAction boolValue] && [command length] > 0 &&
            [menu indexOfItemWithTitle:command] < 0) {
            NSInteger insertIndex = [menu numberOfItems] - 4; // before the tail group
            if (insertIndex < 0)
                insertIndex = [menu numberOfItems];
            [menu insertItemWithTitle:command action:NULL keyEquivalent:@"" atIndex:insertIndex];
            // Marker + data for the safe-click path in setObjectValue:.
            NSMutableDictionary *shortcutInfo = [NSMutableDictionary dictionaryWithObject:command forKey:@"Command"];
            NSNumber *flags = [item objectForKey:@"ModifierFlags"];
            NSNumber *keyCode = [item objectForKey:@"KeyCode"];
            if (flags != nil)   [shortcutInfo setObject:flags forKey:@"ModifierFlags"];
            if (keyCode != nil) [shortcutInfo setObject:keyCode forKey:@"KeyCode"];
            [[menu itemAtIndex:insertIndex] setRepresentedObject:shortcutInfo];
        }
        NSInteger index = [command length] ? [menu indexOfItemWithTitle:command] : -1;
        if (index < 0)
            index = [menu indexOfItemWithTitle:@"-"]; // unset/unknown command -> "-" (prefpane behavior)
        return (index >= 0) ? [NSNumber numberWithInteger:index] : nil;
    } else if ([identifier isEqualToString:@"Enable"]) {
        if (!isApp)
            return [item objectForKey:@"Enable"];
        // App level: aggregate the gestures' states (On / Off / Mixed),
        // same logic as prefpane/TrackpadTab.m.
        BOOL foundEnable = NO, foundDisable = NO;
        for (NSDictionary *command in [item objectForKey:@"Gestures"]) {
            if ([[command objectForKey:@"Enable"] intValue])
                foundEnable = YES;
            else
                foundDisable = YES;
            if (foundEnable && foundDisable) break;
        }
        if (foundEnable)
            return [NSNumber numberWithInt:(foundDisable ? NSControlStateValueMixed : NSControlStateValueOn)];
        return [NSNumber numberWithInt:NSControlStateValueOff];
    }
    return nil;
}

#pragma mark - NSOutlineViewDelegate (per-row cell state)

- (void)outlineView:(NSOutlineView *)outlineView willDisplayCell:(NSCell *)cell forTableColumn:(NSTableColumn *)tableColumn item:(id)item {
    NSString *identifier = [tableColumn identifier];
    BOOL isApp = ([item objectForKey:@"Gestures"] != nil);

    if ([identifier isEqualToString:@"Command"]) {
        // Editable popup on gesture rows; blank + disabled on app rows.
        [cell setEnabled:!isApp];
    } else if ([identifier isEqualToString:@"Enable"]) {
        if (isApp) {
            // Aggregate indicator (On / Off / Mixed), not editable. Re-apply
            // the aggregated value here: the shared cell may still carry the
            // previous row's allowsMixedState when the table sets objectValue.
            [cell setEnabled:NO];
            [cell setAllowsMixedState:YES];
            [cell setObjectValue:[self outlineView:outlineView objectValueForTableColumn:tableColumn byItem:item]];
        } else {
            // Let the cell handle its own toggle on click: do NOT re-apply
            // setObjectValue: here (it would fight the click); just enable it.
            [cell setEnabled:YES];
            [cell setAllowsMixedState:NO];
        }
    }
}

- (BOOL)outlineView:(NSOutlineView *)outlineView shouldEditTableColumn:(NSTableColumn *)tableColumn item:(id)item {
    // App-level rows are read-only indicators; the Gesture column never edits.
    if ([item objectForKey:@"Gestures"] != nil)
        return NO;
    return ![[tableColumn identifier] isEqualToString:@"Gesture"];
}

// C4a/C4b: keep the "+"/"−" buttons in sync with the selection of each tab.
- (void)outlineViewSelectionDidChange:(NSNotification *)notification {
    [self updateMappingButtons];
}

#pragma mark - NSOutlineViewDataSource (editing, C3)

- (int)deviceForOutlineView:(NSOutlineView *)outlineView {
    if (outlineView == trackpadOutlineView) return TRACKPAD;
    if (outlineView == magicMouseOutlineView) return MAGICMOUSE;
    if (outlineView == recognitionOutlineView) return CHARRECOGNITION;
    return -1;
}

// Inverse lookup of deviceForOutlineView: (used by the C4a remove button,
// which identifies its device through its tag).
- (NSOutlineView *)outlineViewForDevice:(int)device {
    switch (device) {
        case TRACKPAD:        return trackpadOutlineView;
        case MAGICMOUSE:      return magicMouseOutlineView;
        case CHARRECOGNITION: return recognitionOutlineView;
    }
    return nil;
}

- (NSString *)prefsKeyForDevice:(int)device {
    switch (device) {
        case TRACKPAD:        return @"TrackpadCommands";
        case MAGICMOUSE:      return @"MagicMouseCommands";
        case CHARRECOGNITION: return @"RecognitionCommands";
    }
    return nil;
}

// The device globals are plain pointers owned by the settings dict (same
// convention as [Settings loadSettings2:]): re-point the global at the tree.
- (void)setCommands:(NSMutableArray *)commands forDevice:(int)device {
    switch (device) {
        case TRACKPAD:        trackpadCommands = commands; break;
        case MAGICMOUSE:      magicMouseCommands = commands; break;
        case CHARRECOGNITION: recognitionCommands = commands; break;
    }
}

// Deep mutable copy of a commands tree (apps -> gestures -> gesture dicts).
// Containers loaded from the plist or received through distributed
// notifications can be immutable, so edits are applied on a mutable copy
// which is then written back into BOTH the device global and settings.
- (NSMutableArray *)mutableCommandTreeCopy:(NSArray *)commands {
    NSData *data = [NSPropertyListSerialization dataWithPropertyList:commands
                                                              format:NSPropertyListBinaryFormat_v1_0
                                                             options:0
                                                               error:NULL];
    if (data == nil)
        return nil;
    return [NSPropertyListSerialization propertyListWithData:data
                                                     options:NSPropertyListMutableContainersAndLeaves
                                                      format:NULL
                                                       error:NULL];
}

- (void)outlineView:(NSOutlineView *)outlineView setObjectValue:(id)object forTableColumn:(NSTableColumn *)tableColumn byItem:(id)item {
    // App-level rows are read-only indicators.
    if (item == nil || [item objectForKey:@"Gestures"] != nil)
        return;

    NSString *identifier = [tableColumn identifier];
    BOOL isCommand = [identifier isEqualToString:@"Command"];
    BOOL isEnable = [identifier isEqualToString:@"Enable"];
    if (!isCommand && !isEnable)
        return;

    int device = [self deviceForOutlineView:outlineView];
    NSString *prefsKey = [self prefsKeyForDevice:device];
    NSArray *commands = [self commandsForOutlineView:outlineView];
    if (prefsKey == nil || commands == nil)
        return;

    // Resolve the new value.
    id newValue = object;
    // C6a: set when the user picked "Shortcut…" and the capture panel saved.
    BOOL wantsShortcut = NO;
    NSString *shortcutDisplay = nil;
    NSUInteger shortcutFlags = 0;
    unsigned short shortcutKeyCode = 0;
    if (isCommand) {
        // The popup cell reports the selected item's INDEX (NSNumber);
        // map it back to the command title through the column's menu.
        NSString *title = nil;
        NSDictionary *shortcutInfo = nil;
        if ([object isKindOfClass:[NSNumber class]]) {
            NSMenu *menu = [[tableColumn dataCell] menu];
            NSInteger index = [object integerValue];
            if (index >= 0 && index < [menu numberOfItems]) {
                NSMenuItem *menuItem = [menu itemAtIndex:index];
                if (![menuItem isSeparatorItem]) {
                    title = [menuItem title];
                    // C6a fix: dynamic shortcut items carry their combo in
                    // representedObject (marker + data).
                    if ([[menuItem representedObject] isKindOfClass:[NSDictionary class]])
                        shortcutInfo = [menuItem representedObject];
                }
            }
        } else if ([object isKindOfClass:[NSString class]]) {
            title = object;
        }
        if (title == nil)
            return; // unresolvable selection: ignore the edit
        if ([title length] == 0)
            title = @"-";
        newValue = title;
        // C6a fix: clicking a dynamic shortcut item re-applies its combo as a
        // REAL shortcut (IsAction=NO + flags + keyCode) instead of storing a
        // broken action — the menu doubles as a clickable history of known
        // combos. "Shortcut…" still opens the capture panel.
        if (shortcutInfo != nil && [shortcutInfo objectForKey:@"Command"] != nil) {
            wantsShortcut = YES;
            shortcutDisplay = [shortcutInfo objectForKey:@"Command"];
            shortcutFlags = [[shortcutInfo objectForKey:@"ModifierFlags"] unsignedIntegerValue];
            shortcutKeyCode = [[shortcutInfo objectForKey:@"KeyCode"] unsignedShortValue];
        } else if ([title isEqualToString:@"Shortcut…"]) {
            // C6a: "Shortcut…" opens the capture panel instead of storing a
            // command string. On cancel, reloadData resets the popup display
            // (which currently shows "Shortcut…") and nothing is stored.
            NSDictionary *capture = [self runShortcutCapturePanelForGestureName:[item objectForKey:@"Gesture"]];
            if (capture == nil) {
                [outlineView reloadData];
                [self expandDeviceOutlines]; // keep the visual state stable, like every other reload here
                return;
            }
            wantsShortcut = YES;
            shortcutDisplay = [capture objectForKey:@"Command"];
            shortcutFlags = [[capture objectForKey:@"ModifierFlags"] unsignedIntegerValue];
            shortcutKeyCode = [[capture objectForKey:@"KeyCode"] unsignedShortValue];
        }
    } else if (![object isKindOfClass:[NSNumber class]]) {
        return;
    }

    // Locate the edited gesture in the tree.
    id parent = [outlineView parentForItem:item];
    NSUInteger appIndex = (parent != nil) ? [commands indexOfObjectIdenticalTo:parent] : NSNotFound;
    NSUInteger gestureIndex = (parent != nil) ? [[parent objectForKey:@"Gestures"] indexOfObjectIdenticalTo:item] : NSNotFound;
    if (appIndex == NSNotFound || gestureIndex == NSNotFound)
        return;

    // Apply the edit on a deep mutable copy (see mutableCommandTreeCopy:).
    [[commands retain] autorelease]; // keep the old tree alive across the swap
    NSMutableArray *newCommands = [self mutableCommandTreeCopy:commands];
    if (newCommands == nil)
        return;
    NSMutableDictionary *newGesture = [[[newCommands objectAtIndex:appIndex] objectForKey:@"Gestures"] objectAtIndex:gestureIndex];
    if (isCommand) {
        if (wantsShortcut) {
            // C6a: keyboard shortcut, prefpane "shortcut" branch format
            // (commitCommandSheet:). Enable is left unchanged.
            [newGesture setObject:shortcutDisplay forKey:@"Command"];
            [newGesture setObject:[NSNumber numberWithBool:NO] forKey:@"IsAction"];
            [newGesture setObject:[NSNumber numberWithUnsignedInteger:shortcutFlags] forKey:@"ModifierFlags"];
            [newGesture setObject:[NSNumber numberWithUnsignedShort:shortcutKeyCode] forKey:@"KeyCode"];
        } else {
            [newGesture setObject:newValue forKey:@"Command"];
            // Popup entries are actions; the prefpane stores them with IsAction=YES.
            [newGesture setObject:[NSNumber numberWithBool:YES] forKey:@"IsAction"];
            // C6a: clear shortcut residue when switching back to an action
            // (the prefpane's action branch stores 0/0 as well).
            [newGesture setObject:[NSNumber numberWithUnsignedInteger:0] forKey:@"ModifierFlags"];
            [newGesture setObject:[NSNumber numberWithUnsignedShort:0] forKey:@"KeyCode"];
        }
    } else {
        [newGesture setObject:newValue forKey:@"Enable"];
    }

    // Re-point BOTH the device global and the settings dict at the new tree
    // so they keep referencing the same objects, then persist.
    [self setCommands:newCommands forDevice:device];
    [settings setObject:newCommands forKey:prefsKey];
    [Settings setKey:prefsKey with:newCommands];

    // Hot-apply in memory: rebuilds the trackpadMap/magicMouseMap/
    // recognitionMap read by the engine. Do NOT use [Settings loadSettings]:
    // it re-reads the plist through the cfprefsd cache (stale data).
    [Settings loadSettings2:settings];

    [outlineView reloadData];
    [self expandDeviceOutlines];
    [self updateMappingButtons]; // C4a/C4b: keep the button states in sync
}

#pragma mark - Mapping buttons state (C4a/C4b/C5b)

// Returns the app dict targeted by the outline's selection: the selected item
// itself for an app row, its parent app for a gesture row. nil when nothing
// is selected.
- (NSDictionary *)targetAppForOutlineView:(NSOutlineView *)outlineView {
    NSInteger row = [outlineView selectedRow];
    if (row < 0)
        return nil;
    id item = [outlineView itemAtRow:row];
    if (item == nil)
        return nil;
    if ([item objectForKey:@"Gestures"] != nil)
        return item; // app row selected
    return [outlineView parentForItem:item]; // gesture row -> parent app
}

// Gestures of the device catalog (allGestures order) not yet present in the
// app's "Gestures" array. "All Unassigned Gestures" is treated like any other
// gesture. Used both to enable the "+" button and to fill the add panel popup.
- (NSArray *)unmappedGesturesForApp:(NSDictionary *)app device:(int)device {
    NSMutableArray *unmapped = [NSMutableArray array];
    NSArray *mapped = [app objectForKey:@"Gestures"];
    for (NSString *gesture in [GestureCatalog gesturesForDevice:device]) {
        BOOL found = NO;
        for (NSDictionary *existing in mapped) {
            if ([[existing objectForKey:@"Gesture"] isEqualToString:gesture]) {
                found = YES;
                break;
            }
        }
        if (!found)
            [unmapped addObject:gesture];
    }
    return unmapped;
}

// Updates the "+"/"−" buttons of every tab. Called on selection changes
// (outlineViewSelectionDidChange:), after reloads and after edits.
- (void)updateMappingButtons {
    [self updateMappingButtonsForOutlineView:trackpadOutlineView addButton:trackpadAddButton removeButton:trackpadRemoveButton];
    [self updateMappingButtonsForOutlineView:magicMouseOutlineView addButton:magicMouseAddButton removeButton:magicMouseRemoveButton];
    [self updateMappingButtonsForOutlineView:recognitionOutlineView addButton:recognitionAddButton removeButton:recognitionRemoveButton];
}

- (void)updateMappingButtonsForOutlineView:(NSOutlineView *)outlineView addButton:(NSButton *)addButton removeButton:(NSButton *)removeButton {
    if (outlineView == nil || addButton == nil || removeButton == nil)
        return; // window not loaded yet
    NSInteger row = [outlineView selectedRow];
    id item = (row >= 0) ? [outlineView itemAtRow:row] : nil;

    // "−": enabled iff a row is selected in THIS tab — a gesture row removes
    // its mapping (C4a), an app row removes the whole app rule (C5b).
    [removeButton setEnabled:(item != nil)];

    // "+": enabled iff a row (app or gesture) is selected AND the target app
    // has at least one gesture not mapped yet.
    NSDictionary *targetApp = [self targetAppForOutlineView:outlineView];
    int device = [self deviceForOutlineView:outlineView];
    BOOL canAdd = (targetApp != nil) && ([[self unmappedGesturesForApp:targetApp device:device] count] > 0);
    [addButton setEnabled:canAdd];
}

#pragma mark - Remove mapping / app rule (C4a/C5b)

// Removes the selected row of the emitting tab. The device is identified by
// the button's tag (0/1/2), so a single action serves all three tabs. A
// gesture row removes its gesture->command mapping (C4a); an app row removes
// the WHOLE app rule with all its gestures (C5b), like the prefpane's
// removeCommand: (level 0 -> removeObject: of the app dict). No special guard
// on "All Applications": the prefpane allows deleting any app row, and the
// engine fallback becoming inoperative is the user's choice. Empty selections
// are ignored (the button is disabled in that case anyway).
- (IBAction)removeCommand:(id)sender {
    int device = (int)[sender tag];
    NSOutlineView *outlineView = [self outlineViewForDevice:device];
    NSString *prefsKey = [self prefsKeyForDevice:device];
    NSArray *commands = (outlineView != nil) ? [self commandsForOutlineView:outlineView] : nil;
    if (outlineView == nil || prefsKey == nil || commands == nil)
        return;

    NSInteger row = [outlineView selectedRow];
    id item = (row >= 0) ? [outlineView itemAtRow:row] : nil;
    if (item == nil)
        return; // empty selection: nothing to remove
    BOOL isAppRow = ([item objectForKey:@"Gestures"] != nil);

    // Locate the row in the tree (same lookup as the C3 editing path).
    NSUInteger appIndex = NSNotFound;
    NSUInteger gestureIndex = NSNotFound;
    if (isAppRow) {
        appIndex = [commands indexOfObjectIdenticalTo:item];
    } else {
        id parent = [outlineView parentForItem:item];
        appIndex = (parent != nil) ? [commands indexOfObjectIdenticalTo:parent] : NSNotFound;
        gestureIndex = (parent != nil) ? [[parent objectForKey:@"Gestures"] indexOfObjectIdenticalTo:item] : NSNotFound;
    }
    if (appIndex == NSNotFound || (!isAppRow && gestureIndex == NSNotFound))
        return;

    // Apply the removal on a deep mutable copy (see mutableCommandTreeCopy:).
    [[commands retain] autorelease]; // keep the old tree alive across the swap
    NSMutableArray *newCommands = [self mutableCommandTreeCopy:commands];
    if (newCommands == nil)
        return;
    if (isAppRow) {
        [newCommands removeObjectAtIndex:appIndex]; // whole app rule, gestures included
    } else {
        [[[newCommands objectAtIndex:appIndex] objectForKey:@"Gestures"] removeObjectAtIndex:gestureIndex];
    }

    // Re-point BOTH the device global and the settings dict at the new tree
    // so they keep referencing the same objects, then persist.
    [self setCommands:newCommands forDevice:device];
    [settings setObject:newCommands forKey:prefsKey];
    [Settings setKey:prefsKey with:newCommands];

    // Hot-apply in memory: rebuilds the device maps read by the engine.
    // Do NOT use [Settings loadSettings]: stale cfprefsd cache (PORTING.md).
    [Settings loadSettings2:settings];

    if (isAppRow) {
        // The app count changed: reloadDeviceOutlines refreshes every outline
        // and the "(aucune config)" placeholder (like addApplication: in C5a).
        [self reloadDeviceOutlines];
        [self expandDeviceOutlines];
        // Drop the selection deterministically: the removed row is gone, the
        // buttons must gray out, and a second click must not delete the row
        // that took its place.
        [outlineView deselectAll:nil];
        [self updateMappingButtons];
    } else {
        // Gesture removal (C4a): the app count is unchanged, so reloading the
        // emitting outline is enough — the "(aucune config)" placeholder only
        // depends on the app count.
        [outlineView reloadData];
        [self expandDeviceOutlines];
        [self updateMappingButtons];
    }
}

#pragma mark - Add mapping (C4b)

// Display name of a device, matching the tab labels (add panel title).
- (NSString *)deviceNameForDevice:(int)device {
    switch (device) {
        case TRACKPAD:        return @"Trackpad";
        case MAGICMOUSE:      return @"Magic Mouse";
        case CHARRECOGNITION: return @"Recognition";
    }
    return @"";
}

// Adds a mapping to the target app of the emitting tab (device identified by
// the button's tag, 0/1/2, so a single action serves all three tabs). The
// target app is the selected app row, or the parent app of the selected
// gesture row; empty selections and fully mapped apps are ignored (the button
// is disabled in those cases anyway). One modal panel picks the gesture, then
// the new mapping is inserted at its sorted allGestures position (prefpane
// algorithm) through the usual C3 edit pattern.
- (IBAction)addCommand:(id)sender {
    int device = (int)[sender tag];
    NSOutlineView *outlineView = [self outlineViewForDevice:device];
    if (outlineView == nil)
        return;

    NSDictionary *targetApp = [self targetAppForOutlineView:outlineView];
    if (targetApp == nil)
        return; // no selection: no target app (button disabled anyway)

    NSArray *unmapped = [self unmappedGesturesForApp:targetApp device:device];
    if ([unmapped count] == 0)
        return; // every gesture is already mapped (button disabled anyway)

    NSString *gestureName = [self runAddMappingPanelForDevice:device
                                             unmappedGestures:unmapped
                                                     appName:[targetApp objectForKey:@"Application"]];
    if (gestureName == nil)
        return; // user cancelled

    // Re-resolve the selection and the tree after the modal loop so no stale
    // pointer is ever used (nothing can change while the panel runs, but stay
    // defensive, like the prefpane which re-scans after its sheet).
    targetApp = [self targetAppForOutlineView:outlineView];
    NSString *prefsKey = [self prefsKeyForDevice:device];
    NSArray *commands = [self commandsForOutlineView:outlineView];
    if (targetApp == nil || prefsKey == nil || commands == nil)
        return;
    NSUInteger appIndex = [commands indexOfObjectIdenticalTo:targetApp];
    if (appIndex == NSNotFound)
        return;

    // New gesture dict: same keys as the prefpane's action branch
    // (TrackpadTab.m commitCommandSheet:). The command stays "-" until the
    // user picks one with the existing Command popup (C3); keyboard shortcuts
    // and Open File/URL are C6.
    NSMutableDictionary *newGesture = [NSMutableDictionary dictionaryWithObjectsAndKeys:
                                       gestureName, @"Gesture",
                                       @"-", @"Command",
                                       [NSNumber numberWithBool:YES], @"IsAction",
                                       [NSNumber numberWithUnsignedInteger:0], @"ModifierFlags",
                                       [NSNumber numberWithUnsignedShort:0], @"KeyCode",
                                       [NSNumber numberWithInt:NSControlStateValueOn], @"Enable",
                                       nil];

    // Apply the insertion on a deep mutable copy (see mutableCommandTreeCopy:).
    [[commands retain] autorelease]; // keep the old tree alive across the swap
    NSMutableArray *newCommands = [self mutableCommandTreeCopy:commands];
    if (newCommands == nil)
        return;
    NSMutableArray *newGestures = [[newCommands objectAtIndex:appIndex] objectForKey:@"Gestures"];

    // Sorted insertion by allGestures index, same algorithm as the prefpane
    // (TrackpadTab.m commitCommandSheet:): scan the existing gestures and
    // insert before the first one whose allGestures index is greater than
    // the new gesture's; append at the end when there is none.
    NSArray *allGestures = [GestureCatalog gesturesForDevice:device];
    NSUInteger newGestureIndex = [allGestures indexOfObject:gestureName];
    NSUInteger j, count2 = [newGestures count];
    for (j = 0; j < count2; j++) {
        NSUInteger currentGestureIndex = [allGestures indexOfObject:[[newGestures objectAtIndex:j] objectForKey:@"Gesture"]];
        if (currentGestureIndex > newGestureIndex)
            break;
    }
    [newGestures insertObject:newGesture atIndex:j];

    // Re-point BOTH the device global and the settings dict at the new tree
    // so they keep referencing the same objects, then persist.
    [self setCommands:newCommands forDevice:device];
    [settings setObject:newCommands forKey:prefsKey];
    [Settings setKey:prefsKey with:newCommands];

    // Hot-apply in memory: rebuilds the device maps read by the engine.
    // Do NOT use [Settings loadSettings]: stale cfprefsd cache (PORTING.md).
    [Settings loadSettings2:settings];

    [outlineView reloadData];
    [self expandDeviceOutlines];
    [self updateMappingButtons];

    // Select the new row and scroll it into view (prefpane behavior), so the
    // user can immediately pick a command with the Command popup (C3).
    NSInteger newRow = [outlineView rowForItem:[newGestures objectAtIndex:j]];
    if (newRow >= 0) {
        [outlineView selectRowIndexes:[NSIndexSet indexSetWithIndex:newRow] byExtendingSelection:NO];
        [outlineView scrollRowToVisible:newRow];
    }
}

// Runs the modal "Add Mapping" panel (a single NSPanel, no nested sheet): one
// popup listing the unmapped gestures in allGestures order, plus Cancel/Add
// buttons, centered on the preferences window. Returns the chosen gesture
// name (autoreleased), or nil when the user cancels.
- (NSString *)runAddMappingPanelForDevice:(int)device unmappedGestures:(NSArray *)unmapped appName:(NSString *)appName {
    addPanel = [[NSPanel alloc] initWithContentRect:NSMakeRect(0, 0, 380, 150)
                                          styleMask:NSWindowStyleMaskTitled
                                            backing:NSBackingStoreBuffered
                                              defer:NO];
    [addPanel setTitle:[NSString stringWithFormat:@"Add Mapping — %@", [self deviceNameForDevice:device]]];
    [addPanel setReleasedWhenClosed:NO]; // released explicitly below
    [addPanel setDelegate:self]; // windowShouldClose: maps any close to Cancel

    NSView *content = [addPanel contentView];

    NSTextField *appLabel = PrefsLabel([NSString stringWithFormat:@"Application: %@", appName], NSMakeRect(20, 114, 340, 18));
    [appLabel setAlignment:NSTextAlignmentLeft];
    [appLabel setFont:[NSFont systemFontOfSize:[NSFont smallSystemFontSize]]];
    [content addSubview:appLabel];

    [content addSubview:PrefsLabel(@"Gesture:", NSMakeRect(20, 82, 70, 22))];

    addGesturePopup = [[[NSPopUpButton alloc] initWithFrame:NSMakeRect(98, 80, 262, 26) pullsDown:NO] autorelease];
    [addGesturePopup addItemsWithTitles:unmapped]; // first item selected by default
    [content addSubview:addGesturePopup];

    NSButton *cancelButton = [[[NSButton alloc] initWithFrame:NSMakeRect(172, 20, 90, 28)] autorelease];
    [cancelButton setTitle:@"Cancel"];
    [cancelButton setTag:0];
    [cancelButton setKeyEquivalent:@"\033"]; // Esc cancels
    [cancelButton setTarget:self];
    [cancelButton setAction:@selector(modalPanelButton:)];
    [content addSubview:cancelButton];

    NSButton *okButton = [[[NSButton alloc] initWithFrame:NSMakeRect(270, 20, 90, 28)] autorelease];
    [okButton setTitle:@"Add"];
    [okButton setKeyEquivalent:@"\r"]; // Return confirms (macOS default button)
    [okButton setTag:1];
    [okButton setTarget:self];
    [okButton setAction:@selector(modalPanelButton:)];
    [content addSubview:okButton];

    // Center the panel on the preferences window.
    NSWindow *prefsWindow = [self window];
    if (prefsWindow != nil) {
        NSRect prefsFrame = [prefsWindow frame];
        NSRect panelFrame = [addPanel frame];
        [addPanel setFrameOrigin:NSMakePoint(prefsFrame.origin.x + floor((prefsFrame.size.width - panelFrame.size.width) / 2.0),
                                             prefsFrame.origin.y + floor((prefsFrame.size.height - panelFrame.size.height) / 2.0))];
    } else {
        [addPanel center];
    }

    [addPanel makeKeyAndOrderFront:nil];
    NSInteger response = [NSApp runModalForWindow:addPanel];

    // Copy the chosen title out: the popup dies with the panel below.
    NSString *chosen = nil;
    NSString *selectedTitle = [addGesturePopup titleOfSelectedItem];
    if (response == NSModalResponseOK && selectedTitle != nil)
        chosen = [NSString stringWithString:selectedTitle];

    addGesturePopup = nil; // owned by the panel's view hierarchy
    [addPanel orderOut:nil];
    [addPanel setDelegate:nil]; // no delegate callbacks during teardown
    [addPanel release]; // balanced alloc/release: temporary panel, not a singleton
    addPanel = nil;
    return chosen;
}

// Modal panel buttons, shared by the C4b add-mapping panel and the C5a
// add-application panel (tag 1 = Add, 0 = Cancel): both end the modal loop,
// the return code tells them apart.
- (void)modalPanelButton:(id)sender {
    [NSApp stopModalWithCode:([sender tag] == 1) ? NSModalResponseOK : NSModalResponseCancel];
}

// The modal panels (C4b add mapping, C5a add application, C6a shortcut
// capture) can still be closed with Cmd-W: treat any close as Cancel so the
// modal loop always terminates. Other windows keep the default behavior.
- (BOOL)windowShouldClose:(NSWindow *)window {
    if (window == addPanel || window == appPanel || window == shortcutPanel) {
        [NSApp stopModalWithCode:NSModalResponseCancel];
        return NO;
    }
    return YES;
}

// C5a "Other…" open panel filter (NSOpenSavePanelDelegate): enable .app
// bundles and directories — directories stay enabled so the user can still
// navigate into folders like /Applications/Utilities, and .app bundles are
// directories too; other files stay disabled. Only sent by our open panel.
// The post-selection checks in runAddApplicationPanelForDevice: remain the
// safety net if this delegate is ever not consulted.
- (BOOL)panel:(id)sender shouldEnableURL:(NSURL *)url {
    if (![sender isKindOfClass:[NSOpenPanel class]])
        return YES; // not our open panel: default behavior
    NSString *path = [url path];
    if (path == nil)
        return NO; // non-file URL
    BOOL isDirectory = NO;
    if ([[NSFileManager defaultManager] fileExistsAtPath:path isDirectory:&isDirectory] && isDirectory)
        return YES; // directories (including .app bundles) stay enabled
    return [[url pathExtension] isEqualToString:@"app"];
}

#pragma mark - Add application rule (C5a)

// Adds an application rule to the emitting tab's device (button tag 0/1/2,
// single action for all three tabs). Always enabled: no selection needed.
// Runs one modal panel to pick the application, then appends the new app dict
// at the END of the device array (the prefpane appends; apps are not sorted)
// through the usual C3 edit pattern.
- (IBAction)addApplication:(id)sender {
    int device = (int)[sender tag];
    NSOutlineView *outlineView = [self outlineViewForDevice:device];
    NSString *prefsKey = [self prefsKeyForDevice:device];
    if (outlineView == nil || prefsKey == nil)
        return;

    NSDictionary *choice = [self runAddApplicationPanelForDevice:device];
    if (choice == nil)
        return; // cancelled, unreadable bundle, or open panel cancelled
    NSString *name = [choice objectForKey:@"Application"];
    NSString *path = [choice objectForKey:@"Path"];

    // Re-read the tree after the modal loop (defensive, as in addCommand:).
    // A nil tree (device key missing from the plist) starts from empty.
    NSArray *commands = [self commandsForOutlineView:outlineView];
    if (commands == nil)
        commands = [NSArray array];

    // Guard: a duplicate name would overwrite the engine's map entry
    // (loadSettings2: optimize: keys the maps by application name).
    for (NSDictionary *app in commands) {
        if ([[app objectForKey:@"Application"] isEqualToString:name])
            return; // silent abort
    }

    // New app rule with an empty gesture list. This is legitimate: the engine
    // fallback (app -> "All Unassigned Gestures" -> "All Applications")
    // applies as-is; gestures are added later with the "+" button (C4b).
    NSMutableDictionary *newApp = [NSMutableDictionary dictionaryWithObjectsAndKeys:
                                   name, @"Application",
                                   path, @"Path",
                                   [NSMutableArray array], @"Gestures",
                                   nil];

    // Append on a deep mutable copy (see mutableCommandTreeCopy:).
    [[commands retain] autorelease]; // keep the old tree alive across the swap
    NSMutableArray *newCommands = [self mutableCommandTreeCopy:commands];
    if (newCommands == nil)
        return;
    [newCommands addObject:newApp];

    // Re-point BOTH the device global and the settings dict at the new tree
    // so they keep referencing the same objects, then persist.
    [self setCommands:newCommands forDevice:device];
    [settings setObject:newCommands forKey:prefsKey];
    [Settings setKey:prefsKey with:newCommands];

    // Hot-apply in memory: rebuilds the device maps read by the engine.
    // Do NOT use [Settings loadSettings]: stale cfprefsd cache (PORTING.md).
    [Settings loadSettings2:settings];

    // The app count changed: reloadDeviceOutlines refreshes every outline,
    // the "(aucune config)" placeholders and the mapping button states.
    [self reloadDeviceOutlines];
    [self expandDeviceOutlines];

    // Select the new app row and scroll it into view.
    NSInteger newRow = [outlineView rowForItem:[newCommands lastObject]];
    if (newRow >= 0) {
        [outlineView selectRowIndexes:[NSIndexSet indexSetWithIndex:newRow] byExtendingSelection:NO];
        [outlineView scrollRowToVisible:newRow];
    }
}

// Runs the modal "Add Application" panel (same pattern as the C4b add-mapping
// panel: single temporary NSPanel, runModalForWindow:, centered on the
// preferences window, Cancel/Add buttons with tags). The popup lists the
// candidate apps — "All Applications" first, then Finder, then every .app
// bundle of /Applications sorted case-insensitively by display name,
// excluding the names already
// present in the device tree, and "Other…" last (representedObject = nil
// marks it; each other item carries its path as representedObject). "Other…"
// runs an open panel to pick a .app bundle. Returns the chosen app as an
// {Application, Path} dict, or nil when the user cancels (or the chosen
// bundle is unreadable).
- (NSDictionary *)runAddApplicationPanelForDevice:(int)device {
    // Names already present in the device tree, excluded from the candidates
    // (a duplicate would overwrite the engine's map entry).
    NSMutableArray *existingNames = [NSMutableArray array];
    for (NSDictionary *app in [self commandsForOutlineView:[self outlineViewForDevice:device]]) {
        NSString *appName = [app objectForKey:@"Application"];
        if (appName != nil)
            [existingNames addObject:appName];
    }

    // Candidates: "All Applications" first (the engine fallback rule — the
    // only way to re-create it after deletion, since it is neither Finder nor
    // in /Applications; empty Path like the default trees), then Finder
    // (fixed name/path, like the prefpane), then the /Applications bundles
    // sorted case-insensitively by display name. Same exclusion rule for all:
    // names already present in the device tree are skipped.
    NSMutableArray *candidates = [NSMutableArray array];
    if (![existingNames containsObject:@"All Applications"])
        [candidates addObject:[NSDictionary dictionaryWithObjectsAndKeys:
                               @"All Applications", @"name",
                               @"", @"path",
                               nil]];
    if (![existingNames containsObject:@"Finder"])
        [candidates addObject:[NSDictionary dictionaryWithObjectsAndKeys:
                               @"Finder", @"name",
                               @"/System/Library/CoreServices/Finder.app", @"path",
                               nil]];
    NSMutableArray *apps = [NSMutableArray array];
    for (NSString *file in [[NSFileManager defaultManager] contentsOfDirectoryAtPath:@"/Applications" error:NULL]) {
        if (![[file pathExtension] isEqualToString:@"app"])
            continue;
        NSString *path = [@"/Applications" stringByAppendingPathComponent:file];
        NSString *name = PrefsAppDisplayName(path);
        if (name == nil)
            continue; // unreadable bundle: skip
        if ([existingNames containsObject:name])
            continue; // already in the tree
        [apps addObject:[NSDictionary dictionaryWithObjectsAndKeys:name, @"name", path, @"path", nil]];
    }
    [apps sortUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
        return [[a objectForKey:@"name"] caseInsensitiveCompare:[b objectForKey:@"name"]];
    }];
    [candidates addObjectsFromArray:apps];

    appPanel = [[NSPanel alloc] initWithContentRect:NSMakeRect(0, 0, 380, 130)
                                          styleMask:NSWindowStyleMaskTitled
                                            backing:NSBackingStoreBuffered
                                              defer:NO];
    [appPanel setTitle:[NSString stringWithFormat:@"Add Application — %@", [self deviceNameForDevice:device]]];
    [appPanel setReleasedWhenClosed:NO]; // released explicitly below
    [appPanel setDelegate:self]; // windowShouldClose: maps any close to Cancel

    NSView *content = [appPanel contentView];
    [content addSubview:PrefsLabel(@"Application:", NSMakeRect(20, 74, 80, 22))];

    appPopup = [[[NSPopUpButton alloc] initWithFrame:NSMakeRect(108, 72, 252, 26) pullsDown:NO] autorelease];
    for (NSDictionary *candidate in candidates) {
        [appPopup addItemWithTitle:[candidate objectForKey:@"name"]];
        [[appPopup lastItem] setRepresentedObject:[candidate objectForKey:@"path"]];
    }
    [appPopup addItemWithTitle:@"Other…"];
    [[appPopup lastItem] setRepresentedObject:nil]; // marker: run an open panel
    [content addSubview:appPopup];

    NSButton *cancelButton = [[[NSButton alloc] initWithFrame:NSMakeRect(172, 20, 90, 28)] autorelease];
    [cancelButton setTitle:@"Cancel"];
    [cancelButton setTag:0];
    [cancelButton setKeyEquivalent:@"\033"]; // Esc cancels
    [cancelButton setTarget:self];
    [cancelButton setAction:@selector(modalPanelButton:)];
    [content addSubview:cancelButton];

    NSButton *okButton = [[[NSButton alloc] initWithFrame:NSMakeRect(270, 20, 90, 28)] autorelease];
    [okButton setTitle:@"Add"];
    [okButton setKeyEquivalent:@"\r"]; // Return confirms (macOS default button)
    [okButton setTag:1];
    [okButton setTarget:self];
    [okButton setAction:@selector(modalPanelButton:)];
    [content addSubview:okButton];

    // Center the panel on the preferences window.
    NSWindow *prefsWindow = [self window];
    if (prefsWindow != nil) {
        NSRect prefsFrame = [prefsWindow frame];
        NSRect panelFrame = [appPanel frame];
        [appPanel setFrameOrigin:NSMakePoint(prefsFrame.origin.x + floor((prefsFrame.size.width - panelFrame.size.width) / 2.0),
                                             prefsFrame.origin.y + floor((prefsFrame.size.height - panelFrame.size.height) / 2.0))];
    } else {
        [appPanel center];
    }

    [appPanel makeKeyAndOrderFront:nil];
    NSInteger response = [NSApp runModalForWindow:appPanel];

    // Copy the selection out before the teardown: the popup dies with the
    // panel below.
    NSString *name = nil;
    NSString *path = nil;
    if (response == NSModalResponseOK) {
        NSString *selectedTitle = [appPopup titleOfSelectedItem];
        NSString *selectedPath = [[appPopup selectedItem] representedObject];
        if (selectedTitle != nil)
            name = [NSString stringWithString:selectedTitle];
        if (selectedPath != nil)
            path = [NSString stringWithString:selectedPath];
    }

    appPopup = nil; // owned by the panel's view hierarchy
    [appPanel orderOut:nil];
    [appPanel setDelegate:nil]; // no delegate callbacks during teardown
    [appPanel release]; // balanced alloc/release: temporary panel, not a singleton
    appPanel = nil;

    if (response != NSModalResponseOK || name == nil)
        return nil; // cancelled

    if (path == nil) {
        // "Other…": pick a .app bundle with an open panel. It runs after the
        // panel's modal loop ended, so no nested modal session; cancelling
        // aborts cleanly.
        NSOpenPanel *openPanel = [NSOpenPanel openPanel];
        // The macOS 27 SDK removed allowedFileExtensions: (and filtering with
        // UTType would require linking UniformTypeIdentifiers, out of scope
        // here): filter .app bundles through the open panel delegate instead
        // (panel:shouldEnableURL: below). The post-selection checks after
        // runModal remain the safety net.
        [openPanel setTreatsFilePackagesAsDirectories:NO]; // .app bundles shown as files
        [openPanel setCanChooseFiles:YES];
        [openPanel setCanChooseDirectories:NO]; // plain folders stay navigable, not choosable
        [openPanel setAllowsMultipleSelection:NO];
        [openPanel setDirectoryURL:[NSURL fileURLWithPath:@"/Applications" isDirectory:YES]];
        [openPanel setDelegate:self]; // panel:shouldEnableURL: enables .app bundles only
        if ([openPanel runModal] != NSModalResponseOK)
            return nil; // cancelled: nothing is added
        path = [[openPanel URL] path];
        if (![[path pathExtension] isEqualToString:@"app"])
            return nil; // not an application bundle (filter safety net)
        name = PrefsAppDisplayName(path);
        if (name == nil)
            return nil; // unreadable bundle
    }

    return [NSDictionary dictionaryWithObjectsAndKeys:name, @"Application", path, @"Path", nil];
}

#pragma mark - Restore defaults (C5c)

// Restores the default commands tree of the emitting tab's device (button
// tag 0/1/2, single action for all three tabs; always enabled). Asks for
// confirmation with a warning NSAlert sheet on the preferences window
// (prefpane pattern: "Restore default settings?" with OK/Cancel). On OK only,
// the device's commands array is replaced by the default tree; the general
// settings are NOT touched (per-tab restore, like the prefpane).
- (IBAction)restoreDefaults:(id)sender {
    int device = (int)[sender tag];
    NSOutlineView *outlineView = [self outlineViewForDevice:device];
    NSString *prefsKey = [self prefsKeyForDevice:device];
    NSWindow *window = [self window];
    if (outlineView == nil || prefsKey == nil || window == nil)
        return;

    NSAlert *alert = [[[NSAlert alloc] init] autorelease];
    [alert addButtonWithTitle:@"OK"];
    [alert addButtonWithTitle:@"Cancel"];
    [alert setMessageText:@"Restore default settings?"];
    [alert setInformativeText:[NSString stringWithFormat:@"Your current %@ settings will be deleted.", [self deviceNameForDevice:device]]];
    [alert setAlertStyle:NSAlertStyleWarning];
    [alert beginSheetModalForWindow:window completionHandler:^(NSModalResponse returnCode) {
        if (returnCode == NSAlertFirstButtonReturn) // OK only; Cancel changes nothing
            [self applyDefaultCommandsForDevice:device outlineView:outlineView prefsKey:prefsKey];
    }];
}

// Replaces the device's commands tree with the default one (C5c restore,
// called from the restoreDefaults: alert handler on OK only). Applies through
// the usual C3 edit pattern; only this device's commands array is touched.
- (void)applyDefaultCommandsForDevice:(int)device outlineView:(NSOutlineView *)outlineView prefsKey:(NSString *)prefsKey {
    NSArray *commands = [self commandsForOutlineView:outlineView];
    [[commands retain] autorelease]; // keep the old tree alive across the swap (nil-safe)

    NSArray *defaultTree = [Settings defaultCommandsForDevice:device];
    if (defaultTree == nil)
        return; // unknown device: nothing to restore
    // Mutable copy of the default tree: the plist round-trip guarantees
    // mutable containers (defaultCommandsForDevice: returns immutable ones).
    NSMutableArray *newCommands = [self mutableCommandTreeCopy:defaultTree];
    if (newCommands == nil)
        return;

    // Re-point BOTH the device global and the settings dict at the new tree
    // so they keep referencing the same objects, then persist.
    [self setCommands:newCommands forDevice:device];
    [settings setObject:newCommands forKey:prefsKey];
    [Settings setKey:prefsKey with:newCommands];

    // Hot-apply in memory: rebuilds the device maps read by the engine.
    // Do NOT use [Settings loadSettings]: stale cfprefsd cache (PORTING.md).
    [Settings loadSettings2:settings];

    // The whole tree changed: refresh every outline, the "(aucune config)"
    // placeholders and the button states; drop the selection (it may point
    // at rows that no longer exist).
    [self reloadDeviceOutlines];
    [self expandDeviceOutlines];
    [outlineView deselectAll:nil];
    [self updateMappingButtons];
}

#pragma mark - Keyboard shortcut capture (C6a)

// Runs the modal keyboard-shortcut capture panel for a gesture row (C6a):
// single temporary NSPanel (same pattern as the C4b/C5a panels — balanced
// alloc/release, runModalForWindow:, centered on the preferences window,
// setDelegate:self so windowShouldClose: maps Cmd-W to Cancel). The capture
// field is first responder at open. The Cancel/Save buttons use the shared
// modalPanelButton: action (tags 0/1) and deliberately have NO key
// equivalents, so the field can capture return (↩, keyCode 36) and escape
// (⎋, keyCode 53).
//
// While the field has focus it also consumes key equivalents
// (performKeyEquivalent:), so Cmd-W / Cmd-Q are CAPTURED like any other combo
// and never reach the menu: cancellation is then by clicking Cancel only.
// If focus has left the field, Cmd-W still reaches the menu and
// windowShouldClose: ends the modal loop cleanly (safety net).
//
// Returns an autoreleased {Command, ModifierFlags, KeyCode} dict (prefpane
// "shortcut" branch format), or nil when the user cancels or captured nothing.
//
// Known limitations — combos that CANNOT be captured because the OS handles
// them before the app sees them: Cmd-Tab and Cmd-` (application switching),
// Cmd-Space and Ctrl-Space (Spotlight / input sources), Ctrl-Arrow and
// Ctrl-Number (Mission Control, spaces), Fn-combined and media keys, and
// modifier-only presses. Cmd-Q only quits the app if focus has left the
// field. Capture happens through the responder chain only (no event tap),
// so it never interferes with the gesture engine's own taps.
- (NSDictionary *)runShortcutCapturePanelForGestureName:(NSString *)gestureName {
    shortcutPanel = [[NSPanel alloc] initWithContentRect:NSMakeRect(0, 0, 380, 150)
                                               styleMask:NSWindowStyleMaskTitled
                                                 backing:NSBackingStoreBuffered
                                                   defer:NO];
    [shortcutPanel setTitle:[NSString stringWithFormat:@"Keyboard Shortcut — %@", gestureName]];
    [shortcutPanel setReleasedWhenClosed:NO]; // released explicitly below
    [shortcutPanel setDelegate:self]; // windowShouldClose: maps any close to Cancel

    NSView *content = [shortcutPanel contentView];

    NSTextField *hintLabel = PrefsLabel(@"Press the key combination, then click Save.", NSMakeRect(20, 114, 340, 18));
    [hintLabel setAlignment:NSTextAlignmentLeft];
    [hintLabel setFont:[NSFont systemFontOfSize:[NSFont smallSystemFontSize]]];
    [content addSubview:hintLabel];

    shortcutField = [[[ShortcutCaptureField alloc] initWithFrame:NSMakeRect(20, 72, 340, 30)] autorelease];
    [content addSubview:shortcutField];

    NSButton *cancelButton = [[[NSButton alloc] initWithFrame:NSMakeRect(172, 20, 90, 28)] autorelease];
    [cancelButton setTitle:@"Cancel"];
    [cancelButton setTag:0];
    // Deliberately no keyEquivalent: Esc (⎋) must stay capturable by the field.
    [cancelButton setTarget:self];
    [cancelButton setAction:@selector(modalPanelButton:)];
    [content addSubview:cancelButton];

    NSButton *saveButton = [[[NSButton alloc] initWithFrame:NSMakeRect(270, 20, 90, 28)] autorelease];
    [saveButton setTitle:@"Save"];
    [saveButton setTag:1];
    // Deliberately no keyEquivalent: Return (↩) must stay capturable by the field.
    [saveButton setTarget:self];
    [saveButton setAction:@selector(modalPanelButton:)];
    [content addSubview:saveButton];

    // Center the panel on the preferences window.
    NSWindow *prefsWindow = [self window];
    if (prefsWindow != nil) {
        NSRect prefsFrame = [prefsWindow frame];
        NSRect panelFrame = [shortcutPanel frame];
        [shortcutPanel setFrameOrigin:NSMakePoint(prefsFrame.origin.x + floor((prefsFrame.size.width - panelFrame.size.width) / 2.0),
                                                 prefsFrame.origin.y + floor((prefsFrame.size.height - panelFrame.size.height) / 2.0))];
    } else {
        [shortcutPanel center];
    }

    [shortcutPanel makeKeyAndOrderFront:nil];
    [shortcutPanel makeFirstResponder:shortcutField]; // capture keys immediately
    NSInteger response = [NSApp runModalForWindow:shortcutPanel];

    // Read the capture out before the teardown: the field dies with the panel
    // below (the result dict retains the display string).
    NSDictionary *result = nil;
    if (response == NSModalResponseOK && [shortcutField hasCapture]) {
        result = [NSDictionary dictionaryWithObjectsAndKeys:
                  [shortcutField stringValue], @"Command",
                  [NSNumber numberWithUnsignedInteger:[shortcutField capturedModifierFlags]], @"ModifierFlags",
                  [NSNumber numberWithUnsignedShort:[shortcutField capturedKeyCode]], @"KeyCode",
                  nil];
    }

    shortcutField = nil; // owned by the panel's view hierarchy
    [shortcutPanel orderOut:nil];
    [shortcutPanel setDelegate:nil]; // no delegate callbacks during teardown
    [shortcutPanel release]; // balanced alloc/release: temporary panel, not a singleton
    shortcutPanel = nil;
    return result;
}

#pragma mark - Sync UI <-> globals

- (void)syncUIFromSettings {
    [swAll setState:enAll ? NSControlStateValueOn : NSControlStateValueOff];
    [swShowIcon setState:[[settings objectForKey:@"ShowIcon"] intValue] ? NSControlStateValueOn : NSControlStateValueOff];
    [sdClickSpeed setFloatValue:0.5f - clickSpeed];
    [sdSensitivity setFloatValue:stvt];
    [swCharRegTP setState:enCharRegTP ? NSControlStateValueOn : NSControlStateValueOff];
    [sdFingerSpacing setFloatValue:charRegIndexRingDistance];
    [loggingMode selectItemWithTag:logLevel];
    [self updateEnabledState];
}

- (void)updateEnabledState {
    // Mirrors prefpane -enUpdated: sliders are only meaningful when Jitouch is on.
    BOOL enabled = (enAll != 0);
    [sdClickSpeed setEnabled:enabled];
    [sdSensitivity setEnabled:enabled];
}

#pragma mark - Actions

- (IBAction)change:(id)sender {
    if (sender == swAll) {
        int value = ([sender state] == NSControlStateValueOn) ? 1 : 0;
        enAll = value;
        [settings setObject:@(value) forKey:@"enAll"];
        [Settings setKey:@"enAll" withInt:value];
        if (!enAll)
            turnOffGestures();
        [self updateEnabledState];
        [(JitouchAppDelegate *)[NSApp delegate] refreshMenu];
    } else if (sender == swShowIcon) {
        int value = ([sender state] == NSControlStateValueOn) ? 1 : 0;
        [settings setObject:@(value) forKey:@"ShowIcon"]; // refreshMenu reads the dict
        [Settings setKey:@"ShowIcon" withInt:value];
        [(JitouchAppDelegate *)[NSApp delegate] refreshMenu];
    } else if (sender == sdClickSpeed) {
        clickSpeed = 0.5f - [sender floatValue];
        [Settings setKey:@"ClickSpeed" with:@(clickSpeed)];
    } else if (sender == sdSensitivity) {
        stvt = [sender floatValue];
        [Settings setKey:@"Sensitivity" with:@(stvt)];
    } else if (sender == swCharRegTP) {
        enCharRegTP = ([sender state] == NSControlStateValueOn) ? 1 : 0;
        [settings setObject:@(enCharRegTP) forKey:@"enCharRegTP"];
        [Settings setKey:@"enCharRegTP" withInt:enCharRegTP];
    } else if (sender == sdFingerSpacing) {
        charRegIndexRingDistance = [sender floatValue];
        [Settings setKey:@"charRegIndexRingDistance" with:@(charRegIndexRingDistance)];
    } else if (sender == loggingMode) {
        logLevel = (int)[[sender selectedItem] tag];
        [Settings setKey:@"LogLevel" withInt:logLevel];
    }
    // Applies immediately: the gesture engine reads the globals directly.
    // Also keeps any open prefpane in sync (same as prefpane's noteSettingsUpdated).
    [Settings noteSettingsUpdated2];
}

#pragma mark - Show

// Expand application-level nodes by default so gestures are visible without clicking.
- (void)expandDeviceOutlines {
    for (NSOutlineView *ov in @[trackpadOutlineView, magicMouseOutlineView, recognitionOutlineView]) {
        for (id app in [self commandsForOutlineView:ov]) {
            [ov expandItem:app];
        }
    }
}

- (void)showWindow:(id)sender {
    if ([self window] == nil) { [self loadWindow]; } // initWithWindow:nil ne déclenche PAS loadWindow automatiquement → on force la création
    NSWindow *window = [self window];
    [self syncUIFromSettings];        // pick up changes possibly made via the prefpane
    [self reloadDeviceOutlines];      // refresh the read-only config trees (C2)
    [self updateSidebarSelection];    // UI-1: sync the sidebar row with the current tab
    [window makeKeyAndOrderFront:sender];
    [NSApp activateIgnoringOtherApps:YES];
    // Expand after the window is visible & laid out (async pour fiabiliser le rendu).
    dispatch_async(dispatch_get_main_queue(), ^{ [self expandDeviceOutlines]; });
}

@end
