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
    case launchAgentUser, launchAgentSystem, launchDaemon, appItem, helper, authPlugin, kernelExtension
    case systemExtension, cron, shellFile, sshKeys, hosts, profile, browserExtension, setting

    public var group: WatchGroup {
        switch self {
        case .launchAgentUser, .launchAgentSystem, .launchDaemon, .appItem, .helper, .authPlugin,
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
        case .appItem: return "Started by an app"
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
    /// What a browser extension may use. Nil when it can't be read.
    public var access: Access?

    /// Path of the program exactly as written, for checks. `detail` is the cleaned text for display.
    public var program: String?
    public var launch: Launch?
    /// Who has signed the program. Nil when no single file can be checked.
    public var signer: Signer?
    /// The last signer seen while the program is missing, so that removing it for a while hides nothing.
    public var lastSigner: Signer?

    public enum Launch: String, Codable, Sendable {
        case plain
        /// Started with arguments or environment variables of its own.
        case customized
        /// A shell, an interpreter or a system tool that does what its arguments say.
        case command
        /// Loads extra code into the program through an environment variable.
        case injected
    }

    /// The file whose signature tells who made this item, or nil when no single file does.
    public var signedFile: String? {
        switch category {
        case .launchAgentUser, .launchAgentSystem, .launchDaemon, .appItem:
            guard let program, program.hasPrefix("/"), launch != .command, launch != .injected else { return nil }
            return program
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
    /// What a browser extension may use now and could not before.
    public var gained: Access?
    public var severity: Severity

    public init(date: Date, kind: Kind, item: Item, previous: String? = nil, gained: Access? = nil, severity: Severity = .medium) {
        self.id = UUID().uuidString
        self.date = date
        self.kind = kind
        self.item = item
        self.previous = previous
        self.gained = gained
        self.severity = severity
    }

    /// Entries written before severities existed count as medium.
    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(String.self, forKey: .id)
        date = try values.decode(Date.self, forKey: .date)
        kind = try values.decode(Kind.self, forKey: .kind)
        item = try values.decode(Item.self, forKey: .item)
        previous = try values.decodeIfPresent(String.self, forKey: .previous)
        gained = try values.decodeIfPresent(Access.self, forKey: .gained)
        severity = try values.decodeIfPresent(Severity.self, forKey: .severity) ?? .medium
    }
}

public struct Snapshot: Codable, Sendable {
    public var version = 1
    /// Categories this snapshot has seen. A category that is new to the snapshot is
    /// baselined silently, so an app update that adds a collector does not raise an alert storm.
    public var categories: Set<Category> = []
    public var items: [String: Item] = [:]
    /// Checks that have worked at least once.
    public var collectors: Set<String> = []
    public init() {}

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        version = try values.decode(Int.self, forKey: .version)
        categories = try values.decode(Set<Category>.self, forKey: .categories)
        items = try values.decode([String: Item].self, forKey: .items)
        collectors = try values.decodeIfPresent(Set<String>.self, forKey: .collectors) ?? []
    }
}

public struct Preferences: Codable, Equatable, Sendable {
    public var intervalMinutes = 60
    /// The lowest severity that raises a notification, or nil for none at all.
    public var notifyFrom: Severity? = .low
    public var sound = true
    public var groups: Set<WatchGroup> = Set(WatchGroup.allCases)
    public var muted: Set<String> = []
    /// Changes up to this moment have been reviewed. Newer decisions are in `kept`.
    public var reviewedAt = Date.distantPast
    /// Notes the user has looked at one by one and decided to keep.
    public var kept: Set<String> = []
    public var language = "system"
    public var checkForUpdates = true
    public var lastUpdateCheck = Date.distantPast
    public init() {}

    /// A setting missing from the file keeps its default, so adding one in an update never resets the rest.
    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        func read<T: Decodable>(_ key: CodingKeys, _ current: T) throws -> T {
            try values.decodeIfPresent(T.self, forKey: key) ?? current
        }
        intervalMinutes = try read(.intervalMinutes, intervalMinutes)
        // Written as null when notifications are off, which is different from not being there.
        if values.contains(.notifyFrom) { notifyFrom = try values.decode(Severity?.self, forKey: .notifyFrom) }
        sound = try read(.sound, sound)
        groups = try read(.groups, groups)
        muted = try read(.muted, muted)
        reviewedAt = try read(.reviewedAt, reviewedAt)
        kept = try read(.kept, kept)
        language = try read(.language, language)
        checkForUpdates = try read(.checkForUpdates, checkForUpdates)
        lastUpdateCheck = try read(.lastUpdateCheck, lastUpdateCheck)
    }

    public func encode(to encoder: Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(intervalMinutes, forKey: .intervalMinutes)
        try values.encode(notifyFrom, forKey: .notifyFrom)
        try values.encode(sound, forKey: .sound)
        try values.encode(groups, forKey: .groups)
        try values.encode(muted, forKey: .muted)
        try values.encode(reviewedAt, forKey: .reviewedAt)
        try values.encode(kept, forKey: .kept)
        try values.encode(language, forKey: .language)
        try values.encode(checkForUpdates, forKey: .checkForUpdates)
        try values.encode(lastUpdateCheck, forKey: .lastUpdateCheck)
    }

    private enum CodingKeys: String, CodingKey {
        case intervalMinutes, notifyFrom, sound, groups, muted, reviewedAt, kept, language, checkForUpdates, lastUpdateCheck
    }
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
