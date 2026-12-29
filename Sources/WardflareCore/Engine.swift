import Foundation

public struct CheckResult: Sendable {
    public var baselineCreated: Bool
    public var changes: [Change]
    public var snapshot: Snapshot
    public var failures: [CheckFailure]
}

public struct CheckFailure: Sendable {
    public var group: WatchGroup
    public var message: String
}

public final class Engine: @unchecked Sendable {
    public let store: Store
    public let environment: Environment
    private let lock = NSLock()

    public init(store: Store, environment: Environment = .live) {
        self.store = store
        self.environment = environment
    }

    /// Collects the current state, records what changed since the last check and saves the new state.
    /// Changes are written to the log before the caller is told about them, so a failed notification
    /// can never lose one.
    public func check(now: Date = Date()) -> CheckResult {
        lock.lock()
        defer { lock.unlock() }
        let preferences = store.loadPreferences()
        var old = store.loadSnapshot()
        if let saved = old, saved.collectors.isEmpty {
            // Saved before collectors were listed: whatever covers its categories has worked before.
            old?.collectors = Set(Collectors.all.filter { saved.categories.isSuperset(of: $0.categories) }.map(\.id))
        }
        if old?.collectors.contains("browsers") == true {
            // Saved when all browsers but Safari were one check. It has worked before, so what is new now is news.
            old?.collectors.formUnion(Collectors.all.map(\.id).filter { $0.hasPrefix("browser ") })
        }
        var next = Snapshot()
        var failures: [CheckFailure] = []
        var firstSeen: [Item] = []

        for collector in Collectors.all {
            let active = collector.categories.filter { preferences.groups.contains($0.group) }
            // A switched-off group and a failed collector both keep their previous items:
            // otherwise a hiccup would read as "everything removed" and then "everything added".
            func carryOver(_ categories: [Category]) {
                guard let old else { return }
                for item in old.items.values where categories.contains(item.category) && collector.owns(item) { next.items[item.id] = item }
                next.categories.formUnion(old.categories.intersection(categories))
            }
            carryOver(collector.categories.filter { !active.contains($0) })
            guard !active.isEmpty else {
                if old?.collectors.contains(collector.id) == true { next.collectors.insert(collector.id) }
                continue
            }
            do {
                let items = try collector.collect(environment).filter { active.contains($0.category) }
                for item in items { next.items[item.id] = item }
                next.categories.formUnion(active)
                next.collectors.insert(collector.id)
                if let old, !old.collectors.contains(collector.id) { firstSeen += items }
            } catch {
                failures.append(CheckFailure(group: collector.categories[0].group, message: (error as? ShellError)?.message ?? "\(error)"))
                carryOver(active)
                if old?.collectors.contains(collector.id) == true { next.collectors.insert(collector.id) }
            }
        }

        for (id, item) in next.items where item.signer == .unknown {
            let before = old?.items[id]
            next.items[id]?.lastSigner = before?.signer == .unknown ? before?.lastSigner : before?.signer
        }

        // Access that can't be read right now is not access given up.
        for (id, item) in next.items where item.access == nil { next.items[id]?.access = old?.items[id]?.access }

        guard var old else {
            store.save(next)
            return CheckResult(baselineCreated: true, changes: [], snapshot: next, failures: failures)
        }
        // What a check finds the first time it works is the starting point, not news.
        for item in firstSeen where old.items[item.id] == nil { old.items[item.id] = item }
        let changes = rated(Engine.diff(old: old, new: next, now: now), before: old)
        store.append(changes)
        store.save(next)
        return CheckResult(baselineCreated: false, changes: changes, snapshot: next, failures: failures)
    }

    private func rated(_ changes: [Change], before old: Snapshot) -> [Change] {
        // Read from the snapshot, not from the files as they are now: whatever replaced a program
        // must not get to vouch for itself.
        let teams = old.items.values.compactMap { item -> String? in
            guard case .developer(_, let team)? = item.signer, !team.isEmpty else { return nil }
            return team
        }
        return changes.map { change in
            var change = change
            change.severity = .of(change, knownTeams: Set(teams))
            return change
        }
    }

    /// The startup item is the same but the program behind it is not. Fields missing from an older
    /// snapshot don't count, and neither does a program that is missing right now.
    private static func runsSomethingElse(_ before: Item, _ item: Item) -> Bool {
        if let launch = before.launch, launch != item.launch { return true }
        guard let was = before.lastSigner ?? before.signer, let now = item.signer, now != .unknown else { return false }
        return !now.isSame(as: was)
    }

