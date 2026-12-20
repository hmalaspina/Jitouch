//  Copyright 2021 Supasorn Suwajanakorn and Sukolsak Sakshuwong. All rights reserved.

import Foundation

/// Keeps the plist compatible with the original Jitouch preference domain.
/// The domain and sync operation are supplied by the app or the isolated test runner.
@objc(JTPreferenceStore)
final class PreferenceStore: NSObject {

    @objc(writeValues:domain:synchronize:)
    static func write(_ values: [String: Any], domain: String, synchronize: () -> Bool) -> Bool {
        let keys = Array(values.keys)
        let previous = CFPreferencesCopyMultiple(keys as CFArray, domain as CFString, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
            as? [String: Any] ?? [:]
        CFPreferencesSetMultiple(values as CFDictionary, nil, domain as CFString, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
        if synchronize() { return true }

        // Failed writes may still be pending in the CFPreferences cache.
        let missing = keys.filter { previous[$0] == nil }
        CFPreferencesSetMultiple(previous as CFDictionary, missing as CFArray, domain as CFString, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
        return false
    }

    @objc(loadDomain:seed:)
    static func load(domain: String, seed: ([String: Any]) -> Void) -> [String: Any] {
        let saved = CFPreferencesCopyMultiple(nil, domain as CFString, kCFPreferencesCurrentUser, kCFPreferencesAnyHost) as? [String: Any] ?? [:]
        let defaults = defaults()
        let missing = defaults.filter { saved[$0.key] == nil }
        if !missing.isEmpty { seed(missing) }

        // Only repair the runtime copy. Leave malformed stored values available
        // for recovery, and preserve unknown keys and deliberately empty arrays.
        var values = saved
        for (key, fallback) in defaults {
            let value = saved[key] ?? fallback
            switch key {
            case "TrackpadCommands", "MagicMouseCommands", "RecognitionCommands":
                values[key] = validatedCommands(value)
            case "Revision":
                values[key] = integer(value, in: 0...Double(Int32.max)) ? value : fallback
            case "LogLevel":
                values[key] = integer(value, in: -1...3) ? value : fallback
            case "ClickSpeed", "Sensitivity", "charRegIndexRingDistance":
                let number = (value as? NSNumber)?.floatValue ?? .nan
                let range: ClosedRange<Float>
                switch key {
                // The slider stores 0.5 - 0.4 with single-precision rounding.
                case "ClickSpeed": range = 0.099999...0.4
                case "Sensitivity": range = 4...10
                default: range = 0.05...0.6
                }
                values[key] = range.contains(number) ? value : fallback
            default:
                values[key] = integer(value, in: 0...1) ? value : 0
            }
        }
        if !(values["LastTab"] is String) { values.removeValue(forKey: "LastTab") }
        return values
    }

    @objc(websiteURL:)
    static func websiteURL(_ address: String) -> NSURL? {
        guard let url = NSURL(string: address),
              ["http", "https"].contains(url.scheme?.lowercased() ?? ""),
              let host = url.host, !host.isEmpty, url.user == nil, url.password == nil,
              (url.port?.intValue ?? 0) <= 65535 else { return nil }
        return url
    }

    @objc(isAppleScript:)
    static func isAppleScript(_ path: NSString) -> Bool {
        let ext = path.pathExtension.lowercased()
        return ext == "scpt" || ext == "scptd"
    }

    private static func integer(_ value: Any?, in range: ClosedRange<Double>) -> Bool {
        guard let number = (value as? NSNumber)?.doubleValue else { return false }
        return range.contains(number) && number.rounded(.towardZero) == number
    }

    private static func validMapping(_ entry: [String: Any]) -> Bool {
        guard let gesture = entry["Gesture"] as? String, !gesture.isEmpty,
              let command = entry["Command"] as? String, !command.isEmpty,
              integer(entry["Enable"], in: 0...1), integer(entry["IsAction"], in: 0...1)
        else { return false }
        if (entry["IsAction"] as? NSNumber)?.boolValue != true || entry["KeyCode"] != nil {
            guard integer(entry["KeyCode"], in: 0...Double(UInt16.max)) else { return false }
        }
        if let flags = entry["ModifierFlags"], !integer(flags, in: 0...Double(UInt32.max)) { return false }
        if let path = entry["OpenFilePath"] {
            guard (path as? NSString)?.isAbsolutePath == true, entry["OpenURL"] == nil else { return false }
        }
        if let address = entry["OpenURL"] {
            guard let string = address as? String, websiteURL(string) != nil else { return false }
        }
        return true
    }

    private static func validatedCommands(_ value: Any) -> NSArray {
        guard let apps = value as? [Any] else { return [] }
        // NSOutlineView identifies its rows by object identity. Materialize
        // the Objective-C containers once, before the editor starts reading.
        let result = NSMutableArray()
        for case var app as [String: Any] in apps {
            guard let name = app["Application"] as? String, !name.isEmpty,
                  app["Path"] == nil || app["Path"] is String,
                  let gestures = app["Gestures"] as? [Any] else { continue }
            let entries = NSMutableArray()
            for case let entry as [String: Any] in gestures where validMapping(entry) {
                entries.add(entry as NSDictionary)
            }
            app["Gestures"] = entries
            result.add(app as NSDictionary)
        }
        return result
    }

    private static func defaults() -> [String: Any] {
        [
            "enAll": 1, "ClickSpeed": Float(0.25), "Sensitivity": Float(4.6666),
            "ShowIcon": 1, "Revision": 26, "LogLevel": 0,
            "enTPAll": 1, "Handed": 0, "enMMAll": 1, "MMHanded": 0,
            "enCharRegTP": 0, "enCharRegMM": 0, "charRegMouseButton": 0,
            "charRegIndexRingDistance": Float(0.33), "enOneDrawing": 0, "enTwoDrawing": 1,
            "TrackpadCommands": defaultCommands(for: TRACKPAD) ?? [],
            "MagicMouseCommands": defaultCommands(for: MAGICMOUSE) ?? [],
            "RecognitionCommands": defaultCommands(for: CHARRECOGNITION) ?? []
        ]
    }

    @objc(defaultCommandsForDevice:)
    static func defaultCommands(for device: Int32) -> NSArray? {
        let bindings: [(String, String)]
        switch device {
        case TRACKPAD:
            bindings = [
                ("One-Fix Left-Tap", "Previous Tab"),
                ("One-Fix Right-Tap", "Next Tab"),
                ("One-Fix One-Slide", "Move / Resize"),
                ("One-Fix Two-Slide-Down", "Close / Close Tab"),
                ("One-Fix-Press Two-Slide-Down", "Quit"),
                ("Two-Fix Index-Double-Tap", "Refresh"),
                ("Three-Finger Tap", "Middle Click"),
                ("Pinky-To-Index", "Zoom"),
                ("Index-To-Pinky", "Minimize"),
            ]
        case MAGICMOUSE:
            bindings = [
                ("Middle-Fix Index-Near-Tap", "Next Tab"),
                ("Middle-Fix Index-Far-Tap", "Previous Tab"),
                ("Middle-Fix Index-Slide-Out", "Close / Close Tab"),
                ("Middle-Fix Index-Slide-In", "Refresh"),
                ("Three-Swipe-Up", "Show Desktop"),
                ("Three-Swipe-Down", "Mission Control"),
                ("V-Shape", "Move / Resize"),
                ("Middle Click", "Middle Click"),
            ]
        case CHARRECOGNITION:
            bindings = [
                ("B", "Launch Browser"),
                ("F", "Launch Finder"),
                ("N", "New"),
                ("O", "Open"),
                ("S", "Save"),
                ("T", "New Tab"),
                ("Up", "Copy"),
                ("Down", "Paste"),
                ("/ Up", "Maximize"),
                ("Left", "Maximize Left"),
                ("Right", "Maximize Right"),
                ("/ Down", "Un-Maximize"),
            ]
        default: return nil
        }
        let gestures: [[String: Any]] = bindings.map { gesture, command in
            ["Gesture": gesture, "Command": command, "IsAction": true,
             "ModifierFlags": 0, "KeyCode": 0, "Enable": 1]
        }
        return [["Application": "All Applications", "Path": "", "Gestures": gestures]]
    }
}
