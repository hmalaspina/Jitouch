import AppKit
import ApplicationServices

/// Accessed on the serial command queue. AX can vend several equivalent
/// references for one window, so use CFEqual rather than pointer identity.
@objc(JTWindowHistory)
final class WindowHistory: NSObject {
    private struct Entry {
        let window: AXUIElement
        let saved: NSRect
        let current: NSRect
    }

    private let capacity: Int
    private var entries: [Entry] = []

    @objc init(capacity: Int) {
        self.capacity = max(1, capacity)
    }

    private func take(_ window: AXUIElement) -> Entry? {
        guard let index = entries.lastIndex(where: { CFEqual($0.window, window) }) else { return nil }
        return entries.remove(at: index)
    }

    @objc(recordWindow:before:after:)
    func record(_ window: AXUIElement, before: NSRect, after: NSRect) {
        // Preserve the original frame across repeated tiling commands. A
        // manual move or resize starts a new restore point.
        let previous = take(window)
        let saved = previous.flatMap { $0.current == before ? $0.saved : nil } ?? before
        if entries.count == capacity { entries.removeFirst() }
        entries.append(Entry(window: window, saved: saved, current: after))
    }

    @objc(restoreWindow:current:)
    func restore(_ window: AXUIElement, current: NSRect) -> NSValue? {
        guard let entry = take(window), entry.current == current else { return nil }
        return NSValue(rect: entry.saved)
    }
}
