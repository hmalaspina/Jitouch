//
//  PrefsWindowController.m
//  Jitouch
//
//  In-app preferences window (Phase A).
//  Control <-> setting mappings replicate the prefpane
//  (see prefpane/JitouchPref.m 'change:' / 'mainViewDidLoad' and Base.lproj/JitouchPref.xib).
//
//  MRC (non-ARC): controls are autoreleased then retained by the view hierarchy.
//  The controller retains its window across close and reopen.
//

#import "PrefsWindowController.h"
#import <ServiceManagement/ServiceManagement.h>
#import <ApplicationServices/ApplicationServices.h>
#import "Settings.h"
#import "GestureCatalog.h"
#import "../../prefpane/GesturePreviewView.h"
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
#define kSidebarWidth          214.0f
#define kPaneInset             24.0f
#define kCardCornerRadius      13.0f
#define kCardPadY              2.0f
#define kCardRowHeight         42.0f
#define kAccessibilityRowHeight 78.0f
#define kRowInset              14.0f
#define kEndCaptionWidth       34.0f
#define kSectionHeaderHeight   18.0f
#define kSectionHeaderGap      8.0f
#define kSectionGap            20.0f
#define kColumnTopInset        16.0f
#define kSliderLeftX           196.0f
#define kSliderHeight          22.0f
#define kPopupWidth            112.0f
#define kPopupHeight           22.0f
#define kCaptionGap            8.0f
#define kCaptionFontSize       11.0f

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

#pragma mark - Navigation

// Keep the view-based source list separate from the gesture outlines.
@interface PrefsSidebarController : NSViewController <NSTableViewDataSource, NSTableViewDelegate>
@property (nonatomic, assign) NSTabView *tabs;
@end

@implementation PrefsSidebarController

- (void)loadView {
    NSView *root = [[[NSView alloc] initWithFrame:NSMakeRect(0, 0, kSidebarWidth, 600)] autorelease];
    self.view = root;
    NSScrollView *scroll = [[[NSScrollView alloc] initWithFrame:root.bounds] autorelease];
    scroll.drawsBackground = NO;
    scroll.translatesAutoresizingMaskIntoConstraints = NO;
    scroll.automaticallyAdjustsContentInsets = NO;
    [root addSubview:scroll];
    [NSLayoutConstraint activateConstraints:@[
        [scroll.topAnchor constraintEqualToAnchor:root.safeAreaLayoutGuide.topAnchor constant:12],
        [scroll.leadingAnchor constraintEqualToAnchor:root.leadingAnchor],
        [scroll.trailingAnchor constraintEqualToAnchor:root.trailingAnchor],
        [scroll.bottomAnchor constraintEqualToAnchor:root.bottomAnchor]
    ]];

    NSTableView *list = [[[NSTableView alloc] initWithFrame:scroll.bounds] autorelease];
    list.headerView = nil;
    list.style = NSTableViewStyleSourceList;
    list.backgroundColor = NSColor.clearColor;
    list.rowHeight = 36;
    list.allowsEmptySelection = NO;
    NSTableColumn *column = [[[NSTableColumn alloc] initWithIdentifier:@"Section"] autorelease];
    column.width = NSWidth(list.bounds);
    [list addTableColumn:column];
    scroll.documentView = list;
    // A nonempty source list can select row zero during its first reload.
    // Restore the saved selection before accepting selection notifications.
    NSInteger selected = [self.tabs indexOfTabViewItem:self.tabs.selectedTabViewItem];
    list.dataSource = self;
    [list reloadData];
    [list selectRowIndexes:[NSIndexSet indexSetWithIndex:selected] byExtendingSelection:NO];
    list.delegate = self;
}

- (NSInteger)numberOfRowsInTableView:(NSTableView *)tableView {
    return self.tabs.numberOfTabViewItems;
}

- (NSView *)tableView:(NSTableView *)tableView viewForTableColumn:(NSTableColumn *)column row:(NSInteger)row {
    NSArray *symbols = @[@"gearshape.fill", @"rectangle.and.hand.point.up.left", @"magicmouse.fill", @"pencil.and.outline", @"info.circle.fill"];
    NSArray *colors = @[NSColor.systemGrayColor, NSColor.systemBlueColor, NSColor.systemTealColor, NSColor.systemPurpleColor, NSColor.systemIndigoColor];
    NSTableCellView *cell = [[[NSTableCellView alloc] initWithFrame:NSMakeRect(0, 0, column.width, tableView.rowHeight)] autorelease];
    NSImageView *icon = [NSImageView imageViewWithImage:[NSImage imageWithSystemSymbolName:symbols[row] accessibilityDescription:nil]];
    icon.symbolConfiguration = [NSImageSymbolConfiguration configurationWithPointSize:12 weight:NSFontWeightMedium];
    icon.contentTintColor = NSColor.whiteColor;
    icon.wantsLayer = YES;
    icon.layer.backgroundColor = [colors[row] CGColor];
    icon.layer.cornerRadius = 5;
    icon.frame = NSMakeRect(2, 7, 22, 22);
    icon.autoresizingMask = NSViewMinYMargin | NSViewMaxYMargin;
    [cell addSubview:icon];
    NSTextField *label = [NSTextField labelWithString:[self.tabs tabViewItemAtIndex:row].label];
    label.font = [NSFont systemFontOfSize:13 weight:NSFontWeightMedium];
    [label sizeToFit];
    [label setFrameOrigin:NSMakePoint(31, floor((tableView.rowHeight - NSHeight(label.frame)) / 2))];
    label.autoresizingMask = NSViewMinYMargin | NSViewMaxYMargin;
    [cell addSubview:label];
    cell.textField = label;
    return cell;
}

- (void)tableViewSelectionDidChange:(NSNotification *)notification {
    NSTableView *list = notification.object;
    if (list.selectedRow < 0) return;
    [self.tabs selectTabViewItemAtIndex:list.selectedRow];
    self.view.window.title = self.tabs.selectedTabViewItem.label;
    NSString *identifier = self.tabs.selectedTabViewItem.identifier;
    if (![settings[@"LastTab"] isEqual:identifier]) [Settings setKey:@"LastTab" with:identifier];
}

@end

static NSString *const PrefsOpenFileCommand = @"Open File...";
static NSString *const PrefsOpenWebsiteCommand = @"Open Website...";
static const NSInteger PrefsTargetTag = 1001;

static NSString *PrefsFileTitle(NSString *path) {
    return [NSString stringWithFormat:@"Open \"%@\"", path.lastPathComponent];
}

// Each device keeps its own menu of built-in actions and captured shortcuts.
// Popups take a copy so selecting a command only changes that gesture.
@interface PrefsCommandColumn : NSTableColumn
@property (nonatomic, retain) NSMenu *commands;
@end

@implementation PrefsCommandColumn
- (void)dealloc {
    [_commands release];
    [super dealloc];
}
@end

@interface PrefsGestureRow : NSTableRowView
@property (nonatomic) BOOL applicationRow;
@end

@implementation PrefsGestureRow
- (void)drawBackgroundInRect:(NSRect)dirtyRect {
    [super drawBackgroundInRect:dirtyRect];
    if (self.applicationRow) {
        [[NSColor.labelColor colorWithAlphaComponent:0.055] setFill];
        [[NSBezierPath bezierPathWithRoundedRect:NSInsetRect(self.bounds, 0, 2) xRadius:10 yRadius:10] fill];
    } else {
        [NSColor.separatorColor setFill];
        NSRectFillUsingOperation(NSMakeRect(14, NSMaxY(self.bounds) - 0.5,
                                            MAX(0, NSWidth(self.bounds) - 28), 0.5),
                                 NSCompositingOperationSourceOver);
    }
}
@end

@interface PrefsCard : NSView
@end

@implementation PrefsCard
- (void)drawRect:(NSRect)dirtyRect {
    [[NSColor.labelColor colorWithAlphaComponent:0.05] setFill];
    [[NSBezierPath bezierPathWithRoundedRect:self.bounds xRadius:kCardCornerRadius yRadius:kCardCornerRadius] fill];
}
@end

// Apply Jitouch preferences to the shared preview without linking the old settings model.
@interface PrefsGesturePreview : GesturePreviewView
@property (nonatomic, assign) NSTextField *hintLabel;
@property (nonatomic, assign) NSTextField *fallbackLabel; // owned by the Add Mapping panel
- (void)showGesture:(NSString *)name device:(int)device;
- (void)selectionChanged:(NSPopUpButton *)popup;
@end

@implementation PrefsGesturePreview
- (void)showGesture:(NSString *)name device:(int)deviceID {
    self.handed = deviceID == MAGICMOUSE ? enMMHanded : deviceID == TRACKPAD ? enHanded : 0;
    if (deviceID == CHARRECOGNITION) {
        // The two-finger recognizer requires spacing above the preference and below 0.65.
        self.drawingSpacing = enOneDrawing && !enTwoDrawing ? 0 : fmin(0.625, fmax(0.2, charRegIndexRingDistance + 0.05));
    }
    // Imported preferences can contain names outside the preview's selector vocabulary.
    if (!name || ![[GestureCatalog gesturesForDevice:deviceID] containsObject:name])
        name = nil;
    [self create:name forDevice:deviceID];
    self.hidden = !self.hasAnimation;
    self.fallbackLabel.hidden = self.hasAnimation;
    if (self.hasAnimation)
        [self startTimer];
    else
        [self stopTimer];
}

- (void)selectionChanged:(NSPopUpButton *)popup {
    NSString *name = popup.titleOfSelectedItem;
    [self showGesture:name device:(int)popup.tag];
    NSString *fixed = [GestureCatalog fixedCommandForGesture:name device:(int)popup.tag];
    if ([name isEqual:@"Four-Swipe-Left"] || [name isEqual:@"Four-Swipe-Right"])
        self.hintLabel.stringValue = @"If macOS intercepts this swipe, change “Swipe between full-screen apps” in Trackpad → More Gestures.";
    else
        self.hintLabel.stringValue = fixed ? [NSString stringWithFormat:@"This gesture sets the command to “%@”.", fixed] : @"";
}
@end

@interface GestureNameCell : NSTableCellView {
    NSPopover *previewPopover;
}
@end

@implementation GestureNameCell
- (id)initWithFrame:(NSRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        NSTrackingAreaOptions options = NSTrackingMouseEnteredAndExited | NSTrackingActiveInKeyWindow | NSTrackingInVisibleRect;
        NSTrackingArea *area = [[NSTrackingArea alloc] initWithRect:NSZeroRect options:options owner:self userInfo:nil];
        [self addTrackingArea:area];
        [area release];
    }
    return self;
}

