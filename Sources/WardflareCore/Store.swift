import Foundation

/// Everything Wardflare keeps lives in one folder: the snapshot, the change log and preferences.
public final class Store: @unchecked Sendable {
    public let directory: URL
    private let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        e.outputFormatting = [.sortedKeys]
        return e
    }()
    private let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }()

    /// True when the app's own files or the folders it checks have been pointed somewhere else.
    public static var isTrial: Bool {
        ["WARDFLARE_HOME", "WARDFLARE_SCAN_ROOT"].contains { !(ProcessInfo.processInfo.environment[$0] ?? "").isEmpty }
    }

    /// `WARDFLARE_HOME` overrides the folder, which is how tests and trial runs stay out of real data.
    public init(directory: URL? = nil) {
        if let directory {
            self.directory = directory
        } else if let override = ProcessInfo.processInfo.environment["WARDFLARE_HOME"], !override.isEmpty {
            self.directory = URL(fileURLWithPath: override)
        } else {
            self.directory = FileManager.default.homeDirectoryForCurrentUser
                .appendingPathComponent("Library/Application Support/Wardflare")
        }
    }

    /// The folder is created by the first write, so opening the app with made-up data leaves no trace.
    private func write(_ data: Data, to url: URL) {
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try? data.write(to: url, options: .atomic)
    }

    private var snapshotURL: URL { directory.appendingPathComponent("snapshot.json") }
    private var changesURL: URL { directory.appendingPathComponent("changes.jsonl") }
    private var preferencesURL: URL { directory.appendingPathComponent("preferences.json") }

    /// A file that can't be understood is set aside, so that saving over it never destroys it.
    private func read<T: Decodable>(_ type: T.Type, from url: URL) -> T? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        if let value = try? decoder.decode(type, from: data) { return value }
        let aside = url.deletingPathExtension().appendingPathExtension("damaged.json")
        try? FileManager.default.removeItem(at: aside)
        try? FileManager.default.moveItem(at: url, to: aside)
        return nil
    }

    public func loadSnapshot() -> Snapshot? {
        read(Snapshot.self, from: snapshotURL)
    }

    public func save(_ snapshot: Snapshot) {
        if let data = try? encoder.encode(snapshot) { write(data, to: snapshotURL) }
    }

    public func loadPreferences() -> Preferences {
        read(Preferences.self, from: preferencesURL) ?? Preferences()
    }

    public func save(_ preferences: Preferences) {
        if let data = try? encoder.encode(preferences) { write(data, to: preferencesURL) }
    }

    public func append(_ changes: [Change]) {
        guard !changes.isEmpty else { return }
        var text = ""
        for change in changes {
            if let data = try? encoder.encode(change) { text += String(decoding: data, as: UTF8.self) + "\n" }
        }
        if let handle = try? FileHandle(forWritingTo: changesURL) {
            defer { try? handle.close() }
            let size = (try? handle.seekToEnd()) ?? 0
            try? handle.write(contentsOf: Data(text.utf8))
            if size > 2_000_000 { trim() }
        } else {
            write(Data(text.utf8), to: changesURL)
        }
    }

    private func trim() {
        guard let text = try? String(contentsOf: changesURL, encoding: .utf8) else { return }
        try? Data((text.split(separator: "\n").suffix(2_000).joined(separator: "\n") + "\n").utf8).write(to: changesURL, options: .atomic)
    }

    /// Newest first.
    public func loadChanges(limit: Int = 500) -> [Change] {
        guard let text = try? String(contentsOf: changesURL, encoding: .utf8) else { return [] }
        return text.split(separator: "\n").suffix(limit).reversed().compactMap {
            try? decoder.decode(Change.self, from: Data($0.utf8))
        }
    }

    public func reset() {
        try? FileManager.default.removeItem(at: snapshotURL)
        try? FileManager.default.removeItem(at: changesURL)
    }
}
