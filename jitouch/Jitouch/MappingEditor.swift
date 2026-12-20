import Foundation

// Keep unknown plist fields and untouched rows intact. AppKit owns selection
// by identity, so only replace the application and gesture being edited.
@objc(JTMappingEditor)
final class MappingEditor: NSObject {
    private struct Gesture {
        var fields: [String: Any]
        var name: String { fields["Gesture"] as? String ?? "" }
        var enabled: Bool {
            get { (fields["Enable"] as? NSNumber)?.boolValue ?? false }
            set { fields["Enable"] = newValue }
        }

        mutating func assign(_ action: Action) {
            fields["OpenFilePath"] = nil
            fields["OpenURL"] = nil
            fields["KeyCode"] = 0
            fields["ModifierFlags"] = 0
            fields["IsAction"] = true
            switch action {
            case let .shortcut(title, key, modifiers):
                fields["Command"] = title
                fields["IsAction"] = false
                fields["KeyCode"] = key
                fields["ModifierFlags"] = modifiers
            case let .command(title, file, website):
                fields["Command"] = title
                fields["OpenFilePath"] = file
                fields["OpenURL"] = website
            }
        }
    }

    private enum Action {
        case shortcut(String, NSNumber, NSNumber)
        case command(String, String?, String?)
    }

    private struct Application {
        var fields: [String: Any]
        var gestures: [Gesture]

        init?(_ row: NSDictionary) {
            guard let fields = row as? [String: Any],
                  let entries = fields["Gestures"] as? [[String: Any]] else { return nil }
            self.fields = fields
            gestures = entries.map(Gesture.init)
        }

        var row: NSDictionary {
            var result = fields
            result["Gestures"] = gestures.map { $0.fields as NSDictionary } as NSArray
            return result as NSDictionary
        }
    }

    private var rows: [NSDictionary]
    @objc var commands: NSArray { rows as NSArray }
    @objc private(set) var insertedIndex = NSNotFound

    @objc init(commands: [NSDictionary]) { rows = commands }

    private func edit(_ index: Int, _ change: (inout [Gesture]) -> Bool) -> Bool {
        guard rows.indices.contains(index), var app = Application(rows[index]),
              change(&app.gestures) else { return false }
        rows[index] = app.row
        return true
    }

    @objc func update(_ app: Int, gesture: Int, value: Any, file: String?, website: String?,
                      shortcut: NSDictionary?) -> Bool {
        edit(app) { list in
            guard list.indices.contains(gesture) else { return false }
            if let shortcut {
                guard let title = shortcut["Command"] as? String,
                      let code = shortcut["KeyCode"] as? NSNumber,
                      let flags = shortcut["ModifierFlags"] as? NSNumber else { return false }
                list[gesture].assign(.shortcut(title, code, flags))
            } else if let title = value as? String {
                list[gesture].assign(.command(title, file, website))
            } else if let enabled = value as? NSNumber {
                list[gesture].enabled = enabled.boolValue
            } else { return false }
            return true
        }
    }

    @objc func toggleAll(_ app: Int) -> Bool {
        edit(app) { list in
            let enable = list.contains { !$0.enabled }
            for index in list.indices { list[index].enabled = enable }
            return !list.isEmpty
        }
    }

    @objc func remove(_ app: Int, gesture: Int) -> Bool {
        if gesture == NSNotFound {
            guard rows.indices.contains(app) else { return false }
            rows.remove(at: app)
            return true
        }
        return edit(app) { list in
            guard list.indices.contains(gesture) else { return false }
            list.remove(at: gesture)
            return true
        }
    }

    @objc func appendApplication(_ name: String, path: String) -> Bool {
        guard !name.isEmpty, !rows.contains(where: { $0["Application"] as? String == name }) else { return false }
        rows.append(["Application": name, "Path": path, "Gestures": []])
        return true
    }

    @objc func insert(_ name: String, app: Int, replacing: Int, catalog: [String],
                      fixed: String?, wasFixed: Bool) -> Bool {
        edit(app) { list in
            guard let order = catalog.firstIndex(of: name),
                  !list.contains(where: { $0.name == name }) else { return false }
            var gesture = Gesture(fields: [:])
            if replacing != NSNotFound {
                guard list.indices.contains(replacing) else { return false }
                gesture = list.remove(at: replacing)
            } else {
                gesture.enabled = true
            }
            if replacing == NSNotFound || fixed != nil || wasFixed {
                gesture.assign(.command(fixed ?? "-", nil, nil))
            }
            gesture.fields["Gesture"] = name
            insertedIndex = list.firstIndex { (catalog.firstIndex(of: $0.name) ?? Int.max) > order } ?? list.count
            list.insert(gesture, at: insertedIndex)
            return true
        }
    }
}
