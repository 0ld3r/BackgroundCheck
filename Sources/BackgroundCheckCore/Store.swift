import Foundation

/// Everything BackgroundCheck keeps lives in one folder: the snapshot, the change log and preferences.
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

    /// `BACKGROUNDCHECK_HOME` overrides the folder, which is how tests and trial runs stay out of real data.
    public init(directory: URL? = nil) {
        if let directory {
            self.directory = directory
        } else if let override = ProcessInfo.processInfo.environment["BACKGROUNDCHECK_HOME"], !override.isEmpty {
            self.directory = URL(fileURLWithPath: override)
        } else {
            self.directory = FileManager.default.homeDirectoryForCurrentUser
                .appendingPathComponent("Library/Application Support/BackgroundCheck")
        }
        try? FileManager.default.createDirectory(at: self.directory, withIntermediateDirectories: true)
    }

    private var snapshotURL: URL { directory.appendingPathComponent("snapshot.json") }
    private var changesURL: URL { directory.appendingPathComponent("changes.jsonl") }
    private var preferencesURL: URL { directory.appendingPathComponent("preferences.json") }

    public func loadSnapshot() -> Snapshot? {
        (try? Data(contentsOf: snapshotURL)).flatMap { try? decoder.decode(Snapshot.self, from: $0) }
    }

    public func save(_ snapshot: Snapshot) {
        if let data = try? encoder.encode(snapshot) { try? data.write(to: snapshotURL, options: .atomic) }
    }

    public func loadPreferences() -> Preferences {
        (try? Data(contentsOf: preferencesURL)).flatMap { try? decoder.decode(Preferences.self, from: $0) } ?? Preferences()
    }

    public func save(_ preferences: Preferences) {
        if let data = try? encoder.encode(preferences) { try? data.write(to: preferencesURL, options: .atomic) }
    }

    public func append(_ changes: [Change]) {
        guard !changes.isEmpty else { return }
        var text = ""
        for change in changes {
            if let data = try? encoder.encode(change) { text += String(decoding: data, as: UTF8.self) + "\n" }
        }
        if let handle = try? FileHandle(forWritingTo: changesURL) {
            defer { try? handle.close() }
            _ = try? handle.seekToEnd()
            try? handle.write(contentsOf: Data(text.utf8))
        } else {
            try? Data(text.utf8).write(to: changesURL, options: .atomic)
        }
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
