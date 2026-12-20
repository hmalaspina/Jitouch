import AppKit

@MainActor
@objc(JitouchAppDelegate)
final class AppDelegate: NSObject, NSApplicationDelegate {
    // MainMenu.xib connects its existing window to this outlet.
    @IBOutlet weak var window: NSWindow?
    private var engine: Gesture?
    private var item: NSStatusItem?
    private var reloadSource: DispatchSourceSignal?
    private var pendingSaveAlert = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        NotificationCenter.default.addObserver(self, selector: #selector(saveFailed),
            name: Notification.Name(JTSettingsSaveFailed), object: nil)
        Settings.loadPreferences()
        refreshMenu()
        engine = Gesture()
        JTRequestMacControl()

        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(reload),
            name: NSWorkspace.didWakeNotification, object: nil)
        signal(SIGHUP, SIG_IGN)
        let source = DispatchSource.makeSignalSource(signal: SIGHUP, queue: .main)
        source.setEventHandler { [weak self] in self?.reload() }
        reloadSource = source
        source.activate()
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        engine?.retryEventTapIfNeeded()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        preferences(nil)
        return false
    }

    func applicationWillTerminate(_ notification: Notification) {
        reloadSource?.cancel()
        NotificationCenter.default.removeObserver(self)
        NSWorkspace.shared.notificationCenter.removeObserver(self)
    }

    @objc private func reload() { engine?.reload() }

    @objc private func preferences(_ sender: Any?) {
        PrefsWindowController.shared()?.showWindow(sender)
    }

    @objc func switchChange(_ sender: Any?) {
        guard Settings.toggleGestures() else { return }
        refreshMenu()
        PrefsWindowController.shared()?.refreshFromSettings(includingMappings: false)
        if !Settings.gesturesEnabled() { turnOffGestures() }
    }

    @objc func refreshMenu() {
        guard Settings.showsIcon() else {
            if let item { NSStatusBar.system.removeStatusItem(item) }
            item = nil
            return
        }
        let status = item ?? NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if item == nil {
            let menu = NSMenu()
            menu.addItem(withTitle: "", action: #selector(switchChange), keyEquivalent: "").target = self
            menu.addItem(withTitle: "Open Preferences…", action: #selector(preferences), keyEquivalent: "").target = self
            menu.addItem(.separator())
            menu.addItem(withTitle: "Quit Jitouch", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "").target = NSApp
            status.menu = menu
            item = status
        }
        let enabled = Settings.gesturesEnabled()
        status.menu?.item(at: 0)?.title = enabled ? "Turn Jitouch Off" : "Turn Jitouch On"
        let icon = NSImage(named: enabled ? "logosmall" : "logosmalloff")
        icon?.isTemplate = true
        status.button?.image = icon
    }

    @objc private func saveFailed() {
        guard !pendingSaveAlert else { return }
        pendingSaveAlert = true
        DispatchQueue.main.async { [weak self] in
            let alert = NSAlert()
            alert.messageText = "Jitouch couldn’t save your settings"
            alert.informativeText = "The change was not saved. Check available disk space and try again."
            alert.runModal()
            self?.pendingSaveAlert = false
        }
    }
}
