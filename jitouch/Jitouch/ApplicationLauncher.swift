import AppKit

@MainActor
@objc(JTApplicationLauncher)
final class ApplicationLauncher: NSObject {
    @objc(candidatesForCommand:)
    static func candidates(for command: String) -> [URL] {
        let workspace = NSWorkspace.shared
        let identifier: String
        var urls: [URL] = []
        switch command {
        case "Launch Finder":
            identifier = "com.apple.finder"
        case "Dashboard":
            identifier = "com.apple.dashboardlauncher"
        case "Launch Browser":
            // Resolve the HTTP handler locally. Only the application's file
            // URL is opened, without navigating to a website.
            if let probe = URL(string: "http://example.invalid/"),
               let browser = workspace.urlForApplication(toOpen: probe) {
                urls.append(browser)
            }
            identifier = "com.apple.Safari"
        default:
            return []
        }
        if let app = workspace.urlForApplication(withBundleIdentifier: identifier), !urls.contains(app) {
            urls.append(app)
        }
        return urls
    }

    @objc static func launch(_ command: String) {
        let apps = candidates(for: command)
        Task {
            for url in apps {
                do {
                    _ = try await NSWorkspace.shared.openApplication(at: url, configuration: .init())
                    return
                } catch {
                    continue
                }
            }
            NSSound.beep()
        }
    }
}
