import SwiftUI
import BackgroundCheckCore

struct PopoverView: View {
    @ObservedObject var model: AppModel
    var openWindow: (MainView.Tab) -> Void = { _ in }
    var startReview: () -> Void = {}

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            StatusSummary(model: model, size: 30)
            CountTiles(model: model, open: openWindow)
            ReviewList(model: model, start: startReview)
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
}
