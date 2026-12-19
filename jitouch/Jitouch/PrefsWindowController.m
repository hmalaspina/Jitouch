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

#import "PrefsWindowController.h"
#import "Settings.h"
#import "Gesture.h"
#import "JitouchAppDelegate.h"

// Slider ranges replicated from prefpane/Base.lproj/JitouchPref.xib
#define kClickSpeedSliderMin    0.1f    // XIB: min 0.1, max 0.4, 11 tick marks
#define kClickSpeedSliderMax    0.4f
#define kSensitivitySliderMin   4.0f    // XIB: min 4, max 10, 10 tick marks
#define kSensitivitySliderMax   10.0f
// Finger spacing: prefpane slider was 10..45 (value/100). Here a direct float
// range covering the default 0.33 and custom values (e.g. 0.15).
#define kFingerSpacingSliderMin 0.05f
#define kFingerSpacingSliderMax 0.6f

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

static NSButton *PrefsCheckbox(NSString *title, NSRect frame, id target, SEL action) {
    NSButton *button = [[[NSButton alloc] initWithFrame:frame] autorelease];
    [button setButtonType:NSButtonTypeSwitch];
    [button setTitle:title];
    [button setTarget:target];
    [button setAction:action];
    return button;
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

#pragma mark - Window / UI construction (programmatic, no XIB)

- (void)loadWindow {
    NSRect contentRect = NSMakeRect(0, 0, 780, 360);
    NSWindow *window = [[NSWindow alloc] initWithContentRect:contentRect
                                                  styleMask:(NSWindowStyleMaskTitled |
                                                             NSWindowStyleMaskClosable |
                                                             NSWindowStyleMaskMiniaturizable |
                                                             NSWindowStyleMaskResizable)
                                                    backing:NSBackingStoreBuffered
                                                      defer:NO];
    [window setTitle:@"Jitouch Preferences"];
    [window setMinSize:NSMakeSize(640, 360)];
    [window setReleasedWhenClosed:NO]; // singleton: window stays alive when closed
    [window center];
    [self setWindow:window];
    // Intentionally not released (MRC singleton, see header note).

    NSView *contentView = [window contentView];

    // Tab view — extensible: more tabs can be added in Phase B.
    mainTabView = [[[NSTabView alloc] initWithFrame:NSInsetRect([contentView bounds], 10, 10)] autorelease];
    [mainTabView setAutoresizingMask:NSViewWidthSizable | NSViewHeightSizable];
    [mainTabView setTabViewType:NSTopTabsBezelBorder];
    [contentView addSubview:mainTabView];

    NSTabViewItem *generalItem = [[[NSTabViewItem alloc] initWithIdentifier:@"General"] autorelease];
    [generalItem setLabel:@"General"];
    NSView *generalView = [[[NSView alloc] initWithFrame:NSMakeRect(0, 0, 440, 300)] autorelease];
    [generalItem setView:generalView];
    [mainTabView addTabViewItem:generalItem];

    [self buildGeneralTab:generalView];

    // Device tabs (Phase B, C2): read-only config trees fed by the Settings globals.
    trackpadOutlineView = [self addDeviceTabWithLabel:@"Trackpad" placeholder:&trackpadPlaceholder];
    magicMouseOutlineView = [self addDeviceTabWithLabel:@"Magic Mouse" placeholder:&magicMousePlaceholder];
    recognitionOutlineView = [self addDeviceTabWithLabel:@"Recognition" placeholder:&recognitionPlaceholder];

    [self syncUIFromSettings];
}

- (void)buildGeneralTab:(NSView *)view {
    // Enable (segmented Off/On) — prefpane scAll
    [view addSubview:PrefsLabel(@"Enable:", NSMakeRect(20, 258, 130, 22))];
    scAll = [[[NSSegmentedControl alloc] initWithFrame:NSMakeRect(160, 256, 90, 24)] autorelease];
    [scAll setSegmentCount:2];
    [scAll setLabel:@"Off" forSegment:0];
    [scAll setLabel:@"On" forSegment:1];
    [scAll setTrackingMode:NSSegmentSwitchTrackingSelectOne];
    [scAll setTarget:self];
    [scAll setAction:@selector(change:)];
    [view addSubview:scAll];

    // Show menu bar icon — prefpane cbShowIcon
    cbShowIcon = PrefsCheckbox(@"Show menu bar icon", NSMakeRect(20, 218, 400, 22), self, @selector(change:));
    [view addSubview:cbShowIcon];

    // Click speed — prefpane sdClickSpeed (slider = 0.5 - clickSpeed)
    [view addSubview:PrefsLabel(@"Click speed:", NSMakeRect(20, 180, 130, 22))];
    sdClickSpeed = PrefsSlider(NSMakeRect(160, 178, 200, 25),
                               kClickSpeedSliderMin, kClickSpeedSliderMax, 11, self, @selector(change:));
    [sdClickSpeed setAllowsTickMarkValuesOnly:YES];
    [view addSubview:sdClickSpeed];

    // Sensitivity — prefpane sdSensitivity (slider = stvt, direct)
    [view addSubview:PrefsLabel(@"Sensitivity:", NSMakeRect(20, 142, 130, 22))];
    sdSensitivity = PrefsSlider(NSMakeRect(160, 140, 200, 25),
                                kSensitivitySliderMin, kSensitivitySliderMax, 10, self, @selector(change:));
    [sdSensitivity setAllowsTickMarkValuesOnly:YES];
    [view addSubview:sdSensitivity];

    // Character recognition (trackpad) — prefpane cbTrackpad
    cbCharRegTP = PrefsCheckbox(@"Character recognition (trackpad)", NSMakeRect(20, 102, 400, 22), self, @selector(change:));
    [view addSubview:cbCharRegTP];

    // Finger spacing (index-ring distance) — prefpane indexRing
    [view addSubview:PrefsLabel(@"Finger spacing:", NSMakeRect(20, 64, 130, 22))];
    sdFingerSpacing = PrefsSlider(NSMakeRect(160, 62, 200, 25),
                                  kFingerSpacingSliderMin, kFingerSpacingSliderMax, 0, self, @selector(change:));
    [view addSubview:sdFingerSpacing];

    // Log level — prefpane loggingMode (tags -1, 0, 1, 2, 3)
    [view addSubview:PrefsLabel(@"Log level:", NSMakeRect(20, 24, 130, 22))];
    loggingMode = [[[NSPopUpButton alloc] initWithFrame:NSMakeRect(160, 22, 130, 26) pullsDown:NO] autorelease];
    [loggingMode addItemsWithTitles:@[@"Error", @"Default", @"Info", @"Debug", @"Trace"]];
    [[loggingMode itemAtIndex:0] setTag:-1];
    [[loggingMode itemAtIndex:1] setTag:0];
    [[loggingMode itemAtIndex:2] setTag:1];
    [[loggingMode itemAtIndex:3] setTag:2];
    [[loggingMode itemAtIndex:4] setTag:3];
    [loggingMode setTarget:self];
    [loggingMode setAction:@selector(change:)];
    [view addSubview:loggingMode];
}

#pragma mark - Device tabs (Phase B, C2): read-only config trees

// Adds a tab with an NSOutlineView (2 levels: applications -> gestures).
// Returns the outline view (autoreleased, retained by the view hierarchy);
// the "(aucune config)" placeholder label is returned via placeholderOut.
- (NSOutlineView *)addDeviceTabWithLabel:(NSString *)label placeholder:(NSTextField **)placeholderOut {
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
    [outline addTableColumn:gestureCol];

    NSTableColumn *commandCol = [[[NSTableColumn alloc] initWithIdentifier:@"Command"] autorelease];
    [[commandCol headerCell] setStringValue:@"Command"];
    [commandCol setWidth:150];
    [commandCol setResizingMask:NSTableColumnUserResizingMask];
    [outline addTableColumn:commandCol];

    NSTableColumn *enableCol = [[[NSTableColumn alloc] initWithIdentifier:@"Enable"] autorelease];
    [[enableCol headerCell] setStringValue:@"Enable"];
    [enableCol setWidth:50];
    [enableCol setMinWidth:40];
    [enableCol setResizingMask:NSTableColumnUserResizingMask];
    NSButtonCell *enableCell = [[[NSButtonCell alloc] init] autorelease];
    [enableCell setButtonType:NSButtonTypeSwitch];
    [enableCell setTitle:@""];
    [enableCell setAllowsMixedState:YES]; // app-level rows can show the mixed state
    [enableCol setDataCell:enableCell];
    [outline addTableColumn:enableCol];

    [outline setOutlineTableColumn:gestureCol];
    [outline setDataSource:self];
    // Read-only: no setObjectValue:forTableColumn:byItem: is implemented,
    // so checkbox clicks are never persisted.
    [scroll setDocumentView:outline];
    [view addSubview:scroll];

    NSTextField *placeholder = PrefsLabel(@"(aucune config)", NSMakeRect(10, 140, 420, 22));
    [placeholder setAlignment:NSCenterTextAlignment];
    [placeholder setHidden:YES];
    [view addSubview:placeholder];
    if (placeholderOut) *placeholderOut = placeholder;

    return outline;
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
}

#pragma mark - NSOutlineViewDataSource (read-only)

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
        return isApp ? nil : [item objectForKey:@"Command"];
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

#pragma mark - Sync UI <-> globals

- (void)syncUIFromSettings {
    [scAll setSelectedSegment:enAll ? 1 : 0];
    [cbShowIcon setState:[[settings objectForKey:@"ShowIcon"] intValue] ? NSControlStateValueOn : NSControlStateValueOff];
    [sdClickSpeed setFloatValue:0.5f - clickSpeed];
    [sdSensitivity setFloatValue:stvt];
    [cbCharRegTP setState:enCharRegTP ? NSControlStateValueOn : NSControlStateValueOff];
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
    if (sender == scAll) {
        int value = (int)[sender selectedSegment];
        enAll = value;
        [settings setObject:@(value) forKey:@"enAll"];
        [Settings setKey:@"enAll" withInt:value];
        if (!enAll)
            turnOffGestures();
        [self updateEnabledState];
        [(JitouchAppDelegate *)[NSApp delegate] refreshMenu];
    } else if (sender == cbShowIcon) {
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
    } else if (sender == cbCharRegTP) {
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
    [window makeKeyAndOrderFront:sender];
    [NSApp activateIgnoringOtherApps:YES];
    // Expand after the window is visible & laid out (async pour fiabiliser le rendu).
    dispatch_async(dispatch_get_main_queue(), ^{ [self expandDeviceOutlines]; });
}

@end