- (void)mouseEntered:(NSEvent *)event {
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(windowResignedKey:)
                                               name:NSWindowDidResignKeyNotification object:self.window];
    [self performSelector:@selector(showPreview) withObject:nil afterDelay:0.2];
}

- (void)showPreview {
    if (previewPopover || !self.window.visible || NSIsEmptyRect(self.visibleRect)) return;
    int device = (int)self.textField.tag;
    PrefsGesturePreview *preview = [[[PrefsGesturePreview alloc] initWithDevice:device] autorelease];
    [preview showGesture:self.textField.stringValue device:device];
    if (!preview.hasAnimation) return;

    NSViewController *controller = [[[NSViewController alloc] init] autorelease];
    controller.view = preview;
    previewPopover = [[NSPopover alloc] init];
    previewPopover.animates = NO;
    previewPopover.contentViewController = controller;
    [previewPopover showRelativeToRect:self.visibleRect ofView:self preferredEdge:NSMinXEdge];
}

- (void)hidePreview {
    [NSNotificationCenter.defaultCenter removeObserver:self name:NSWindowDidResignKeyNotification object:self.window];
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(showPreview) object:nil];
    [(GesturePreviewView *)previewPopover.contentViewController.view stopTimer];
    [previewPopover close];
    [previewPopover release];
    previewPopover = nil;
}

- (void)windowResignedKey:(NSNotification *)notification {
    [self hidePreview];
}

- (void)mouseExited:(NSEvent *)event {
    [self hidePreview];
}

- (void)viewWillMoveToWindow:(NSWindow *)window {
    [self hidePreview];
    [super viewWillMoveToWindow:window];
}

- (void)prepareForReuse {
    [self hidePreview];
    [super prepareForReuse];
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

static NSSwitch *PrefsSwitch(CGFloat rightEdgeX, CGFloat centerY, id target, SEL action) {
    NSSwitch *sw = [[[NSSwitch alloc] initWithFrame:NSZeroRect] autorelease];
    [sw setPrefersCompactControlSizeMetrics:YES];
    [sw sizeToFit];
    NSRect frame = [sw frame];
    frame.origin.x = rightEdgeX - frame.size.width;
    frame.origin.y = centerY - floor(frame.size.height / 2.0);
    [sw setFrame:frame];
    [sw setTarget:target];
    [sw setAction:action];
    return sw;
}

static NSTextField *PrefsHeaderLabel(NSString *title, NSRect frame) {
    NSTextField *label = [NSTextField labelWithString:title];
    label.font = [NSFont systemFontOfSize:13 weight:NSFontWeightSemibold];
    label.frame = frame;
    label.autoresizingMask = NSViewWidthSizable;
    return label;
}

static NSView *PrefsCardView(NSRect frame) {
    PrefsCard *card = [[[PrefsCard alloc] initWithFrame:frame] autorelease];
    card.autoresizingMask = NSViewWidthSizable;
    return card;
}

static NSView *PrefsRowSeparator(NSRect frame) {
    NSBox *separator = [[[NSBox alloc] initWithFrame:frame] autorelease];
    separator.boxType = NSBoxSeparator;
    separator.autoresizingMask = NSViewWidthSizable;
    return separator;
}

static CGFloat PrefsCaptionWidth(NSString *text) {
    NSFont *font = [NSFont systemFontOfSize:kCaptionFontSize];
    return ceil([text sizeWithAttributes:@{NSFontAttributeName: font}].width) + 4;
}

static NSTextField *PrefsCaptionLabel(NSString *text, NSRect frame, NSTextAlignment alignment) {
    NSTextField *label = [[[NSTextField alloc] initWithFrame:frame] autorelease];
    [label setStringValue:text];
    [label setBezeled:NO];
    [label setDrawsBackground:NO];
    [label setEditable:NO];
    [label setSelectable:NO];
    [label setAlignment:alignment];
    [label setFont:[NSFont systemFontOfSize:kCaptionFontSize]];
    [label setTextColor:[NSColor secondaryLabelColor]];
    [label setAutoresizingMask:NSViewMinXMargin];
    return label;
}

static NSTextField *PrefsRowLabel(NSString *title, CGFloat x, CGFloat centerY) {
    NSTextField *label = [NSTextField labelWithString:title];
    label.font = [NSFont systemFontOfSize:13];
    [label sizeToFit];
    [label setFrameOrigin:NSMakePoint(x, round(centerY - NSHeight(label.frame) / 2))];
    return label;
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

- (void)dealloc {
    [deviceControls release];
    [super dealloc];
}

- (void)loadWindow {
    NSRect contentRect = NSMakeRect(0, 0, 796, 580 + kAccessibilityRowHeight);
    NSWindow *window = [[NSWindow alloc] initWithContentRect:contentRect
                                                  styleMask:(NSWindowStyleMaskTitled |
                                                             NSWindowStyleMaskClosable |
                                                             NSWindowStyleMaskMiniaturizable |
                                                             NSWindowStyleMaskResizable |
                                                             NSWindowStyleMaskFullSizeContentView)
                                                    backing:NSBackingStoreBuffered
                                                      defer:NO];
    window.releasedWhenClosed = NO;
    window.delegate = self;
    window.hidesOnDeactivate = NO;
    window.title = @"General";
    window.toolbarStyle = NSWindowToolbarStyleUnifiedCompact;
    window.toolbar = [[[NSToolbar alloc] initWithIdentifier:@"JitouchSettings"] autorelease];
    window.titlebarAppearsTransparent = YES;
    window.titlebarSeparatorStyle = NSTitlebarSeparatorStyleNone;
    window.contentMinSize = NSMakeSize(700, 560 + kAccessibilityRowHeight);
    [self setWindow:window];
    [window release];

    NSViewController *detail = [[[NSViewController alloc] init] autorelease];
    detail.view = [[[NSView alloc] initWithFrame:NSMakeRect(0, 0, NSWidth(contentRect) - kSidebarWidth, NSHeight(contentRect))] autorelease];
    mainTabView = [[[NSTabView alloc] initWithFrame:detail.view.bounds] autorelease];
    mainTabView.tabViewType = NSNoTabsNoBorder;
    mainTabView.drawsBackground = NO;
    mainTabView.translatesAutoresizingMaskIntoConstraints = NO;
    [detail.view addSubview:mainTabView];
    NSLayoutGuide *area = detail.view.safeAreaLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [mainTabView.topAnchor constraintEqualToAnchor:area.topAnchor],
        [mainTabView.bottomAnchor constraintEqualToAnchor:area.bottomAnchor],
        [mainTabView.leadingAnchor constraintEqualToAnchor:area.leadingAnchor],
        [mainTabView.trailingAnchor constraintEqualToAnchor:area.trailingAnchor]
    ]];

    NSTabViewItem *generalItem = [[[NSTabViewItem alloc] initWithIdentifier:@"General"] autorelease];
    [generalItem setLabel:@"General"];
    NSView *generalView = [[[NSView alloc] initWithFrame:mainTabView.bounds] autorelease];
    [generalView setAutoresizingMask:NSViewWidthSizable | NSViewHeightSizable]; // remplit l'onglet
    [generalItem setView:generalView];
    [mainTabView addTabViewItem:generalItem];

    [self buildGeneralTab:generalView];

    deviceControls = [[NSMutableDictionary alloc] init];
    // Device tabs (Phase B/C3): config trees fed by the Settings globals.
    // Gesture rows are editable (Command popup, Enable switch).
    // C4a/C4b/C5a/C5c: each tab also gets a bottom button bar with "+" (add
    // mapping), "−" (remove mapping/app rule), "+ App" (add application rule)
    // and "Defaults" (restore device defaults) buttons, tagged with their
    // device.
    trackpadOutlineView = [self addDeviceTabWithLabel:@"Trackpad" device:TRACKPAD placeholder:&trackpadPlaceholder addButton:&trackpadAddButton removeButton:&trackpadRemoveButton addAppButton:&trackpadAddAppButton defaultsButton:&trackpadDefaultsButton];
    magicMouseOutlineView = [self addDeviceTabWithLabel:@"Magic Mouse" device:MAGICMOUSE placeholder:&magicMousePlaceholder addButton:&magicMouseAddButton removeButton:&magicMouseRemoveButton addAppButton:&magicMouseAddAppButton defaultsButton:&magicMouseDefaultsButton];
    recognitionOutlineView = [self addDeviceTabWithLabel:@"Recognition" device:CHARRECOGNITION placeholder:&recognitionPlaceholder addButton:&recognitionAddButton removeButton:&recognitionRemoveButton addAppButton:&recognitionAddAppButton defaultsButton:&recognitionDefaultsButton];

    [self addAboutTab];
    NSString *lastTab = settings[@"LastTab"];
    if ([lastTab isEqual:@"Characters"]) lastTab = @"Recognition";
    NSInteger index = [mainTabView indexOfTabViewItemWithIdentifier:lastTab ?: @"General"];
    [mainTabView selectTabViewItemAtIndex:index == NSNotFound ? 0 : index];
    window.title = mainTabView.selectedTabViewItem.label;
    PrefsSidebarController *sidebar = [[[PrefsSidebarController alloc] init] autorelease];
    sidebar.tabs = mainTabView;
    NSSplitViewController *split = [[[NSSplitViewController alloc] init] autorelease];
    split.splitView.vertical = YES;
    NSSplitViewItem *navigation = [NSSplitViewItem sidebarWithViewController:sidebar];
    navigation.canCollapse = NO;
    navigation.minimumThickness = kSidebarWidth;
    navigation.maximumThickness = kSidebarWidth;
    [split addSplitViewItem:navigation];
    [split addSplitViewItem:[NSSplitViewItem splitViewItemWithViewController:detail]];
    window.contentViewController = split;
    [window setContentSize:contentRect.size];
    [window center];
    [self syncUIFromSettings];
}

