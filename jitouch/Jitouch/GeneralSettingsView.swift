import SwiftUI

struct SettingsCard<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        VStack(spacing: 0) { content }
            .padding(.horizontal, 14)
            .padding(.vertical, 2)
            .background(.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 13))
    }
}

struct GeneralSettingsView: View {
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
                    slider("Click speed", $model.clickSpeed, SettingsModel.clickSpeedRange, step: 0.03, "Slow", "Fast")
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
                        Slider(value: $model.fingerSpacing, in: SettingsModel.spacingRange) {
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
