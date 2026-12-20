import SwiftUI

@MainActor
@objc(JTSettingsActions)
protocol SettingsActions: AnyObject {
    func savePreference(_ key: String, value: NSNumber)
    func saveDeviceOptions(_ changes: [String: NSNumber])
    func changeLaunchAtLogin(_ enabled: Bool)
    func openAccessibilitySettings(_ sender: Any?)
    func revealJitouch(_ sender: Any?)
    func calibrateSpacing(_ sender: Any?)
}

/// The controller publishes values after saving, and also when the menu
/// changes them. The views never write a second set of defaults.
@MainActor
@objc(JTSettingsModel)
final class SettingsModel: NSObject, ObservableObject {
    private weak var actions: SettingsActions?
    @Published private var values: [String: NSNumber] = [:]
    @Published private var loginEnabled = false
    @Published private var approvalNeeded = false
    @Published private var trusted = false

    @objc init(actions: SettingsActions) {
        self.actions = actions
    }

    @objc func updatePreferences(_ preferences: NSDictionary) {
        var next: [String: NSNumber] = [:]
        for case (let key as String, let number as NSNumber) in preferences {
            next[key] = number
        }
        values = next
    }

    @objc func updateLogin(_ enabled: Bool, requiresApproval: Bool) {
        loginEnabled = enabled
        approvalNeeded = requiresApproval
    }

    @objc func updatePermission(_ granted: Bool) {
        trusted = granted
    }

    @objc var gesturesEnabled: Bool {
        get { values["enAll"]?.boolValue == true }
        set { actions?.savePreference("enAll", value: NSNumber(value: newValue)) }
    }

    @objc var showIcon: Bool {
        get { values["ShowIcon"]?.boolValue == true }
        set { actions?.savePreference("ShowIcon", value: NSNumber(value: newValue)) }
    }

    @objc var trackpadEnabled: Bool {
        get { values["enTPAll"]?.boolValue == true }
        set { actions?.saveDeviceOptions(["enTPAll": NSNumber(value: newValue)]) }
    }

    @objc var mouseEnabled: Bool {
        get { values["enMMAll"]?.boolValue == true }
        set { actions?.saveDeviceOptions(["enMMAll": NSNumber(value: newValue)]) }
    }

    @objc var trackpadLeftHanded: Bool {
        get { values["Handed"]?.boolValue == true }
        set { actions?.saveDeviceOptions(["Handed": NSNumber(value: newValue)]) }
    }

    @objc var mouseLeftHanded: Bool {
        get { values["MMHanded"]?.boolValue == true }
        set { actions?.saveDeviceOptions(["MMHanded": NSNumber(value: newValue)]) }
    }

    @objc var recognizeOnMouse: Bool {
        get { values["enCharRegMM"]?.boolValue == true }
        set { actions?.saveDeviceOptions(["enCharRegMM": NSNumber(value: newValue)]) }
    }

    @objc var drawWithRightButton: Bool {
        get { values["charRegMouseButton"]?.boolValue == true }
        set { actions?.saveDeviceOptions(["charRegMouseButton": NSNumber(value: newValue)]) }
    }

    @objc var oneFinger: Bool {
        get { values["enOneDrawing"]?.boolValue == true }
        set { setDrawingMode("enOneDrawing", enabled: newValue, alternate: "enTwoDrawing") }
    }

    @objc var twoFingers: Bool {
        get { values["enTwoDrawing"]?.boolValue == true }
        set { setDrawingMode("enTwoDrawing", enabled: newValue, alternate: "enOneDrawing") }
    }

    // Keep at least one drawing mode selected, including if saving fails.
    private func setDrawingMode(_ key: String, enabled: Bool, alternate: String) {
        var changes = [key: NSNumber(value: enabled)]
        if !enabled && values[alternate]?.boolValue != true { changes[alternate] = 1 }
        actions?.saveDeviceOptions(changes)
    }

    @objc var recognizeOnTrackpad: Bool {
        get { values["enCharRegTP"]?.boolValue == true }
        set { actions?.saveDeviceOptions(["enCharRegTP": NSNumber(value: newValue)]) }
    }

    @objc var logLevel: Int {
        get { values["LogLevel"]?.intValue ?? 0 }
        set { actions?.savePreference("LogLevel", value: NSNumber(value: newValue)) }
    }

    // Older versions saved Float values. Their rounded endpoints may fall
    // just outside the Double ranges used by SwiftUI sliders.
    static let clickSpeedRange = 0.1...0.4
    static let spacingRange = 0.05...0.6

    // Faster taps use a smaller stored time interval.
    @objc var clickSpeed: Double {
        get {
            let speed = 0.5 - (values["ClickSpeed"]?.doubleValue ?? 0.25)
            return min(max(speed, Self.clickSpeedRange.lowerBound), Self.clickSpeedRange.upperBound)
        }
        set { actions?.savePreference("ClickSpeed", value: NSNumber(value: Float(0.5 - newValue))) }
    }

    @objc var sensitivity: Double {
        get { values["Sensitivity"]?.doubleValue ?? 4.6666 }
        set { actions?.savePreference("Sensitivity", value: NSNumber(value: Float(newValue))) }
    }

    @objc var fingerSpacing: Double {
        get {
            let spacing = values["charRegIndexRingDistance"]?.doubleValue ?? 0.33
            return min(max(spacing, Self.spacingRange.lowerBound), Self.spacingRange.upperBound)
        }
        set { actions?.savePreference("charRegIndexRingDistance", value: NSNumber(value: Float(newValue))) }
    }

    @objc var launchAtLogin: Bool {
        get { loginEnabled }
        set { actions?.changeLaunchAtLogin(newValue) }
    }

    @objc var loginHelp: String {
        approvalNeeded ? "Allow Jitouch in System Settings → General → Login Items & Extensions." : ""
    }

    @objc var permissionStatus: String {
        trusted ? "Mac control granted" : "Mac control required"
    }

    @objc var permissionHelp: String {
        let pane: String
        if #available(macOS 27.3, *) {
            pane = "System & App Protection Override"
        } else {
            pane = "Accessibility"
        }
        return "In \(pane), allow Jitouch to control your Mac. If it’s missing, drag Jitouch.app from Finder into the list."
    }

    @objc func openSettings() { actions?.openAccessibilitySettings(nil) }
    @objc func revealApp() { actions?.revealJitouch(nil) }
    @objc func calibrate() { actions?.calibrateSpacing(nil) }

    @objc func makeGeneralView() -> NSView {
        let view = NSHostingView(rootView: GeneralSettingsView(model: self))
        view.sizingOptions = []
        return view
    }
}
