import SwiftUI

private struct NativeControl: NSViewRepresentable {
    let control: NSView
    func makeNSView(context: Context) -> NSView { control }
    func updateNSView(_ view: NSView, context: Context) {}
}

// Keep the modal session local to the dialog. Only its final selection
// crosses back into the editor, which checks for concurrent preference edits.
@MainActor
@objc(JTSettingsDialog)
final class SettingsDialog: NSObject, ObservableObject, NSWindowDelegate {
    @objc private(set) var preview: NSView?
    private var onSelection: ((String) -> String)?
    private var choices: [String] = []
    @Published private var hint = ""
    @Published @objc var selection = 0 {
        didSet {
            if choices.indices.contains(selection) { hint = onSelection?(choices[selection]) ?? "" }
        }
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        NSApp.stopModal(withCode: .cancel)
        return false
    }

    private func present(_ title: String, parent: NSWindow, focus: NSView? = nil,
                         @ViewBuilder content: () -> some View) -> NSApplication.ModalResponse {
        let view = NSHostingView(rootView: content().frame(width: 350).padding(20))
        let panel = NSPanel(contentRect: NSRect(origin: .zero, size: view.fittingSize),
                            styleMask: [.titled, .closable], backing: .buffered, defer: false)
        panel.title = title
        panel.delegate = self
        panel.contentView = view
        panel.setFrameOrigin(NSPoint(x: parent.frame.midX - panel.frame.width / 2,
                                     y: parent.frame.midY - panel.frame.height / 2))
        panel.makeKeyAndOrderFront(nil)
        view.layoutSubtreeIfNeeded()
        if let focus { panel.makeFirstResponder(focus) }
        defer {
            panel.orderOut(nil)
            panel.delegate = nil
            panel.contentView = nil
        }
        return NSApp.runModal(for: panel)
    }

    @objc func choose(_ title: String, parent: NSWindow, choices: [String], application: String?,
                      editing: Bool, preview: NSView?, onSelection: ((String) -> String)?) -> Int {
        guard !choices.isEmpty else { return NSNotFound }
        self.choices = choices
        self.preview = preview
        self.onSelection = onSelection
        selection = 0
        let result = present(title, parent: parent) {
            ChoiceView(dialog: self, application: application, editing: editing)
        }
        return result == .OK ? selection : NSNotFound
    }

    private struct ChoiceView: View {
        @ObservedObject var dialog: SettingsDialog
        let application: String?
        let editing: Bool

        var body: some View {
            VStack(spacing: 16) {
                if let application {
                    Text(application).font(.headline).lineLimit(1)
                }
                Picker(application == nil ? "Application" : "Gesture", selection: $dialog.selection) {
                    ForEach(dialog.choices.indices, id: \.self) { i in Text(dialog.choices[i]).tag(i) }
                }
                if let preview = dialog.preview {
                    ZStack {
                        NativeControl(control: preview).frame(width: preview.bounds.width, height: preview.bounds.height)
                        if preview.isHidden { Text("Applies to any gesture without a mapping.") }
                    }
                    Text(dialog.hint).font(.callout).foregroundStyle(.secondary)
                        .multilineTextAlignment(.center).frame(height: 48)
                }
                HStack {
                    Spacer()
                    Button("Cancel") { NSApp.stopModal(withCode: .cancel) }.keyboardShortcut(.cancelAction)
                    Button(editing ? "Save" : "Add") { NSApp.stopModal(withCode: .OK) }.keyboardShortcut(.defaultAction)
                }
            }
        }
    }

    @objc func capture(_ gesture: String, parent: NSWindow, field: NSView) -> Bool {
        present("Keyboard Shortcut — " + gesture, parent: parent, focus: field) {
            VStack(spacing: 16) {
                Text("Press the key combination, then click Save.")
                NativeControl(control: field).frame(height: 30)
                HStack {
                    Spacer()
                    // Return and Escape must remain available to the recorder.
                    Button("Cancel") { NSApp.stopModal(withCode: .cancel) }
                    Button("Save") { NSApp.stopModal(withCode: .OK) }
                }
            }
        } == .OK
    }

    @Published private var guide = ""
    @Published private var ready = false
    @objc func updateGuide(_ text: String, ready: Bool) {
        guide = text
        self.ready = ready
    }

    @objc func calibrate(_ parent: NSWindow) -> Int {
        present("Calibrate finger spacing", parent: parent) { CalibrationView(dialog: self) }.rawValue
    }

    private struct CalibrationView: View {
        @ObservedObject var dialog: SettingsDialog

        var body: some View {
            VStack(spacing: 16) {
                Text("Tap the trackpad with both fingers together, lifting them between taps. Keep using the same trackpad.")
                    .fixedSize(horizontal: false, vertical: true)
                Text(dialog.guide).fontWeight(.medium).multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity, minHeight: 72)
                    .background(.quaternary, in: RoundedRectangle(cornerRadius: 10))
                HStack {
                    Button("Use Default") { NSApp.stopModal(withCode: .init(rawValue: 1003)) }
                    Button("Start Over") { NSApp.stopModal(withCode: .alertThirdButtonReturn) }
                    Spacer()
                    Button("Cancel") { NSApp.stopModal(withCode: .cancel) }.keyboardShortcut(.cancelAction)
                    Button("Apply") { NSApp.stopModal(withCode: .alertFirstButtonReturn) }
                        .keyboardShortcut(.defaultAction).disabled(!dialog.ready)
                }.controlSize(.small)
            }
        }
    }
}
