import Foundation

/// Goes through what is waiting, one at a time. New findings wait for the next round, so the count
/// the user sees does not move.
public struct ReviewQueue: Equatable, Sendable {
    public let ids: [String]
    private var skipped: Set<String> = []

    /// Nil when nothing waits for a decision.
    public init?(_ notes: [Note]) {
        ids = notes.filter { $0.item != nil }.map(\.id)
        if ids.isEmpty { return nil }
    }

    /// The first note that has neither been decided nor skipped. Decided ones are no longer in `notes`.
    public func current(in notes: [Note]) -> (note: Note, number: Int)? {
        for (index, id) in ids.enumerated() where !skipped.contains(id) {
            if let note = notes.first(where: { $0.id == id }) { return (note, index + 1) }
        }
        return nil
    }

    public mutating func skip(_ note: Note) { skipped.insert(note.id) }
}

extension Note {
    /// What the user can decide about. The other notes are about BackgroundCheck itself.
    public var item: Item? {
        switch self {
        case .setting(let item): return item
        case .change(let change): return change.item
        case .stale, .incomplete: return nil
        }
    }
}

extension Preferences {
    /// Marks the listed changes as seen. By id and not by time: a check that is still running may be
    /// about to add something the user has not seen.
    public mutating func keepChanges(in notes: [Note]) {
        for case .change(let change) in notes { kept.insert(Note.change(change).id) }
    }

    /// Drops decisions that no longer apply: a setting that was accepted as off and has since been on
    /// is news again when it is switched off.
    public mutating func forgetSettledReviews(snapshot: Snapshot, changes: [Change]) {
        let settings = snapshot.items.values.filter { $0.category == .setting && !SecuritySettings.isAsExpected($0) }
        kept.formIntersection(settings.map { Note.setting($0).id } + changes.map { Note.change($0).id })
    }
}
