import CoreGraphics
import Foundation
import IOKit.hidsystem

@objc(JTActionKind)
enum ActionKind: Int {
    case none, key, physicalKey, click, media, dock, launch, file, website
    case selectTab, closeFinderWindows, minimize, zoom, tile
    case quickTabs, moveResize, autoScroll
}

/// Resolve the stored English identifier and application exceptions before
/// the command queue touches Accessibility, the keyboard or the mouse.
@objc(JTCommandAction)
final class CommandAction: NSObject {
    @objc let kind: ActionKind
    @objc let text: String
    @objc let code: Int32
    @objc let flags: UInt64
    @objc let activate: Bool

    private init(_ kind: ActionKind, _ text: String = "", code: Int32 = 0,
                 flags: CGEventFlags = [], activate: Bool = false) {
        self.kind = kind
        self.text = text
        self.code = code
        self.flags = flags.rawValue
        self.activate = activate
    }

    // These actions run throughout the contact, inside the device callback.
    @objc static func continuous(_ title: String?) -> ActionKind {
        switch title {
        case "Quick Tab Switching": return .quickTabs
        case "Move / Resize": return .moveResize
        case "Auto Scroll": return .autoScroll
        default: return .none
        }
    }

    @objc static func resolve(_ entry: NSDictionary, application app: String?) -> CommandAction {
        let title = entry["Command"] as? String ?? ""
        guard (entry["IsAction"] as? NSNumber)?.boolValue == true else {
            guard let code = entry["KeyCode"] as? NSNumber, (0...Int(UInt16.max)).contains(code.intValue)
            else { return CommandAction(.none) }
            let flags = (entry["ModifierFlags"] as? NSNumber)?.uint64Value ?? 0
            return CommandAction(.physicalKey, code: code.int32Value, flags: CGEventFlags(rawValue: flags), activate: true)
        }

        func key(_ name: String, _ flags: CGEventFlags = .maskCommand, activate: Bool = false) -> CommandAction {
            CommandAction(.key, name, flags: flags, activate: activate)
        }
        let live = continuous(title)
        if live != .none { return CommandAction(live) }
        switch title {
        case "-": return CommandAction(.none)
        case "Next Tab": return key("Tab", .maskControl)
        case "Previous Tab": return key("Tab", [.maskControl, .maskShift])
        case "Open Link in New Tab": return CommandAction(.click, flags: .maskCommand)
        case "Select Tab Above Cursor": return CommandAction(.selectTab)
        case "Full Screen":
            if app == "Finder" { return CommandAction(.none, activate: true) }
            return key("F", [.maskCommand, app == "Terminal" ? .maskAlternate : .maskControl], activate: true)
        case "Open Recently Closed Tab": return app == "Safari" ? key("Z") : key("T", [.maskShift, .maskCommand])
        case "Close / Close Tab": return key("W", activate: true)
        case "Quit": return app == "Finder" ? CommandAction(.closeFinderWindows) : key("Q", activate: true)
        case "Hide": return key("H", activate: true)
        case "Minimize": return CommandAction(.minimize, activate: true)
        case "Zoom": return CommandAction(.zoom, activate: true)
        case "Un-Maximize": return CommandAction(.tile, code: 0)
        case "Maximize": return CommandAction(.tile, code: 1)
        case "Maximize Left": return CommandAction(.tile, code: 2)
        case "Maximize Right": return CommandAction(.tile, code: 3)
        case "Copy": return key("C")
        case "Paste": return key("V")
        case "New": return key("N")
        case "New Tab": return key("T")
        case "Open": return key("O")
        case "Save": return key("S")
        case "Launch Finder", "Launch Browser", "Dashboard": return CommandAction(.launch, title)
        case "Left Click": return CommandAction(.click, code: 0)
        case "Right Click": return CommandAction(.click, code: 1)
        case "Middle Click": return CommandAction(.click, code: 2)
        case "Show Desktop": return CommandAction(.dock, "com.apple.showdesktop.awake")
        case "Application Windows": return CommandAction(.dock, "com.apple.expose.front.awake")
        case "Mission Control": return CommandAction(.dock, "com.apple.expose.awake")
        case "Launchpad": return CommandAction(.dock, "com.apple.launchpad.toggle")
        case "Application Switcher": return CommandAction(.dock, "com.apple.appswitcher.awake")
        case "Refresh":
            if app == "Mail" { return key("N", [.maskShift, .maskCommand], activate: true) }
            if app == "Preview" || app == "iChat" { return CommandAction(.none, activate: true) }
            return key("R", activate: true)
        case "Scroll to Top", "Scroll to Bottom":
            return key(title == "Scroll to Top" ? "Home" : "End", app == "Microsoft Word" ? .maskCommand : [], activate: true)
        case "Play / Pause": return CommandAction(.media, code: NX_KEYTYPE_PLAY)
        case "Next": return CommandAction(.media, code: NX_KEYTYPE_NEXT)
        case "Previous": return CommandAction(.media, code: NX_KEYTYPE_PREVIOUS)
        case "Volume Up": return CommandAction(.media, code: NX_KEYTYPE_SOUND_UP)
        case "Volume Down": return CommandAction(.media, code: NX_KEYTYPE_SOUND_DOWN)
        case "Brightness Up": return CommandAction(.media, code: NX_KEYTYPE_BRIGHTNESS_UP)
        case "Brightness Down": return CommandAction(.media, code: NX_KEYTYPE_BRIGHTNESS_DOWN)
        default:
            if let file = entry["OpenFilePath"] as? String { return CommandAction(.file, file) }
            if let url = entry["OpenURL"] as? String { return CommandAction(.website, url) }
            return CommandAction(.none)
        }
    }
}
