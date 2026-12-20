// Immutable snapshot for one device. The editor owns the mutable source tree.
import Foundation

@objc(JTCommandResolver)
final class CommandResolver: NSObject {
    private struct Binding {
        let enabled: Bool
        let entry: NSDictionary

        init(_ dictionary: [String: Any]) {
            enabled = (dictionary["Enable"] as? NSNumber)?.boolValue == true
            entry = NSDictionary(dictionary: dictionary, copyItems: true)
        }
    }

    private typealias Rules = [String: Binding]
    private let applications: [String: Rules]
    private let global: Rules
    private let overrides: Set<String>

    @objc init(commands: NSArray) {
        var applications: [String: Rules] = [:]
        for case let app as NSDictionary in commands {
            guard var name = app["Application"] as? String,
                  let gestures = app["Gestures"] as? NSArray else { continue }
            switch name {
            case "Chrome": name = "Google Chrome"
            case "Word": name = "Microsoft Word"
            default: break
            }
            var rules: Rules = [:]
            for case let entry as [String: Any] in gestures {
                guard let gesture = entry["Gesture"] as? String else { continue }
                rules[gesture] = Binding(entry)
            }
            applications[name] = rules
        }
        self.applications = applications
        global = applications["All Applications"] ?? [:]
        // Even a disabled override changes click filtering for that app.
        overrides = Set(applications.lazy.filter { $0.key != "All Applications" }.flatMap { $0.value.keys })
    }

    @objc(needsApplicationForGesture:)
    func needsApplication(for gesture: String) -> Bool {
        overrides.contains(gesture)
    }

    @objc(mappingForApplication:gesture:includeUnassigned:)
    func mapping(application: String?, gesture: String, includeUnassigned: Bool) -> NSDictionary? {
        if let application, let rules = applications[application] {
            if let exact = rules[gesture] {
                if exact.enabled { return exact.entry }
                // A disabled click suppresses fallback. Normal actions may
                // still match an app-wide rule or the global binding.
                if !includeUnassigned { return nil }
            }
            if includeUnassigned, let fallback = rules["All Unassigned Gestures"], fallback.enabled {
                return fallback.entry
            }
        }
        guard let binding = global[gesture], binding.enabled else { return nil }
        return binding.entry
    }
}