- (void)addAboutTab {
    NSTabViewItem *item = [[[NSTabViewItem alloc] initWithIdentifier:@"About"] autorelease];
    item.label = @"About";
    NSView *view = [[[NSView alloc] initWithFrame:mainTabView.bounds] autorelease];
    item.view = view;
    [mainTabView addTabViewItem:item];

    NSImageView *icon = [NSImageView imageViewWithImage:NSApp.applicationIconImage];
    icon.imageScaling = NSImageScaleProportionallyUpOrDown;
    [icon.widthAnchor constraintEqualToConstant:96].active = YES;
    [icon.heightAnchor constraintEqualToConstant:96].active = YES;
    NSTextField *title = [NSTextField labelWithString:@"Jitouch"];
    title.font = [NSFont boldSystemFontOfSize:22];
    NSString *version = [NSBundle.mainBundle objectForInfoDictionaryKey:@"CFBundleShortVersionString"];
    NSTextField *build = [NSTextField labelWithString:version ? [@"Version " stringByAppendingString:version] : @""];
    build.textColor = NSColor.secondaryLabelColor;
    NSTextField *credits = [NSTextField labelWithString:
        @"Supasorn Suwajanakorn · Sukolsak Sakshuwong · Aaron Kollasch\n"
         "Wei-Lung Dustin Tseng · Pakawat Phalitnonkiat · Matthew Green\n"
         "Benedikt Greipl · Glenn Hessel · Bob Madsen"];
    credits.alignment = NSTextAlignmentCenter;
    credits.font = [NSFont systemFontOfSize:12];
    NSTextField *site = [NSTextField labelWithAttributedString:[[[NSAttributedString alloc]
        initWithString:@"www.jitouch.com" attributes:@{NSLinkAttributeName:[NSURL URLWithString:@"https://www.jitouch.com/"]}] autorelease]];
    site.selectable = YES;
    NSStackView *stack = [NSStackView stackViewWithViews:@[icon, title, build, credits, site]];
    stack.orientation = NSUserInterfaceLayoutOrientationVertical;
    stack.alignment = NSLayoutAttributeCenterX;
    stack.spacing = 12;
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    [view addSubview:stack];
    [stack.centerXAnchor constraintEqualToAnchor:view.centerXAnchor].active = YES;
    [stack.centerYAnchor constraintEqualToAnchor:view.centerYAnchor].active = YES;
}

#pragma mark - General tab cards (UI-2, System Settings / Liquid Glass style)

// Bottom-up Y of a row inside a card (row 0 = top row).
- (CGFloat)cardRowBottomForIndex:(NSInteger)index cardHeight:(CGFloat)cardH {
    return cardH - kCardPadY - (index + 1) * kCardRowHeight;
}

// Bottom-up Y of the hairline separator ABOVE row `index` (index >= 1).
- (CGFloat)cardSeparatorYForRowIndex:(NSInteger)index cardHeight:(CGFloat)cardH {
    return cardH - kCardPadY - index * kCardRowHeight;
}

// Adds the left-aligned row label (sized to its text, glued to the card's
// left edge) and, for rows after the first, the hairline separator above it.
- (void)addRowLabel:(NSString *)title toCard:(NSView *)card rowIndex:(NSInteger)index cardHeight:(CGFloat)cardH {
    CGFloat centerY = [self cardRowBottomForIndex:index cardHeight:cardH] + kCardRowHeight / 2.0;
    [card addSubview:PrefsRowLabel(title, kRowInset, centerY)];
    if (index > 0)
        [card addSubview:PrefsRowSeparator(NSMakeRect(kRowInset, [self cardSeparatorYForRowIndex:index cardHeight:cardH], [card bounds].size.width - 2 * kRowInset, 1))];
}

// Adds a "label left + NSSwitch right" row. Returns the switch (autoreleased,
// owned by the card hierarchy); the caller assigns the ivar.
- (NSSwitch *)addSwitchRowToCard:(NSView *)card title:(NSString *)title rowIndex:(NSInteger)index cardHeight:(CGFloat)cardH {
    [self addRowLabel:title toCard:card rowIndex:index cardHeight:cardH];
    CGFloat centerY = [self cardRowBottomForIndex:index cardHeight:cardH] + kCardRowHeight / 2.0;
    NSSwitch *sw = PrefsSwitch([card bounds].size.width - kRowInset, centerY, self, @selector(change:));
    [sw setAutoresizingMask:NSViewMinXMargin]; // glued to the card's right edge
    sw.accessibilityLabel = title;
    [card addSubview:sw];
    return sw;
}

// All sliders share a track width and fixed space for both captions.
- (NSSlider *)addSliderRowToCard:(NSView *)card title:(NSString *)title sliderX:(CGFloat)left minCaption:(NSString *)minCaption maxCaption:(NSString *)maxCaption rowIndex:(NSInteger)index cardHeight:(CGFloat)cardH min:(float)min max:(float)max tickMarks:(int)ticks tickValuesOnly:(BOOL)tickValuesOnly {
    [self addRowLabel:title toCard:card rowIndex:index cardHeight:cardH];
    CGFloat centerY = [self cardRowBottomForIndex:index cardHeight:cardH] + kCardRowHeight / 2.0;
    CGFloat cardW = [card bounds].size.width;
    CGFloat rightReserve = kRowInset + (maxCaption != nil ? kEndCaptionWidth + kCaptionGap : 0.0f);
    NSSlider *slider = PrefsSlider(NSMakeRect(left, centerY - kSliderHeight / 2.0, cardW - left - rightReserve, kSliderHeight),
                                   min, max, ticks, self, @selector(change:));
    [slider setControlSize:NSControlSizeSmall];
    [slider setAllowsTickMarkValuesOnly:tickValuesOnly];
    [slider setAutoresizingMask:NSViewWidthSizable]; // fixed left edge + fixed right reserve, flexible width
    slider.accessibilityLabel = title;
    [card addSubview:slider];
    if (minCaption != nil) {
        CGFloat w = PrefsCaptionWidth(minCaption);
        // Right-aligned, ending just before the slider's fixed left edge.
        // Glued LEFT (overrides the factory default): its position is fixed
        // from the left like the slider's left edge, so it stays adjacent to
        // the slider when the card grows.
        NSTextField *cap = PrefsCaptionLabel(minCaption, NSMakeRect(left - kCaptionGap - w, centerY - 7, w, 14), NSTextAlignmentRight);
        [cap setAutoresizingMask:NSViewMaxXMargin];
        [card addSubview:cap];
    }
    if (maxCaption != nil) {
        // Left-aligned, right edge at the row's right inset, glued to the right.
        [card addSubview:PrefsCaptionLabel(maxCaption, NSMakeRect(cardW - kRowInset - kEndCaptionWidth, centerY - 7, kEndCaptionWidth, 14), NSTextAlignmentLeft)];
    }
    return slider;
}

- (NSPopUpButton *)addLogLevelRowToCard:(NSView *)card rowIndex:(NSInteger)index cardHeight:(CGFloat)cardH {
    [self addRowLabel:@"Log level" toCard:card rowIndex:index cardHeight:cardH];
    CGFloat centerY = [self cardRowBottomForIndex:index cardHeight:cardH] + kCardRowHeight / 2.0;
    NSPopUpButton *popup = [[[NSPopUpButton alloc] initWithFrame:NSMakeRect([card bounds].size.width - kRowInset - kPopupWidth, centerY - kPopupHeight / 2.0, kPopupWidth, kPopupHeight) pullsDown:NO] autorelease];
    [popup setControlSize:NSControlSizeSmall];
    [popup addItemsWithTitles:@[@"Error", @"Default", @"Info", @"Debug", @"Trace"]];
    [[popup itemAtIndex:0] setTag:-1];
    [[popup itemAtIndex:1] setTag:0];
    [[popup itemAtIndex:2] setTag:1];
    [[popup itemAtIndex:3] setTag:2];
    [[popup itemAtIndex:4] setTag:3];
    [popup setTarget:self];
    [popup setAction:@selector(change:)];
    [popup setAutoresizingMask:NSViewMinXMargin]; // glued to the card's right edge
    popup.accessibilityLabel = @"Log level";
    [card addSubview:popup];
    return popup;
}

- (BOOL)hasAccessibilityPermission {
    // Read the current process's permission without triggering another system prompt.
    return AXIsProcessTrusted();
}

- (void)refreshAccessibilityStatus {
    accessibilityStatus.stringValue = [self hasAccessibilityPermission]
        ? @"Mac control granted" : @"Mac control required";
}

- (void)openAccessibilitySettings:(id)sender {
    // macOS 27.3 renamed the pane but kept the Privacy_Accessibility URL.
    NSURL *url = [NSURL URLWithString:@"x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"];
    [NSWorkspace.sharedWorkspace openURL:url];
}

- (void)revealJitouch:(id)sender {
    [NSWorkspace.sharedWorkspace activateFileViewerSelectingURLs:@[NSBundle.mainBundle.bundleURL]];
}

- (void)addAccessibilityHelpToCard:(NSView *)card {
    CGFloat width = NSWidth(card.bounds) - 2 * kRowInset;
    CGFloat top = kCardPadY + kAccessibilityRowHeight;
    [card addSubview:PrefsRowSeparator(NSMakeRect(kRowInset, top, width, 1))];

    accessibilityStatus = PrefsRowLabel(@"", kRowInset, top - 20);
    accessibilityStatus.frame = NSMakeRect(kRowInset, top - 29, 180, 18);
    [card addSubview:accessibilityStatus];

    NSButton *settingsButton = [NSButton buttonWithTitle:@"Open Settings…" target:self action:@selector(openAccessibilitySettings:)];
    NSButton *finderButton = [NSButton buttonWithTitle:@"Show in Finder" target:self action:@selector(revealJitouch:)];
    CGFloat right = NSWidth(card.bounds) - kRowInset;
    for (NSButton *button in @[settingsButton, finderButton]) {
        button.controlSize = NSControlSizeSmall;
        [button sizeToFit];
        right -= NSWidth(button.frame);
        [button setFrameOrigin:NSMakePoint(right, round(top - 20 - NSHeight(button.frame) / 2))];
        button.autoresizingMask = NSViewMinXMargin;
        [card addSubview:button];
        right -= 8;
    }

    NSString *pane = @"Accessibility";
    if (@available(macOS 27.3, *)) pane = @"System & App Protection Override";
    NSTextField *help = [NSTextField wrappingLabelWithString:[NSString stringWithFormat:
        @"In %@, allow Jitouch to control your Mac. If it’s missing, drag Jitouch.app from Finder into the list.", pane]];
    help.font = [NSFont systemFontOfSize:12];
    help.textColor = NSColor.secondaryLabelColor;
    help.frame = NSMakeRect(kRowInset, kCardPadY + 6, width, 34);
    help.autoresizingMask = NSViewWidthSizable;
    [card addSubview:help];
}

