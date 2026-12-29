import SwiftUI
import BackgroundCheckCore

struct Tile: View {
    let value: String, title: String
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value).font(.system(size: 20, weight: .semibold, design: .rounded))
            Text(title).font(.caption).foregroundStyle(.secondary).lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 12).padding(.vertical, 10)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color.primary.opacity(0.06)))
    }
}

struct PopoverView: View {
    @ObservedObject var model: AppModel
    var openWindow: (MainView.Tab) -> Void = { _ in }

    var body: some View {
        let notes = model.notes
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 12) {
                Mark(alert: !notes.isEmpty).frame(width: 30, height: 30)
                    .foregroundStyle(notes.first.map { max($0.severity, .medium).color } ?? .green)
                VStack(alignment: .leading, spacing: 1) {
                    Text(notes.isEmpty ? L("All clear") : notes.count == 1 ? L("1 thing to review") : L("%d things to review", notes.count))
                        .font(.title3.weight(.semibold))
                    if let last = model.lastCheck {
                        Text(L("Checked %@", Format.short(last))).font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            HStack(spacing: 8) {
                Tile(value: "\(model.count(.startup))", title: L("Startup"))
                Tile(value: "\(model.count(.browsers))", title: L("Extensions"))
                Tile(value: "\(model.settingsInOrder)/\(model.settings.count)", title: L("Security"))
            }
            if !notes.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        SectionTitle(L("Review"))
                        Spacer()
                        if notes.contains(where: { if case .change = $0 { return true } else { return false } }) {
                            Button(L("Mark as reviewed")) { model.markReviewed() }
                                .buttonStyle(.plain).font(.caption).foregroundStyle(Color.accentColor)
                        }
                    }
                    ForEach(notes.prefix(5)) { note in
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Circle().fill(note.severity.color).frame(width: 7, height: 7)
                            Text(text(note)).font(.callout).lineLimit(2)
                            Spacer(minLength: 4)
                            Text(L(note.severity.title)).font(.caption).foregroundStyle(note.severity.color)
                        }
                    }
                }
            }
            VStack(alignment: .leading, spacing: 8) {
                SectionTitle(L("Recent changes"))
                if model.changes.isEmpty {
                    Text(L("No changes yet")).font(.callout).foregroundStyle(.secondary)
                }
                ForEach(model.changes.prefix(5)) { change in
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Image(systemName: change.kind.symbol).foregroundStyle(change.kind.color)
                        VStack(alignment: .leading, spacing: 0) {
                            Text(displayName(change.item)).font(.callout).lineLimit(1).truncationMode(.middle)
                            Text(displaySection(change.item)).font(.caption2).foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 4)
                        Text(Format.short(change.date)).font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            if let version = model.availableUpdate {
                Button(L("Version %@ is available", version)) { model.openReleasePage() }
                    .buttonStyle(.plain).font(.callout).foregroundStyle(Color.accentColor)
            }
            HStack(spacing: 8) {
                Button(L("Open")) { openWindow(.startup) }.buttonStyle(PillButtonStyle(prominent: true))
                Button(model.checking ? L("Checking…") : L("Check now")) { model.check() }
                    .buttonStyle(PillButtonStyle()).disabled(model.checking)
                Spacer()
                Button { openWindow(.settings) } label: { Image(systemName: "gearshape") }
                    .buttonStyle(.plain).foregroundStyle(.secondary).help(L("Settings"))
                Button { NSApp.terminate(nil) } label: { Image(systemName: "power") }
                    .buttonStyle(.plain).foregroundStyle(.secondary).help(L("Quit BackgroundCheck"))
            }
        }
        .padding(16)
        .frame(width: 340)
    }

    func text(_ note: Note) -> String {
        switch note {
        case .setting(let item): return "\(L(item.name)): \(L(item.detail))"
        case .change(let change):
            return (change.kind == .added ? L("New") : L("Changed")) + ": " + displayName(change.item)
        case .stale(let date):
            return date.map { L("Not checked since %@", Format.short($0)) } ?? L("Not checked yet")
        }
    }
}