    public static func diff(old: Snapshot, new: Snapshot, now: Date) -> [Change] {
        var changes: [Change] = []
        for (id, item) in new.items where old.categories.contains(item.category) {
            if let before = old.items[id] {
                let gained = before.access.flatMap { item.access?.beyond($0) }
                if before.fingerprint != item.fingerprint || gained != nil || runsSomethingElse(before, item) {
                    changes.append(Change(date: now, kind: .changed, item: item, previous: before.fingerprint, gained: gained))
                }
            } else {
                changes.append(Change(date: now, kind: .added, item: item))
            }
        }
        for (id, item) in old.items where new.items[id] == nil && new.categories.contains(item.category) {
            changes.append(Change(date: now, kind: .removed, item: item))
        }
        return changes.sorted { ($0.item.category.rawValue, $0.item.name) < ($1.item.category.rawValue, $1.item.name) }
    }
}

/// What deserves the user's attention right now.
public enum Note: Identifiable, Hashable, Sendable {
    case setting(Item)
    case change(Change)
    case stale(Date?)
    /// Parts of the last check that did not work.
    case incomplete([WatchGroup])

    public var id: String {
        switch self {
        case .setting(let item): return "setting|" + item.id
        case .change(let change): return "change|" + change.id
        case .stale: return "stale"
        case .incomplete: return "incomplete"
        }
    }

    public var severity: Severity {
        switch self {
        case .setting(let item): return .ofSetting(item.name)
        case .change(let change): return change.severity
        case .stale, .incomplete: return .medium
        }
    }
}

public enum Attention {
    public static let window: TimeInterval = 7 * 86_400

    /// Only the latest change of an item is shown, so it also tells what happened before it that nobody has seen:
    /// what earlier updates gained, or that the whole extension is new.
    private static func withEarlierGains(_ change: Change, _ older: ArraySlice<Change>, _ preferences: Preferences) -> Change {
        guard var gained = change.gained else { return change }
        var change = change
        for earlier in older where earlier.item.id == change.item.id {
            guard earlier.kind != .removed, earlier.date > preferences.reviewedAt,
                  !preferences.kept.contains(Note.change(earlier).id) else { break }
            if earlier.kind == .added {
                change.kind = .added
                change.date = earlier.date
                gained = change.item.access ?? gained
                break
            }
            if let more = earlier.gained { gained = gained.adding(more) }
        }
        change.gained = change.item.access.map(gained.stillIn) ?? gained
        return change
    }

    /// A setting in the wrong state, a watcher that has stopped, and anything added or changed in
    /// the last week that is still there and that the user has neither reviewed nor muted. What rates
    /// high waits until it is reviewed, however long that takes.
    /// `changes` is newest first. The most severe notes come first.
    public static func notes(snapshot: Snapshot?, changes: [Change], preferences: Preferences,
                             lastCheck: Date?, failed: [WatchGroup] = [], now: Date = Date()) -> [Note] {
        var notes: [Note] = []
        if !failed.isEmpty { notes.append(.incomplete(failed)) }
        if let snapshot, preferences.groups.contains(.settings) {
            notes += snapshot.items.values
                .filter { $0.category == .setting && !SecuritySettings.isAsExpected($0) && !preferences.muted.contains($0.id) }
                .sorted { $0.name < $1.name }.map(Note.setting)
        }
        let staleAfter = TimeInterval(max(preferences.intervalMinutes, 60) * 60 * 2)
        if lastCheck.map({ now.timeIntervalSince($0) > staleAfter }) ?? true { notes.append(.stale(lastCheck)) }

        var seen = Set<String>()
        let recent = now.addingTimeInterval(-window)
        for (index, change) in changes.enumerated() where seen.insert(change.item.id).inserted {
            guard change.kind != .removed, change.item.category != .setting, change.date > preferences.reviewedAt,
                  change.date > recent || change.severity == .high,
                  !preferences.muted.contains(change.item.id) else { continue }
            notes.append(.change(withEarlierGains(change, changes[(index + 1)...], preferences)))
        }
        return Severity.allCases.reversed().flatMap { level in notes.filter { $0.severity == level && !preferences.kept.contains($0.id) } }
    }
}
