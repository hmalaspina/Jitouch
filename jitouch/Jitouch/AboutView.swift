import SwiftUI

private struct AboutView: View {
    private let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String

    var body: some View {
        VStack(spacing: 12) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .scaledToFit()
                .frame(width: 96, height: 96)
                .accessibilityHidden(true)
            Text("Jitouch").font(.system(size: 22, weight: .bold))
            if let version {
                Text("Version \(version)").foregroundStyle(.secondary)
            }
            Text("""
                Supasorn Suwajanakorn · Sukolsak Sakshuwong · Aaron Kollasch
                Wei-Lung Dustin Tseng · Pakawat Phalitnonkiat · Matthew Green
                Benedikt Greipl · Glenn Hessel · Bob Madsen
                """)
                .font(.system(size: 12))
                .multilineTextAlignment(.center)
                .textSelection(.enabled)
            if let site = URL(string: "https://www.jitouch.com/") {
                Link("www.jitouch.com", destination: site)
            }
        }
        .padding()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

@MainActor
@objc(JTAboutPanel)
final class AboutPanel: NSObject {
    @objc static func makeView() -> NSView {
        let view = NSHostingView(rootView: AboutView())
        view.sizingOptions = []
        return view
    }
}
