import Foundation

/// How soon something deserves a look. It says nothing about whether the thing is malicious.
public enum Severity: Int, Codable, Comparable, CaseIterable, Sendable {
    case low, medium, high

    public static func < (a: Severity, b: Severity) -> Bool { a.rawValue < b.rawValue }

    public var title: String {
        switch self {
        case .low: return "Low"
        case .medium: return "Medium"
        case .high: return "High"
        }
    }

    /// A security setting that is not in its safe state.
    public static func ofSetting(_ name: String) -> Severity {
        switch name {
        case "FileVault", "System Integrity Protection", "Gatekeeper": return .high
        case "Automatic macOS updates": return .low
        default: return .medium
        }
    }

    /// `knownTeams` are the developers whose software already starts on this Mac.
    public static func of(_ change: Change, knownTeams: Set<String>) -> Severity {
        let item = change.item
        if item.category == .setting { return SecuritySettings.isAsExpected(item) ? .low : ofSetting(item.name) }
        if change.kind == .removed { return .low }
        switch item.category {
        case .sshKeys, .authPlugin: return .high
        case .profile: return item.id == "profile|mdm" && item.detail == "no" ? .low : .high
        case .launchAgentUser, .launchAgentSystem, .launchDaemon, .appItem, .helper, .kernelExtension:
            // A signature covers the program, not what it is told to do or to load.
            if item.launch == .command || item.launch == .injected { return .high }
            if let program = item.program, clean(program) != program { return .high }
            let trusted: Severity = item.launch == .customized ? .medium : .low
            switch item.signer {
            case .apple: return trusted
            case .developer(_, let team) where knownTeams.contains(team): return trusted
            case .developer: return .medium
            // Not signed, signed without an identity, tampered with, or missing.
            default: return .high
            }
        default: return .medium
        }
    }
}
