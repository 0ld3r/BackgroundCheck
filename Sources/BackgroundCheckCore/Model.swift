import Foundation

/// What the user can switch on and off as a whole.
public enum WatchGroup: String, Codable, CaseIterable, Sendable {
    case startup, files, profiles, browsers, settings

    public var title: String {
        switch self {
        case .startup: return "Startup items and helpers"
        case .files: return "Shell, cron, SSH keys and hosts file"
        case .profiles: return "Configuration profiles and MDM"
        case .browsers: return "Browser extensions"
        case .settings: return "Security settings"
        }
    }
}

public enum Category: String, Codable, CaseIterable, Sendable {
    case launchAgentUser, launchAgentSystem, launchDaemon, helper, authPlugin, kernelExtension
    case systemExtension, cron, shellFile, sshKeys, hosts, profile, browserExtension, setting

    public var group: WatchGroup {
        switch self {
        case .launchAgentUser, .launchAgentSystem, .launchDaemon, .helper, .authPlugin,
             .kernelExtension, .systemExtension:
            return .startup
        case .cron, .shellFile, .sshKeys, .hosts: return .files
        case .profile: return .profiles
        case .browserExtension: return .browsers
        case .setting: return .settings
        }
    }

    /// English title, also the localization key.
    public var title: String {
        switch self {
        case .launchAgentUser: return "Launch agents (user)"
        case .launchAgentSystem: return "Launch agents (all users)"
        case .launchDaemon: return "Launch daemons"
        case .helper: return "Privileged helpers"
        case .authPlugin: return "Login plug-ins"
        case .kernelExtension: return "Kernel extensions"
        case .systemExtension: return "System extensions"
        case .cron: return "Cron"
        case .shellFile: return "Shell startup files"
        case .sshKeys: return "SSH authorized keys"
        case .hosts: return "Hosts file"
        case .profile: return "Profiles"
        case .browserExtension: return "Browser extensions"
        case .setting: return "Security settings"
        }
    }

    /// Categories whose items are files the app may move to the Trash.
    public var removable: Bool {
        switch self {
        case .launchAgentUser, .launchAgentSystem, .launchDaemon, .helper, .authPlugin: return true
        default: return false
        }
    }
}

public struct Item: Codable, Hashable, Identifiable, Sendable {
    public var id: String
    public var category: Category
    public var name: String
    /// Program path, extension id or setting value: whatever tells the user what this is.
    public var detail: String
    /// Display grouping such as "Chrome · Work". Empty means the category title.
    public var section: String
    public var path: String?
    /// Anything that makes the item "different" when it changes.
    public var fingerprint: String
    public var label: String?
    public var browser: String?
    public var profile: String?

    /// The file whose signature tells who made this item, or nil when no single file does.
    public var signedFile: String? {
        switch category {
        case .launchAgentUser, .launchAgentSystem, .launchDaemon:
            let program = detail.split(separator: " ").first.map(String.init) ?? ""
            return detail.hasPrefix("/") && !Collectors.isInterpreter(program) ? detail : nil
        case .helper, .authPlugin, .kernelExtension: return path
        default: return nil
        }
    }

    public init(category: Category, key: String, name: String, detail: String = "", section: String = "",
                path: String? = nil, fingerprint: String = "present", label: String? = nil,
                browser: String? = nil, profile: String? = nil) {
        self.id = category.rawValue + "|" + clean(key)
        self.category = category
        self.name = clean(name)
        self.detail = clean(detail)
        self.section = clean(section)
        self.path = path
        self.fingerprint = clean(fingerprint)
        self.label = label.map(clean)
        self.browser = browser
        self.profile = profile
    }
}

public struct Change: Codable, Identifiable, Hashable, Sendable {
    public enum Kind: String, Codable, Sendable { case added, removed, changed }
    public var id: String
    public var date: Date
    public var kind: Kind
    public var item: Item
    public var previous: String?

    public init(date: Date, kind: Kind, item: Item, previous: String? = nil) {
        self.id = UUID().uuidString
        self.date = date
        self.kind = kind
        self.item = item
        self.previous = previous
    }
}

public struct Snapshot: Codable, Sendable {
    public var version = 1
    /// Categories this snapshot has seen. A category that is new to the snapshot is
    /// baselined silently, so an app update that adds a collector does not raise an alert storm.
    public var categories: Set<Category> = []
    public var items: [String: Item] = [:]
    public init() {}
}

public struct Preferences: Codable, Equatable, Sendable {
    public var intervalMinutes = 60
    public var notify = true
    public var sound = true
    public var groups: Set<WatchGroup> = Set(WatchGroup.allCases)
    public var muted: Set<String> = []
    public var reviewedAt = Date.distantPast
    public var language = "system"
    public var checkForUpdates = true
    public var lastUpdateCheck = Date.distantPast
    public init() {}
}

/// Names and values come from files other software wrote (extension manifests, plists).
/// Control characters would break notifications and logs, so they never get past this point.
public func clean(_ text: String) -> String {
    var out = String.UnicodeScalarView()
    for scalar in text.unicodeScalars.prefix(300) {
        let bad = scalar.properties.generalCategory == .control
            || scalar.properties.generalCategory == .format
            || scalar.properties.generalCategory == .surrogate
            || scalar.properties.generalCategory == .lineSeparator
            || scalar.properties.generalCategory == .paragraphSeparator
        out.append(bad ? "?" : scalar)
    }
    return String(out)
}