- (void)buildGeneralTab:(NSView *)view {
    CGFloat designW = [view bounds].size.width;
    CGFloat designH = [view bounds].size.height;
    CGFloat colW = designW - 2 * kPaneInset;
    CGFloat cardJitouchH = 2 * kCardPadY + 4 * kCardRowHeight + kAccessibilityRowHeight;
    CGFloat cardPairH = 2 * kCardPadY + 2 * kCardRowHeight;       // 2 rows
    CGFloat colH = (kSectionHeaderHeight + kSectionHeaderGap + cardJitouchH)
                 + (kSectionGap + kSectionHeaderHeight + kSectionHeaderGap + cardPairH)
                 + (kSectionGap + kSectionHeaderHeight + kSectionHeaderGap + cardPairH);

    // Keep labels near their controls even when the window is maximized.
    NSView *column = [[[NSView alloc] initWithFrame:NSMakeRect(kPaneInset, designH - kColumnTopInset - colH, colW, colH)] autorelease];
    column.translatesAutoresizingMaskIntoConstraints = NO;
    [view addSubview:column];
    NSLayoutConstraint *fill = [column.widthAnchor constraintEqualToAnchor:view.widthAnchor constant:-2 * kPaneInset];
    fill.priority = NSLayoutPriorityDefaultLow;
    [NSLayoutConstraint activateConstraints:@[
        fill,
        [column.leadingAnchor constraintGreaterThanOrEqualToAnchor:view.leadingAnchor constant:kPaneInset],
        [column.widthAnchor constraintLessThanOrEqualToConstant:660],
        [column.centerXAnchor constraintEqualToAnchor:view.centerXAnchor],
        [column.topAnchor constraintEqualToAnchor:view.topAnchor constant:kColumnTopInset],
        [column.heightAnchor constraintEqualToConstant:colH]
    ]];

    CGFloat top = 0.0f; // top-down cursor inside the column

    // --- Section "Jitouch" ---
    [column addSubview:PrefsHeaderLabel(@"Jitouch", NSMakeRect(4, colH - top - kSectionHeaderHeight, colW - 8, kSectionHeaderHeight))];
    top += kSectionHeaderHeight + kSectionHeaderGap;
    NSView *cardJitouch = PrefsCardView(NSMakeRect(0, colH - top - cardJitouchH, colW, cardJitouchH));
    [column addSubview:cardJitouch];
    swAll = [self addSwitchRowToCard:cardJitouch title:@"Enable gestures" rowIndex:0 cardHeight:cardJitouchH];
    swShowIcon = [self addSwitchRowToCard:cardJitouch title:@"Show menu bar icon" rowIndex:1 cardHeight:cardJitouchH];
    swLaunchAtLogin = [self addSwitchRowToCard:cardJitouch title:@"Launch at login" rowIndex:2 cardHeight:cardJitouchH];
    swLaunchAtLogin.action = @selector(changeLaunchAtLogin:);
    loggingMode = [self addLogLevelRowToCard:cardJitouch rowIndex:3 cardHeight:cardJitouchH];
    [self addAccessibilityHelpToCard:cardJitouch];
    top += cardJitouchH + kSectionGap;

    // --- Section "Tracking" ---
    [column addSubview:PrefsHeaderLabel(@"Tracking", NSMakeRect(4, colH - top - kSectionHeaderHeight, colW - 8, kSectionHeaderHeight))];
    top += kSectionHeaderHeight + kSectionHeaderGap;
    NSView *cardTracking = PrefsCardView(NSMakeRect(0, colH - top - cardPairH, colW, cardPairH));
    [column addSubview:cardTracking];
    // The slider stores 0.5 - clickSpeed, so faster taps are on the right.
    sdClickSpeed = [self addSliderRowToCard:cardTracking title:@"Click speed" sliderX:kSliderLeftX minCaption:@"Slow" maxCaption:@"Fast" rowIndex:0 cardHeight:cardPairH min:kClickSpeedSliderMin max:kClickSpeedSliderMax tickMarks:11 tickValuesOnly:YES];
    // A higher contact size threshold requires a larger touch.
    sdSensitivity = [self addSliderRowToCard:cardTracking title:@"Sensitivity" sliderX:kSliderLeftX minCaption:@"High" maxCaption:@"Low" rowIndex:1 cardHeight:cardPairH min:kSensitivitySliderMin max:kSensitivitySliderMax tickMarks:10 tickValuesOnly:YES];
    top += cardPairH + kSectionGap;

    // --- Section "Recognition" ---
    [column addSubview:PrefsHeaderLabel(@"Recognition", NSMakeRect(4, colH - top - kSectionHeaderHeight, colW - 8, kSectionHeaderHeight))];
    top += kSectionHeaderHeight + kSectionHeaderGap;
    NSView *cardRecognition = PrefsCardView(NSMakeRect(0, colH - top - cardPairH, colW, cardPairH));
    [column addSubview:cardRecognition];
    swCharRegTP = [self addSwitchRowToCard:cardRecognition title:@"Recognize characters on trackpad" rowIndex:0 cardHeight:cardPairH];
    // Finger spacing is charRegIndexRingDistance, used directly: right = wider.
    sdFingerSpacing = [self addSliderRowToCard:cardRecognition title:@"Finger spacing" sliderX:242 minCaption:@"Narrow" maxCaption:@"Wide" rowIndex:1 cardHeight:cardPairH min:kFingerSpacingSliderMin max:kFingerSpacingSliderMax tickMarks:0 tickValuesOnly:NO];
    NSButton *calibrate = [NSButton buttonWithTitle:@"Calibrate…" target:self action:@selector(calibrateSpacing:)];
    calibrate.controlSize = NSControlSizeSmall;
    [calibrate sizeToFit];
    [calibrate setFrameOrigin:NSMakePoint(108, round(NSMidY(sdFingerSpacing.frame) - NSHeight(calibrate.frame)/2))];
    [cardRecognition addSubview:calibrate];
}

#pragma mark - Finger spacing calibration

- (void)calibrateSpacing:(id)sender {
    NSAlert *alert = [[[NSAlert alloc] init] autorelease];
    alert.messageText = @"Calibrate finger spacing";
    alert.informativeText = @"Tap the trackpad with both fingers together, lifting them between taps. Keep using the same trackpad.";
    NSButton *apply = [alert addButtonWithTitle:@"Apply"];
    [alert addButtonWithTitle:@"Cancel"].keyEquivalent = @"\033";
    [alert addButtonWithTitle:@"Start Over"];
    [alert addButtonWithTitle:@"Use Default"];
    NSTextField *guide = [NSTextField wrappingLabelWithString:@""];
    guide.frame = NSMakeRect(0, 0, 320, 52);
    guide.font = [NSFont systemFontOfSize:13 weight:NSFontWeightMedium];
    alert.accessoryView = guide;

    NSModalResponse response;
    do {
        apply.enabled = NO;
        __block float threshold = 0;
        __block int previousCount = -1;
        JTBeginFingerSpacingCalibration();
        NSTimer *timer = [NSTimer timerWithTimeInterval:0.05 repeats:YES block:^(NSTimer *tick) {
            JTFingerSpacingProgress sample = JTFingerSpacingSnapshot();
            if (previousCount == sample.count) return;
            previousCount = sample.count;
            if (sample.count < 2 * JTFingerSpacingTaps) {
                BOOL first = sample.count < JTFingerSpacingTaps;
                guide.stringValue = [NSString stringWithFormat:@"Step %d of 2 — Index and %@ fingers\n%d of %d taps",
                    first ? 1 : 2, first ? @"middle" : @"ring", sample.count % JTFingerSpacingTaps, JTFingerSpacingTaps];
            } else {
                float value = (sample.widestMiddle + sample.narrowestRing) / 2;
                if (sample.widestMiddle >= sample.narrowestRing ||
                    value < kFingerSpacingSliderMin || value > kFingerSpacingSliderMax) {
                    guide.stringValue = @"The two finger spacings were too similar or out of range. Start over and spread your index and ring fingers farther apart.";
                    return;
                }
                threshold = value;
                guide.stringValue = [NSString stringWithFormat:@"Calibration complete.\nRecommended spacing: %.1f%% of trackpad width.", value * 100];
                apply.enabled = YES;
            }
        }];
        [NSRunLoop.mainRunLoop addTimer:timer forMode:NSModalPanelRunLoopMode];
        [timer fire];
        response = [alert runModal];
        [timer invalidate];
        JTEndFingerSpacingCalibration();
        if (response == NSAlertThirdButtonReturn + 1) {
            sdFingerSpacing.floatValue = 0.33f;
            [self change:sdFingerSpacing];
        } else if (response == NSAlertFirstButtonReturn && threshold > 0) {
            sdFingerSpacing.floatValue = threshold;
            [self change:sdFingerSpacing];
        }
    } while (response == NSAlertThirdButtonReturn);
}

#pragma mark - Device tabs (Phase B/C3): config trees, editable gesture rows

- (NSButton *)addDeviceCheckbox:(NSString *)title key:(NSString *)key inCard:(NSView *)card x:(CGFloat)x y:(CGFloat)y {
    NSButton *button = [NSButton checkboxWithTitle:title target:self action:@selector(changeDeviceOption:)];
    [button sizeToFit];
    [button setFrameOrigin:NSMakePoint(x, round(y - NSHeight(button.frame) / 2))];
    button.identifier = key;
    [card addSubview:button];
    deviceControls[key] = button;
    return button;
}

- (void)addDevicePopup:(NSArray *)titles label:(NSString *)label key:(NSString *)key inCard:(NSView *)card y:(CGFloat)y {
    NSPopUpButton *popup = [[[NSPopUpButton alloc] initWithFrame:
        NSMakeRect(NSWidth(card.bounds) - kRowInset - 144, y - 13, 144, 26) pullsDown:NO] autorelease];
    [popup addItemsWithTitles:titles];
    popup.identifier = key;
    popup.accessibilityLabel = label;
    popup.autoresizingMask = NSViewMinXMargin;
    popup.target = self;
    popup.action = @selector(changeDeviceOption:);
    [card addSubview:popup];
    deviceControls[key] = popup;
}

