import SwiftUI

@MainActor
@objc(JTSettingsActions)
protocol SettingsActions: AnyObject {
    func savePreference(_ key: String, value: NSNumber)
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

    @objc var recognizeOnTrackpad: Bool {
        get { values["enCharRegTP"]?.boolValue == true }
        set { actions?.savePreference("enCharRegTP", value: NSNumber(value: newValue)) }
    }

    @objc var logLevel: Int {
        get { values["LogLevel"]?.intValue ?? 0 }
        set { actions?.savePreference("LogLevel", value: NSNumber(value: newValue)) }
    }

    // Faster taps use a smaller stored time interval.
    @objc var clickSpeed: Double {
        get { 0.5 - (values["ClickSpeed"]?.doubleValue ?? 0.25) }
        set { actions?.savePreference("ClickSpeed", value: NSNumber(value: Float(0.5 - newValue))) }
    }

    @objc var sensitivity: Double {
        get { values["Sensitivity"]?.doubleValue ?? 4.6666 }
        set { actions?.savePreference("Sensitivity", value: NSNumber(value: Float(newValue))) }
    }

    @objc var fingerSpacing: Double {
        get { values["charRegIndexRingDistance"]?.doubleValue ?? 0.33 }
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

struct SettingsCard<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        VStack(spacing: 0) { content }
            .padding(.horizontal, 14)
            .padding(.vertical, 2)
            .background(.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 13))
    }
}

private struct GeneralSettingsView: View {
    @ObservedObject var model: SettingsModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                section("Jitouch") {
                    toggle("Enable gestures", $model.gesturesEnabled)
                    Divider()
                    toggle("Show menu bar icon", $model.showIcon)
                    Divider()
                    toggle("Launch at login", $model.launchAtLogin)
                        .help(model.loginHelp)
                    Divider()
                    HStack {
                        Text("Log level")
                        Spacer()
                        Picker("Log level", selection: $model.logLevel) {
                            ForEach(-1...3, id: \.self) { level in
                                Text(["Error", "Default", "Info", "Debug", "Trace"][level + 1]).tag(level)
                            }
                        }
                        .labelsHidden()
                        .frame(width: 112)
                        .controlSize(.small)
                    }
                    .frame(minHeight: 40)
                    Divider()
                    permission
                }
                section("Tracking") {
                    slider("Click speed", $model.clickSpeed, 0.1...0.4, step: 0.03, "Slow", "Fast")
                    Divider()
                    slider("Sensitivity", $model.sensitivity, 4...10, step: 6.0 / 9.0, "High", "Low")
                }
                .disabled(!model.gesturesEnabled)
                section("Recognition") {
                    toggle("Recognize characters on trackpad", $model.recognizeOnTrackpad)
                    Divider()
                    HStack(spacing: 8) {
                        Text("Finger spacing")
                        Button("Calibrate…", action: model.calibrate).controlSize(.small)
                        Spacer(minLength: 0)
                        Slider(value: $model.fingerSpacing, in: 0.05...0.6) {
                            Text("Finger spacing")
                        } minimumValueLabel: { Text("Narrow") } maximumValueLabel: { Text("Wide") }
                        .labelsHidden()
                        .controlSize(.small)
                        .frame(maxWidth: 340)
                    }
                    .frame(minHeight: 42)
                }
            }
            .frame(maxWidth: 660)
            .padding(.horizontal, 24)
            .padding(.vertical, 14)
            .frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.basedOnSize)
    }

    private func section(_ title: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(title).fontWeight(.semibold).padding(.leading, 4)
            SettingsCard(content: content)
        }
    }

    private func toggle(_ title: String, _ binding: Binding<Bool>) -> some View {
        HStack {
            Text(title)
            Spacer()
            Toggle(title, isOn: binding).labelsHidden().toggleStyle(.switch).controlSize(.small)
        }
        .frame(minHeight: 40)
    }

    private func slider(_ title: String, _ binding: Binding<Double>, _ range: ClosedRange<Double>,
                        step: Double, _ start: String, _ end: String) -> some View {
        HStack {
            Text(title).frame(minWidth: 92, alignment: .leading)
            Spacer(minLength: 8)
            Slider(value: binding, in: range, step: step) {
                Text(title)
            } minimumValueLabel: { Text(start) } maximumValueLabel: { Text(end) }
            .labelsHidden()
            .controlSize(.small)
            .frame(maxWidth: 340)
        }
        .frame(minHeight: 42)
    }

    private var permission: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(model.permissionStatus)
                Spacer(minLength: 6)
                Button("Show in Finder", action: model.revealApp)
                Button("Open Settings…", action: model.openSettings)
            }
            .controlSize(.small)
            Text(model.permissionHelp)
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.vertical, 9)
    }
}
