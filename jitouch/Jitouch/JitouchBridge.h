#import "GestureDevice.h"
#import "Gesture.h"
#import "Settings.h"
#import "PrefsWindowController.h"

// The SDK exposes the prompt option as a mutable global to Swift.
static inline void JTRequestMacControl(void) {
    AXIsProcessTrustedWithOptions((__bridge CFDictionaryRef)@{(__bridge NSString *)kAXTrustedCheckOptionPrompt: @YES});
}