- (void)addDeviceOptions:(int)device aboveScroll:(NSScrollView *)scroll inView:(NSView *)view {
    NSRect frame = scroll.frame;
    CGFloat height = device == CHARRECOGNITION ? 84 : 42;
    NSView *card = PrefsCardView(NSMakeRect(NSMinX(frame), NSMaxY(frame) - height, NSWidth(frame), height));
    card.autoresizingMask = NSViewWidthSizable | NSViewMinYMargin;
    [view addSubview:card];
    frame.size.height -= height + 10;
    scroll.frame = frame;
    if (device == CHARRECOGNITION) {
        [self addDeviceCheckbox:@"Trackpad" key:@"enCharRegTP" inCard:card x:kRowInset y:63];
        NSButton *one = [self addDeviceCheckbox:@"One finger" key:@"enOneDrawing" inCard:card x:144 y:63];
        one.toolTip = @"Rest your index finger on the trackpad, tap with your ring finger, then draw with your index finger.";
        [self addDeviceCheckbox:@"Two fingers" key:@"enTwoDrawing" inCard:card x:264 y:63];
        [card addSubview:PrefsRowSeparator(NSMakeRect(kRowInset, 42, NSWidth(card.bounds) - 2*kRowInset, 1))];
        [self addDeviceCheckbox:@"Mouse" key:@"enCharRegMM" inCard:card x:kRowInset y:21];
        [self addDevicePopup:@[@"Middle button", @"Right button"] label:@"Mouse button for drawing"
                         key:@"charRegMouseButton" inCard:card y:21];
    } else {
        BOOL mouse = device == MAGICMOUSE;
        [self addDeviceCheckbox:mouse ? @"Enable Magic Mouse gestures" : @"Enable trackpad gestures"
                            key:mouse ? @"enMMAll" : @"enTPAll" inCard:card x:kRowInset y:21];
        [self addDevicePopup:@[@"Right-handed", @"Left-handed"] label:@"Handedness"
                         key:mouse ? @"MMHanded" : @"Handed" inCard:card y:21];
    }
}

- (void)syncDeviceOptions {
    for (NSString *key in deviceControls) {
        NSButton *control = deviceControls[key];
        BOOL enabled = [settings[key] boolValue];
        if ([control isKindOfClass:NSPopUpButton.class])
            [(NSPopUpButton *)control selectItemAtIndex:enabled ? 1 : 0];
        else
            control.state = enabled ? NSControlStateValueOn : NSControlStateValueOff;
    }
    [deviceControls[@"Handed"] setEnabled:enTPAll];
    [deviceControls[@"MMHanded"] setEnabled:enMMAll];
    [deviceControls[@"charRegMouseButton"] setEnabled:enCharRegMM];
    [deviceControls[@"enOneDrawing"] setEnabled:enCharRegTP];
    [deviceControls[@"enTwoDrawing"] setEnabled:enCharRegTP];
    swCharRegTP.state = enCharRegTP ? NSControlStateValueOn : NSControlStateValueOff;
}

- (void)changeDeviceOption:(NSButton *)control {
    NSString *key = control.identifier;
    if (deviceControls[key] != control) return;
    BOOL on = [control isKindOfClass:NSPopUpButton.class] ? [(NSPopUpButton *)control indexOfSelectedItem] == 1
                                                         : control.state == NSControlStateValueOn;
    // Keep at least one drawing mode available when the trackpad is enabled.
    if (!on && [key isEqual:@"enOneDrawing"] && !enTwoDrawing)
        [Settings setKey:@"enTwoDrawing" withInt:1];
    if (!on && [key isEqual:@"enTwoDrawing"] && !enOneDrawing)
        [Settings setKey:@"enOneDrawing" withInt:1];
    [Settings setKey:key withInt:on];
    [Settings loadSettings2:settings];
    turnOffGestures();
    [self syncDeviceOptions];
}

