import SwiftUI

@MainActor
@objc(JTDeviceActions)
protocol DeviceActions: AnyObject {
    func addCommand(forDevice device: Int32)
    func removeCommand(forDevice device: Int32)
    func addApplication(forDevice device: Int32)
    func restoreDefaults(forDevice device: Int32)
}

@MainActor
@objc(JTDevicePanel)
final class DevicePanel: NSObject, ObservableObject {
    @objc let device: Int32
    private weak var actions: DeviceActions?
    @Published private var state = Selection()

    private struct Selection: Equatable {
        var canAdd = false
        var canRemove = false
        var empty = false
    }

    @objc init(device: Int32, actions: DeviceActions) {
        self.device = device
        self.actions = actions
    }

    @objc var canAdd: Bool { state.canAdd }
    @objc var canRemove: Bool { state.canRemove }
    @objc var empty: Bool { state.empty }

    @objc func update(canAdd: Bool, canRemove: Bool, empty: Bool) {
        let next = Selection(canAdd: canAdd, canRemove: canRemove, empty: empty)
        if state != next { state = next }
    }

    @objc func addCommand() {
        if canAdd { actions?.addCommand(forDevice: device) }
    }

    @objc func removeCommand() {
        if canRemove { actions?.removeCommand(forDevice: device) }
    }

    @objc func addApplication() { actions?.addApplication(forDevice: device) }
    @objc func restoreDefaults() { actions?.restoreDefaults(forDevice: device) }

    @objc func makeView(model: SettingsModel, scroll: NSScrollView) -> NSView {
        let view = NSHostingView(rootView: DeviceSettingsView(panel: self, model: model, scroll: scroll))
        view.sizingOptions = []
        return view
    }
}

// Keep the same outline, delegate and command menus across SwiftUI updates.
// The editor owns disclosure, hover previews, inline editing and selection.
private struct MappingTable: NSViewRepresentable {
    let scroll: NSScrollView

    func makeNSView(context: Context) -> NSScrollView { scroll }
    func updateNSView(_ view: NSScrollView, context: Context) {}

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: NSScrollView, context: Context) -> CGSize? {
        proposal.replacingUnspecifiedDimensions(by: CGSize(width: 440, height: 300))
    }
}

private struct DeviceSettingsView: View {
    @ObservedObject var panel: DevicePanel
    @ObservedObject var model: SettingsModel
    let scroll: NSScrollView

    var body: some View {
        VStack(spacing: 10) {
            SettingsCard {
                if panel.device == CHARRECOGNITION {
                    recognitionOptions
                } else {
                    deviceOptions
                }
            }
            MappingTable(scroll: scroll)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .overlay {
                    if panel.empty {
                        Text("No gestures configured").foregroundStyle(.secondary).allowsHitTesting(false)
                    }
                }
            commands
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 16)
    }

    private var deviceOptions: some View {
        let mouse = panel.device == MAGICMOUSE
        let enabled = mouse ? $model.mouseEnabled : $model.trackpadEnabled
        let handedness = mouse ? $model.mouseLeftHanded : $model.trackpadLeftHanded
        return HStack {
            Toggle(mouse ? "Enable Magic Mouse gestures" : "Enable trackpad gestures", isOn: enabled)
                .toggleStyle(.checkbox)
            Spacer()
            Picker("Handedness", selection: handedness) {
                Text("Right-handed").tag(false)
                Text("Left-handed").tag(true)
            }
            .labelsHidden()
            .frame(width: 144)
            .disabled(!enabled.wrappedValue)
        }
        .frame(minHeight: 38)
    }

    @ViewBuilder private var recognitionOptions: some View {
        HStack(spacing: 20) {
            Toggle("Trackpad", isOn: $model.recognizeOnTrackpad)
                .frame(width: 100, alignment: .leading)
            Toggle("One finger", isOn: $model.oneFinger)
                .help("Rest your index finger on the trackpad, tap with your ring finger, then draw with your index finger.")
                .disabled(!model.recognizeOnTrackpad)
            Toggle("Two fingers", isOn: $model.twoFingers)
                .disabled(!model.recognizeOnTrackpad)
            Spacer(minLength: 0)
        }
        .toggleStyle(.checkbox)
        .frame(minHeight: 40)
        Divider()
        HStack {
            Toggle("Mouse", isOn: $model.recognizeOnMouse).toggleStyle(.checkbox)
            Spacer()
            Picker("Mouse button for drawing", selection: $model.drawWithRightButton) {
                Text("Middle button").tag(false)
                Text("Right button").tag(true)
            }
            .labelsHidden()
            .frame(width: 144)
            .disabled(!model.recognizeOnMouse)
        }
        .frame(minHeight: 40)
    }

    private var commands: some View {
        HStack(spacing: 8) {
            Button("Add gesture", systemImage: "plus", action: panel.addCommand)
                .labelStyle(.iconOnly)
                .help("Add gesture")
                .disabled(!panel.canAdd)
            Button("Remove selected gesture or application", systemImage: "minus", action: panel.removeCommand)
                .labelStyle(.iconOnly)
                .help("Remove selected gesture or application")
                .disabled(!panel.canRemove)
            Button("Add Application…", action: panel.addApplication)
            Spacer(minLength: 4)
            Button("Restore Defaults…", action: panel.restoreDefaults)
        }
        .buttonStyle(.bordered)
        .fixedSize(horizontal: false, vertical: true)
        .frame(minHeight: 32)
    }
}