// Adds a tab with an NSOutlineView (2 levels: applications -> gestures).
// Application rows summarize how many of their gestures are active.
// C4a/C4b/C5a/C5c: a bottom button bar is added under the outline ("+" adds
// a mapping to the target app, "−" removes the selected mapping or app rule,
// "+ App" adds an application rule, "Defaults" restores the device defaults).
// Returns the outline view (autoreleased, retained by the view hierarchy);
// the empty-state placeholder label and the bar buttons are returned
// via placeholderOut / addButtonOut / removeButtonOut / addAppButtonOut /
// defaultsButtonOut.
- (NSOutlineView *)addDeviceTabWithLabel:(NSString *)label device:(int)device placeholder:(NSTextField **)placeholderOut addButton:(NSButton **)addButtonOut removeButton:(NSButton **)removeButtonOut addAppButton:(NSButton **)addAppButtonOut defaultsButton:(NSButton **)defaultsButtonOut {
    NSTabViewItem *item = [[[NSTabViewItem alloc] initWithIdentifier:label] autorelease];
    [item setLabel:label];
    NSView *view = [[[NSView alloc] initWithFrame:NSMakeRect(0, 0, 440, 300)] autorelease];
    [item setView:view];
    [mainTabView addTabViewItem:item];

    NSScrollView *scroll = [[[NSScrollView alloc] initWithFrame:NSInsetRect([view bounds], kPaneInset, 16)] autorelease];
    [scroll setAutoresizingMask:NSViewWidthSizable | NSViewHeightSizable];
    [scroll setHasVerticalScroller:YES];
    [scroll setHasHorizontalScroller:YES];
    scroll.borderType = NSNoBorder;
    scroll.wantsLayer = YES;
    scroll.layer.cornerRadius = kCardCornerRadius;
    scroll.layer.masksToBounds = YES;

    NSOutlineView *outline = [[[NSOutlineView alloc] initWithFrame:[scroll bounds]] autorelease];

    NSTableColumn *gestureCol = [[[NSTableColumn alloc] initWithIdentifier:@"Gesture"] autorelease];
    [[gestureCol headerCell] setStringValue:@"Gesture"];
    gestureCol.minWidth = 160;
    [gestureCol setWidth:190];
    [gestureCol setResizingMask:NSTableColumnAutoresizingMask | NSTableColumnUserResizingMask];
    [gestureCol setEditable:NO]; // gesture names stay read-only
    [outline addTableColumn:gestureCol];

    PrefsCommandColumn *commandCol = [[[PrefsCommandColumn alloc] initWithIdentifier:@"Command"] autorelease];
    commandCol.title = @"Command";
    commandCol.width = 164;
    commandCol.minWidth = 110;
    commandCol.resizingMask = NSTableColumnUserResizingMask;
    NSMenu *commandMenu = [[[NSMenu alloc] initWithTitle:@""] autorelease];
    for (NSString *title in [GestureCatalog commandsForDevice:device]) {
        if ([title isEqualToString:@"---"])
            [commandMenu addItem:[NSMenuItem separatorItem]];
        else
            [commandMenu addItemWithTitle:title action:NULL keyEquivalent:@""];
    }
    [commandMenu addItem:[NSMenuItem separatorItem]];
    [commandMenu addItemWithTitle:@"-" action:NULL keyEquivalent:@""];
    [commandMenu addItem:[NSMenuItem separatorItem]];
    [commandMenu addItemWithTitle:@"Shortcut…" action:NULL keyEquivalent:@""];
    commandCol.commands = commandMenu;
    [outline addTableColumn:commandCol];

    NSTableColumn *enableCol = [[[NSTableColumn alloc] initWithIdentifier:@"Enable"] autorelease];
    enableCol.title = @"Enabled";
    enableCol.headerCell.alignment = NSTextAlignmentCenter;
    enableCol.width = 72;
    enableCol.minWidth = 66;
    enableCol.resizingMask = NSTableColumnUserResizingMask;
    [outline addTableColumn:enableCol];

    outline.target = self;
    outline.doubleAction = @selector(changeGesture:);
    [outline setOutlineTableColumn:gestureCol];
    [outline setDelegate:self];
    [outline setDataSource:self];
    outline.rowHeight = 42;
    outline.indentationPerLevel = 18;
    outline.intercellSpacing = NSMakeSize(8, 0);
    outline.style = NSTableViewStyleFullWidth;
    [scroll setDocumentView:outline];
    [view addSubview:scroll];
    [self addDeviceOptions:device aboveScroll:scroll inView:view];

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
    NSTextField *placeholder = PrefsLabel(@"No gestures configured", phFrame);
    [placeholder setAlignment:NSTextAlignmentCenter];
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

    NSView *bar = [[[NSView alloc] initWithFrame:NSMakeRect(kPaneInset, 16, [view bounds].size.width - 2 * kPaneInset, kDeviceBarHeight)] autorelease];
    [bar setAutoresizingMask:NSViewWidthSizable | NSViewMaxYMargin]; // stuck to the bottom, stretched in width
    [view addSubview:bar];

    NSButton *addButton = [[[NSButton alloc] initWithFrame:NSMakeRect(0, 4, 36, 24)] autorelease];
    [addButton setTitle:@"+"];
    addButton.toolTip = @"Add gesture";
    [addButton setBezelStyle:NSBezelStyleRounded];
    [addButton setTag:device];
    [addButton setTarget:self];
    [addButton setAction:@selector(addCommand:)];
    [addButton setEnabled:NO]; // initial state: no selection
    [bar addSubview:addButton];
    if (addButtonOut) *addButtonOut = addButton;

    NSButton *removeButton = [[[NSButton alloc] initWithFrame:NSMakeRect(44, 4, 36, 24)] autorelease];
    [removeButton setTitle:@"−"];
    removeButton.toolTip = @"Remove selected gesture or application";
    [removeButton setBezelStyle:NSBezelStyleRounded];
    [removeButton setTag:device];
    [removeButton setTarget:self];
    [removeButton setAction:@selector(removeCommand:)];
    [removeButton setEnabled:NO]; // initial state: no selection
    [bar addSubview:removeButton];
    if (removeButtonOut) *removeButtonOut = removeButton;

    // "+ App" (add application rule): always enabled, no selection needed.
    NSButton *addAppButton = [[[NSButton alloc] initWithFrame:NSMakeRect(88, 4, 124, 24)] autorelease];
    [addAppButton setTitle:@"Add Application…"];
    [addAppButton setBezelStyle:NSBezelStyleRounded];
    [addAppButton setTag:device];
    [addAppButton setTarget:self];
    [addAppButton setAction:@selector(addApplication:)];
    [bar addSubview:addAppButton];
    if (addAppButtonOut) *addAppButtonOut = addAppButton;

    // "Defaults" (restore the device's default commands tree, C5c): always
    // enabled, no selection needed.
    NSButton *defaultsButton = [[[NSButton alloc] initWithFrame:NSMakeRect(NSWidth(bar.bounds) - 138, 4, 138, 24)] autorelease];
    [defaultsButton setTitle:@"Restore Defaults…"];
    defaultsButton.autoresizingMask = NSViewMinXMargin;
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
    for (NSOutlineView *outline in @[trackpadOutlineView, magicMouseOutlineView, recognitionOutlineView]) {
        PrefsCommandColumn *column = (id)[outline tableColumnWithIdentifier:@"Command"];
        for (NSDictionary *app in [self commandsForOutlineView:outline])
            for (NSDictionary *gesture in app[@"Gestures"])
                [self rememberShortcut:gesture inMenu:column.commands];
        [outline reloadData];
    }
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

#pragma mark - Gesture rows

- (NSTableRowView *)outlineView:(NSOutlineView *)outline rowViewForItem:(id)item {
    PrefsGestureRow *row = [outline makeViewWithIdentifier:@"MappingRow" owner:self];
    if (!row) {
        row = [[[PrefsGestureRow alloc] initWithFrame:NSZeroRect] autorelease];
        row.identifier = @"MappingRow";
    }
    row.applicationRow = item[@"Gestures"] != nil;
    return row;
}

// The shortcuts remain available as choices for other gestures in this device.
- (void)rememberShortcut:(NSDictionary *)item inMenu:(NSMenu *)menu {
    NSString *title = item[@"Command"];
    if (!item[@"IsAction"] || [item[@"IsAction"] boolValue] || !title.length ||
        [menu indexOfItemWithTitle:title] >= 0)
        return;

    // Keep the trailing separators, unassigned command and capture action last.
    NSMenuItem *entry = [menu insertItemWithTitle:title action:NULL keyEquivalent:@""
                                         atIndex:menu.numberOfItems - 4];
    entry.representedObject = @{@"Command": title, @"ModifierFlags": item[@"ModifierFlags"] ?: @0,
                                @"KeyCode": item[@"KeyCode"] ?: @0};
}

// The target belongs to this row only. Remove it before reusing a popup.
- (void)configureCommandPopup:(NSPopUpButton *)popup menu:(NSMenu *)menu mapping:(NSDictionary *)item {
    NSString *fixed = [GestureCatalog fixedCommandForGesture:item[@"Gesture"] device:(int)popup.tag];
    if (fixed) {
        // Leave older, unassigned rows untouched until the user picks the command.
        [popup removeAllItems];
        [popup addItemWithTitle:fixed];
        if (![item[@"Command"] isEqual:fixed]) {
            [popup addItemWithTitle:item[@"Command"] ?: @"-"];
            [popup selectItemAtIndex:1];
        }
        popup.toolTip = popup.titleOfSelectedItem;
        return;
    }
    NSMenuItem *oldTarget = [popup.menu itemWithTag:PrefsTargetTag];
    if (oldTarget) [popup.menu removeItem:oldTarget];
    if (popup.numberOfItems != menu.numberOfItems)
        popup.menu = [[menu copy] autorelease];

    NSOutlineView *outline = [self outlineViewForDevice:(int)popup.tag];
    BOOL safari = [[[outline parentForItem:item] objectForKey:@"Application"] isEqual:@"Safari"];
    for (NSString *title in @[@"Select Tab Above Cursor", @"Quick Tab Switching"]) {
        // Keep existing bindings visible even if they came from an older catalog.
        [popup.menu itemWithTitle:title].hidden = !safari && ![item[@"Command"] isEqual:title];
    }
    NSString *path = item[@"OpenFilePath"];
    NSString *website = item[@"OpenURL"];
    if ([item[@"IsAction"] boolValue] && (path.length || website.length)) {
        NSInteger index = [popup indexOfItemWithTitle:path.length ? PrefsOpenFileCommand : PrefsOpenWebsiteCommand];
        NSString *title = path.length ? PrefsFileTitle(path) : [NSString stringWithFormat:@"Open \"%@\"", website];
        NSMenuItem *target = [popup.menu insertItemWithTitle:title
                                                     action:NULL keyEquivalent:@"" atIndex:index + 1];
        target.tag = PrefsTargetTag;
        [popup selectItem:target];
        popup.toolTip = path.length ? path : website;
    } else {
        NSString *title = item[@"Command"];
        // Older builds saved the picker label itself without a target.
        BOOL valid = title && ![title isEqual:PrefsOpenFileCommand] && ![title isEqual:PrefsOpenWebsiteCommand] && [menu itemWithTitle:title];
        [popup selectItemWithTitle:valid ? title : @"-"];
        popup.toolTip = popup.titleOfSelectedItem;
    }
}

// A cell wrapper lets AppKit resize columns without stretching the switch.
- (NSView *)outlineView:(NSOutlineView *)outline viewForTableColumn:(NSTableColumn *)column item:(id)item {
    NSArray *gestures = item[@"Gestures"];
    BOOL isApp = gestures != nil;
    BOOL isName = [column.identifier isEqualToString:@"Gesture"];
    BOOL isCommand = [column.identifier isEqualToString:@"Command"];
    if (isApp && isCommand) return nil;

    NSString *identifier = isApp ? (isName ? @"AppName" : @"ActiveCount") : column.identifier;
    NSTableCellView *cell = [outline makeViewWithIdentifier:identifier owner:self];
    if (!cell) {
        Class cellClass = isName && !isApp ? GestureNameCell.class : NSTableCellView.class;
        cell = [[[cellClass alloc] initWithFrame:NSMakeRect(0, 0, column.width, outline.rowHeight)] autorelease];
        cell.identifier = identifier;
        NSControl *control;
        if (isApp && !isName) {
            NSButton *button = [NSButton buttonWithTitle:@"" target:self action:@selector(toggleAppGestures:)];
            button.controlSize = NSControlSizeSmall;
            button.font = [NSFont monospacedDigitSystemFontOfSize:11 weight:NSFontWeightMedium];
            control = button;
        } else if (isName) {
            NSTextField *label = [NSTextField wrappingLabelWithString:@""];
            label.maximumNumberOfLines = 2;
            label.selectable = NO;
            label.font = [NSFont systemFontOfSize:13 weight:isApp ? NSFontWeightSemibold : NSFontWeightRegular];
            cell.textField = label;
            control = label;
        } else if (isCommand) {
            NSPopUpButton *popup = [[[NSPopUpButton alloc] initWithFrame:NSZeroRect pullsDown:NO] autorelease];
            popup.controlSize = NSControlSizeSmall;
            popup.font = [NSFont systemFontOfSize:12];
            popup.target = self;
            popup.action = @selector(editMapping:);
            control = popup;
        } else {
            control = PrefsSwitch(0, 0, self, @selector(editMapping:));
        }
        control.tag = [self deviceForOutlineView:outline];
        [cell addSubview:control];
        control.translatesAutoresizingMaskIntoConstraints = NO;
        [control.centerYAnchor constraintEqualToAnchor:cell.centerYAnchor].active = YES;
        if (isApp && isName) {
            NSImageView *icon = [[[NSImageView alloc] initWithFrame:NSZeroRect] autorelease];
            icon.translatesAutoresizingMaskIntoConstraints = NO;
            icon.contentTintColor = NSColor.secondaryLabelColor;
            [cell addSubview:icon];
            cell.imageView = icon;
            [NSLayoutConstraint activateConstraints:@[
                [icon.widthAnchor constraintEqualToConstant:18],
                [icon.heightAnchor constraintEqualToConstant:18],
                [icon.centerYAnchor constraintEqualToAnchor:cell.centerYAnchor],
                [icon.leadingAnchor constraintEqualToAnchor:cell.leadingAnchor constant:4],
                [control.leadingAnchor constraintEqualToAnchor:icon.trailingAnchor constant:7],
                [control.trailingAnchor constraintEqualToAnchor:cell.trailingAnchor]
            ]];
        } else if (isName || isCommand || isApp) {
            [control.leadingAnchor constraintEqualToAnchor:cell.leadingAnchor].active = YES;
            [control.trailingAnchor constraintEqualToAnchor:cell.trailingAnchor].active = YES;
        } else {
            [control.centerXAnchor constraintEqualToAnchor:cell.centerXAnchor].active = YES;
        }
    }

    NSString *gesture = item[@"Gesture"];
    if (isName) {
        cell.textField.stringValue = (isApp ? item[@"Application"] : gesture) ?: @"";
        cell.toolTip = isApp ? cell.textField.stringValue : nil;
        cell.textField.textColor = (isApp || [item[@"Enable"] boolValue]) ? NSColor.labelColor : NSColor.secondaryLabelColor;
        if (isApp) {
            NSString *path = item[@"Path"];
            cell.imageView.image = path.length ? [NSWorkspace.sharedWorkspace iconForFile:path]
                : [NSImage imageWithSystemSymbolName:@"square.grid.2x2.fill" accessibilityDescription:nil];
        }
    } else if (isApp) {
        NSUInteger active = 0;
        for (NSDictionary *entry in gestures)
            if ([entry[@"Enable"] boolValue]) active++;
        NSButton *button = cell.subviews.firstObject;
        button.title = [NSString stringWithFormat:@"%lu / %lu", (unsigned long)active, (unsigned long)gestures.count];
        button.enabled = gestures.count > 0;
        button.toolTip = active < gestures.count ? @"Enable all gestures" : @"Disable all gestures";
        button.accessibilityLabel = [NSString stringWithFormat:@"%@ for %@", button.toolTip, item[@"Application"]];
    } else if (isCommand) {
        NSPopUpButton *popup = cell.subviews.firstObject;
        NSMenu *menu = [(PrefsCommandColumn *)column commands];
        [self configureCommandPopup:popup menu:menu mapping:item];
        popup.accessibilityLabel = [NSString stringWithFormat:@"Command for %@", gesture];
    } else {
        NSSwitch *toggle = cell.subviews.firstObject;
        toggle.state = [item[@"Enable"] boolValue] ? NSControlStateValueOn : NSControlStateValueOff;
        toggle.accessibilityLabel = [NSString stringWithFormat:@"Enable %@", gesture];
    }
    return cell;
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

- (void)saveCommands:(NSArray *)commands forKey:(NSString *)key {
    [Settings setKey:key with:commands];
    [Settings loadSettings2:settings];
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

- (NSString *)chooseFileForPath:(NSString *)path {
    NSOpenPanel *panel = [NSOpenPanel openPanel];
    panel.message = @"Choose an application, file, or folder to open with this gesture.";
    panel.prompt = @"Choose";
    panel.canChooseFiles = YES;
    panel.canChooseDirectories = YES;
    panel.treatsFilePackagesAsDirectories = NO;
    panel.allowsMultipleSelection = NO;
    NSString *directory = path.stringByDeletingLastPathComponent;
    if (!directory.length || ![[NSFileManager defaultManager] fileExistsAtPath:directory])
        directory = @"/Applications";
    panel.directoryURL = [NSURL fileURLWithPath:directory isDirectory:YES];
    return [panel runModal] == NSModalResponseOK ? panel.URL.path : nil;
}

- (NSString *)websiteAddress:(NSString *)input {
    NSString *address = [input stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (!address.length) return nil;
    if (![address containsString:@"://"]) address = [@"https://" stringByAppendingString:address];
    NSURL *url = [NSURL URLWithString:address];
    if (!url.host.length || url.user || url.password || url.port.integerValue > 65535 ||
        (![url.scheme.lowercaseString isEqual:@"https"] && ![url.scheme.lowercaseString isEqual:@"http"])) return nil;
    return url.absoluteString;
}

- (NSString *)chooseWebsite:(NSString *)current {
    NSAlert *alert = [[[NSAlert alloc] init] autorelease];
    alert.messageText = @"Open Website";
    alert.informativeText = @"Enter a website address. Jitouch uses HTTPS by default.";
    NSTextField *field = [NSTextField textFieldWithString:current ?: @""];
    field.frame = NSMakeRect(0, 0, 340, 24);
    field.placeholderString = @"https://example.com";
    field.accessibilityLabel = @"Website address";
    alert.accessoryView = field;
    [alert addButtonWithTitle:@"Save"];
    [alert addButtonWithTitle:@"Cancel"].keyEquivalent = @"\033";
    alert.window.initialFirstResponder = field;
    while ([alert runModal] == NSAlertFirstButtonReturn) {
        NSString *address = [self websiteAddress:field.stringValue];
        if (address) return address;
        alert.informativeText = @"Enter a valid HTTP or HTTPS address without a username or password.";
    }
    return nil;
}

- (void)editMapping:(NSControl *)sender {
    // Resolve the current row on click. Views can be reused after scrolling,
    // reordering or expanding applications, independently of the selection.
    int device = (int)sender.tag;
    NSOutlineView *outlineView = [self outlineViewForDevice:device];
    NSInteger row = [outlineView rowForView:sender];
    if (!outlineView || row < 0) return;
    NSDictionary *item = [outlineView itemAtRow:row];
    if (!item || item[@"Gestures"]) return;

    // Keep the row alive if a settings notification arrives during a modal panel.
    NSArray *commands = [[[self commandsForOutlineView:outlineView] retain] autorelease];
    BOOL isCommand = [sender isKindOfClass:[NSPopUpButton class]];
    id newValue = nil;
    NSString *filePath = nil;
    NSString *website = nil;
    NSDictionary *shortcut = nil;
    if (isCommand) {
        NSPopUpButton *popup = (NSPopUpButton *)sender;
        NSMenuItem *selected = popup.selectedItem;
        if (!selected || selected.isSeparatorItem) return;
        NSString *title = selected.title;
        newValue = title.length ? title : @"-";
        BOOL editTarget = selected.tag == PrefsTargetTag;
        BOOL chooseFile = [title isEqual:PrefsOpenFileCommand] || (editTarget && item[@"OpenFilePath"]);
        BOOL chooseWebsite = [title isEqual:PrefsOpenWebsiteCommand] || (editTarget && !chooseFile);
        if (chooseFile || chooseWebsite || [title isEqual:@"Shortcut…"]) {
            // Restore the saved selection before the modal loop. Cancelling leaves it intact.
            PrefsCommandColumn *column = (id)[outlineView tableColumnWithIdentifier:@"Command"];
            [self configureCommandPopup:popup menu:column.commands mapping:item];
            if (chooseFile) {
                filePath = [self chooseFileForPath:item[@"OpenFilePath"]];
                if (!filePath.length) return;
                newValue = PrefsFileTitle(filePath);
            } else if (chooseWebsite) {
                website = [self chooseWebsite:item[@"OpenURL"]];
                if (!website.length) return;
                newValue = [NSString stringWithFormat:@"Open \"%@\"", website];
            } else {
                shortcut = [self runShortcutCapturePanelForGestureName:item[@"Gesture"]];
                if (!shortcut) return;
            }
            if (commands != [self commandsForOutlineView:outlineView]) return;
        } else {
            // Previously captured shortcuts carry their key code and modifiers.
            shortcut = selected.representedObject;
        }
    } else {
        newValue = @([(NSSwitch *)sender state] == NSControlStateValueOn);
    }

    // Locate the edited gesture in the tree.
    id parent = [outlineView parentForItem:item];
    NSUInteger appIndex = (parent != nil) ? [commands indexOfObjectIdenticalTo:parent] : NSNotFound;
    NSUInteger gestureIndex = (parent != nil) ? [[parent objectForKey:@"Gestures"] indexOfObjectIdenticalTo:item] : NSNotFound;
    if (appIndex == NSNotFound || gestureIndex == NSNotFound)
        return;

    // Apply the edit on a deep mutable copy (see mutableCommandTreeCopy:).
    NSMutableArray *newCommands = [self mutableCommandTreeCopy:commands];
    if (newCommands == nil)
        return;
    NSMutableDictionary *newGesture = [[[newCommands objectAtIndex:appIndex] objectForKey:@"Gestures"] objectAtIndex:gestureIndex];
    if (isCommand) {
        [newGesture removeObjectForKey:@"OpenFilePath"];
        [newGesture removeObjectForKey:@"OpenURL"];
        if (filePath) newGesture[@"OpenFilePath"] = filePath;
        if (website) newGesture[@"OpenURL"] = website;
        newGesture[@"Command"] = shortcut[@"Command"] ?: newValue;
        newGesture[@"IsAction"] = @(shortcut == nil);
        newGesture[@"ModifierFlags"] = shortcut[@"ModifierFlags"] ?: @0;
        newGesture[@"KeyCode"] = shortcut[@"KeyCode"] ?: @0;
    } else {
        [newGesture setObject:newValue forKey:@"Enable"];
    }

    if (shortcut) {
        PrefsCommandColumn *column = (id)[outlineView tableColumnWithIdentifier:@"Command"];
        [self rememberShortcut:newGesture inMenu:column.commands];
    }
    [self saveEditedRows:newCommands inOutline:outlineView];
}

- (void)toggleAppGestures:(NSButton *)sender {
    NSOutlineView *outline = [self outlineViewForDevice:(int)sender.tag];
    NSInteger row = [outline rowForView:sender];
    if (row < 0) return;
    NSDictionary *app = [outline itemAtRow:row];
    NSArray *commands = [self commandsForOutlineView:outline];
    NSUInteger index = [commands indexOfObjectIdenticalTo:app];
    if (index == NSNotFound || ![app[@"Gestures"] count]) return;
    BOOL enable = NO;
    for (NSDictionary *entry in app[@"Gestures"])
        if (![entry[@"Enable"] boolValue]) { enable = YES; break; }
    NSMutableArray *updated = [self mutableCommandTreeCopy:commands];
    if (!updated) return;
    for (NSMutableDictionary *entry in updated[index][@"Gestures"])
        entry[@"Enable"] = @(enable);
    [self saveEditedRows:updated inOutline:outline];
}

- (void)saveEditedRows:(NSArray *)newCommands inOutline:(NSOutlineView *)outlineView {
    NSArray *commands = [self commandsForOutlineView:outlineView];
    // Edits replace every dictionary. Restore disclosure and selection by
    // position because changing a value does not change the tree structure.
    NSMutableIndexSet *expanded = [NSMutableIndexSet indexSet];
    for (NSUInteger i = 0; i < commands.count; i++)
        if ([outlineView isItemExpanded:commands[i]]) [expanded addIndex:i];
    NSIndexSet *selection = [[outlineView.selectedRowIndexes copy] autorelease];
    NSPoint origin = outlineView.visibleRect.origin;
    [self saveCommands:newCommands forKey:[self prefsKeyForDevice:[self deviceForOutlineView:outlineView]]];
    [outlineView reloadData];
    [expanded enumerateIndexesUsingBlock:^(NSUInteger index, BOOL *stop) {
        [outlineView expandItem:newCommands[index]];
    }];
    [outlineView selectRowIndexes:selection byExtendingSelection:NO];
    [outlineView scrollPoint:origin];
    [self updateMappingButtons];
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

    [self saveCommands:newCommands forKey:prefsKey];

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

- (IBAction)addCommand:(id)sender {
    NSOutlineView *outline = [self outlineViewForDevice:(int)[sender tag]];
    [self pickGestureInOutline:outline replacing:nil];
}

- (void)changeGesture:(NSOutlineView *)outline {
    if (outline.clickedRow < 0 || outline.clickedColumn != [outline columnWithIdentifier:@"Gesture"]) return;
    NSDictionary *item = [outline itemAtRow:outline.clickedRow];
    if (item[@"Gesture"]) [self pickGestureInOutline:outline replacing:item];
}

- (void)pickGestureInOutline:(NSOutlineView *)outlineView replacing:(NSDictionary *)old {
    int device = [self deviceForOutlineView:outlineView];
    NSDictionary *app = old ? [outlineView parentForItem:old] : [self targetAppForOutlineView:outlineView];
    if (!app) return;
    NSArray *commands = [[[self commandsForOutlineView:outlineView] retain] autorelease];
    NSUInteger appIndex = [commands indexOfObjectIdenticalTo:app];
    if (appIndex == NSNotFound) return;
    NSArray *choices = [self unmappedGesturesForApp:app device:device];
    if (!choices.count) return;
    if (old) choices = [@[old[@"Gesture"]] arrayByAddingObjectsFromArray:choices];
    NSString *gestureName = [self runMappingPanelForDevice:device gestures:choices appName:app[@"Application"] editing:old != nil];
    if (!gestureName || [gestureName isEqual:old[@"Gesture"]] || commands != [self commandsForOutlineView:outlineView]) return;

    NSMutableArray *newCommands = [self mutableCommandTreeCopy:commands];
    if (!newCommands) return;
    NSMutableArray *newGestures = newCommands[appIndex][@"Gestures"];
    if (old) {
        NSUInteger index = [app[@"Gestures"] indexOfObjectIdenticalTo:old];
        if (index == NSNotFound) return;
        [newGestures removeObjectAtIndex:index];
    }

    NSString *fixed = [GestureCatalog fixedCommandForGesture:gestureName device:device];
    NSMutableDictionary *newGesture;
    if (old && !fixed && ![GestureCatalog fixedCommandForGesture:old[@"Gesture"] device:device]) {
        newGesture = [[old mutableCopy] autorelease];
        newGesture[@"Gesture"] = gestureName;
    } else {
        newGesture = [NSMutableDictionary dictionaryWithDictionary:@{
            @"Gesture":gestureName, @"Command":fixed ?: @"-", @"IsAction":@YES,
            @"ModifierFlags":@0, @"KeyCode":@0, @"Enable":old[@"Enable"] ?: @YES
        }];
    }
    NSString *prefsKey = [self prefsKeyForDevice:device];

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

    [self saveCommands:newCommands forKey:prefsKey];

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
- (NSString *)runMappingPanelForDevice:(int)device gestures:(NSArray *)unmapped appName:(NSString *)appName editing:(BOOL)editing {
    PrefsGesturePreview *preview = [[[PrefsGesturePreview alloc] initWithDevice:device] autorelease];
    CGFloat previewHeight = NSHeight(preview.frame) + 32;
    addPanel = [[NSPanel alloc] initWithContentRect:NSMakeRect(0, 0, 380, 150 + previewHeight)
                                          styleMask:NSWindowStyleMaskTitled
                                            backing:NSBackingStoreBuffered
                                              defer:NO];
    [addPanel setTitle:[NSString stringWithFormat:@"%@ Mapping — %@", editing ? @"Edit" : @"Add", [self deviceNameForDevice:device]]];
    [addPanel setReleasedWhenClosed:NO]; // released explicitly below
    [addPanel setDelegate:self]; // windowShouldClose: maps any close to Cancel

    NSView *content = [addPanel contentView];

    NSTextField *appLabel = PrefsLabel([NSString stringWithFormat:@"Application: %@", appName], NSMakeRect(20, 114 + previewHeight, 340, 18));
    [appLabel setAlignment:NSTextAlignmentLeft];
    [appLabel setFont:[NSFont systemFontOfSize:[NSFont smallSystemFontSize]]];
    [content addSubview:appLabel];

    [content addSubview:PrefsLabel(@"Gesture:", NSMakeRect(20, 82 + previewHeight, 70, 22))];

    addGesturePopup = [[[NSPopUpButton alloc] initWithFrame:NSMakeRect(98, 80 + previewHeight, 262, 26) pullsDown:NO] autorelease];
    [addGesturePopup addItemsWithTitles:unmapped]; // first item selected by default
    [content addSubview:addGesturePopup];

    [preview setFrameOrigin:NSMakePoint((NSWidth(content.bounds) - NSWidth(preview.frame)) / 2, 92)];
    NSTextField *hint = [NSTextField wrappingLabelWithString:@""];
    hint.frame = NSMakeRect(16, 54, 348, 36);
    hint.alignment = NSTextAlignmentCenter;
    hint.font = [NSFont systemFontOfSize:12];
    hint.textColor = NSColor.secondaryLabelColor;
    [content addSubview:hint];
    preview.hintLabel = hint;
    [content addSubview:preview];
    NSTextField *fallback = PrefsLabel(@"Applies to any gesture without a mapping.",
                                       NSMakeRect(20, NSMidY(preview.frame) - 10, 340, 20));
    fallback.alignment = NSTextAlignmentCenter;
    fallback.textColor = NSColor.secondaryLabelColor;
    [content addSubview:fallback];
    preview.fallbackLabel = fallback;
    addGesturePopup.tag = device;
    addGesturePopup.target = preview;
    addGesturePopup.action = @selector(selectionChanged:);
    [preview selectionChanged:addGesturePopup];

    NSButton *cancelButton = [[[NSButton alloc] initWithFrame:NSMakeRect(172, 20, 90, 28)] autorelease];
    [cancelButton setTitle:@"Cancel"];
    [cancelButton setTag:0];
    [cancelButton setKeyEquivalent:@"\033"]; // Esc cancels
    [cancelButton setTarget:self];
    [cancelButton setAction:@selector(modalPanelButton:)];
    [content addSubview:cancelButton];

    NSButton *okButton = [[[NSButton alloc] initWithFrame:NSMakeRect(270, 20, 90, 28)] autorelease];
    [okButton setTitle:editing ? @"Save" : @"Add"];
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
    [preview stopTimer];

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

    [self saveCommands:newCommands forKey:prefsKey];

    // The app count changed: reloadDeviceOutlines refreshes every outline,
    // the empty-state placeholders and the mapping button states.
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

    [self saveCommands:newCommands forKey:prefsKey];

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

#pragma mark - Launch at login

// macOS owns this setting. Never persist a second copy in the gesture preferences.
- (SMAppServiceStatus)loginItemStatus {
    return SMAppService.mainAppService.status;
}

- (BOOL)setLaunchAtLogin:(BOOL)enabled error:(NSError **)error {
    SMAppService *service = SMAppService.mainAppService;
    return enabled ? [service registerAndReturnError:error] : [service unregisterAndReturnError:error];
}

- (void)openLoginItemSettings {
    [SMAppService openSystemSettingsLoginItems];
}

- (SMAppServiceStatus)refreshLaunchAtLogin {
    SMAppServiceStatus status = [self loginItemStatus];
    swLaunchAtLogin.state = status == SMAppServiceStatusEnabled ? NSControlStateValueOn : NSControlStateValueOff;
    swLaunchAtLogin.toolTip = status == SMAppServiceStatusRequiresApproval
        ? @"Allow Jitouch in System Settings → General → Login Items & Extensions." : nil;
    return status;
}

- (void)windowDidBecomeKey:(NSNotification *)notification {
    if (notification.object == self.window) {
        [self refreshLaunchAtLogin];
        [self refreshAccessibilityStatus];
    }
}

- (void)changeLaunchAtLogin:(NSSwitch *)sender {
    BOOL enable = sender.state == NSControlStateValueOn;
    SMAppServiceStatus status = [self loginItemStatus];
    NSError *error = nil;
    if (status != SMAppServiceStatusRequiresApproval && enable != (status == SMAppServiceStatusEnabled))
        [self setLaunchAtLogin:enable error:&error];

    status = [self refreshLaunchAtLogin];
    if (enable == (status == SMAppServiceStatusEnabled)) return;
    if (enable && status == SMAppServiceStatusRequiresApproval) {
        [self openLoginItemSettings];
        return;
    }

    NSAlert *alert = [[[NSAlert alloc] init] autorelease];
    alert.messageText = @"Couldn’t change Launch at login";
    alert.informativeText = error.localizedDescription ?: @"Check Jitouch in System Settings → General → Login Items & Extensions.";
    [alert addButtonWithTitle:@"Open System Settings"];
    [alert addButtonWithTitle:@"Cancel"];
    [alert beginSheetModalForWindow:self.window completionHandler:^(NSModalResponse response) {
        if (response == NSAlertFirstButtonReturn) [self openLoginItemSettings];
    }];
}

#pragma mark - Sync UI <-> globals

- (void)refreshFromSettingsIncludingMappings:(BOOL)includeMappings {
    if (!self.isWindowLoaded) return;
    [self syncUIFromSettings];
    if (includeMappings) {
        [self reloadDeviceOutlines];
        [self expandDeviceOutlines];
    }
}

- (void)syncUIFromSettings {
    [self refreshLaunchAtLogin];
    [self refreshAccessibilityStatus];
    [swAll setState:enAll ? NSControlStateValueOn : NSControlStateValueOff];
    [swShowIcon setState:[[settings objectForKey:@"ShowIcon"] intValue] ? NSControlStateValueOn : NSControlStateValueOff];
    [sdClickSpeed setFloatValue:0.5f - clickSpeed];
    [sdSensitivity setFloatValue:stvt];
    [self syncDeviceOptions];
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
        [Settings setKey:@"enAll" withInt:value];
        if (!enAll)
            turnOffGestures();
        [self updateEnabledState];
        [(JitouchAppDelegate *)[NSApp delegate] refreshMenu];
    } else if (sender == swShowIcon) {
        int value = ([sender state] == NSControlStateValueOn) ? 1 : 0;
        [Settings setKey:@"ShowIcon" withInt:value];
        [(JitouchAppDelegate *)[NSApp delegate] refreshMenu];
    } else if (sender == sdClickSpeed) {
        clickSpeed = 0.5f - [sender floatValue];
        [Settings setKey:@"ClickSpeed" with:@((float)clickSpeed)];
    } else if (sender == sdSensitivity) {
        stvt = [sender floatValue];
        [Settings setKey:@"Sensitivity" with:@((float)stvt)];
    } else if (sender == swCharRegTP) {
        enCharRegTP = ([sender state] == NSControlStateValueOn) ? 1 : 0;
        [Settings setKey:@"enCharRegTP" withInt:enCharRegTP];
        if (!enCharRegTP) turnOffGestures();
        [self syncDeviceOptions];
    } else if (sender == sdFingerSpacing) {
        charRegIndexRingDistance = [sender floatValue];
        [Settings setKey:@"charRegIndexRingDistance" with:@((float)charRegIndexRingDistance)];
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

- (void)windowWillClose:(NSNotification *)notification {
    // The modal editors share this delegate. Only closing Settings ends
    // Jitouch's presence in the Dock and the application switcher.
    if (notification.object == self.window)
        [NSApp setActivationPolicy:NSApplicationActivationPolicyAccessory];
}

- (void)showWindow:(id)sender {
    if (NSApp.modalWindow) {
        [NSApp.modalWindow makeKeyAndOrderFront:sender];
        return;
    }
    if (NSApp.activationPolicy != NSApplicationActivationPolicyRegular) {
        [NSApp setActivationPolicy:NSApplicationActivationPolicyRegular];
        // The Dock can reuse a stale tile when a menu-bar app becomes regular.
        NSBundle *bundle = NSBundle.mainBundle;
        NSString *file = [bundle objectForInfoDictionaryKey:@"CFBundleIconFile"];
        NSURL *url = file.length ? [bundle URLForResource:file withExtension:nil] : nil;
        NSImage *icon = url ? [[[NSImage alloc] initWithContentsOfURL:url] autorelease] : nil;
        if (icon)
            NSApp.applicationIconImage = icon;
    }
    if ([self window] == nil) { [self loadWindow]; } // initWithWindow:nil ne déclenche PAS loadWindow automatiquement → on force la création
    NSWindow *window = [self window];
    if (window.miniaturized)
        [window deminiaturize:sender];
    if (!window.visible) {
        [self syncUIFromSettings];
        [self reloadDeviceOutlines];
        dispatch_async(dispatch_get_main_queue(), ^{ [self expandDeviceOutlines]; });
    }
    [window makeKeyAndOrderFront:sender];
    [NSApp activateIgnoringOtherApps:YES];
}

@end
