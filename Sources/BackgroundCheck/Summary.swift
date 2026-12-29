import BackgroundCheckCore
import SwiftUI

/// The state in one line, shown in the menu and at the top of the window.
struct StatusSummary: View {
    @ObservedObject var model: AppModel
    let size: CGFloat

    var body: some View {
        let notes = model.notes
        HStack(spacing: 12) {
            Mark(alert: !notes.isEmpty).frame(width: size, height: size)
                .foregroundStyle(notes.first.map { max($0.severity, .medium).color } ?? .green)
            VStack(alignment: .leading, spacing: 1) {
                Text(notes.isEmpty ? L("All clear") : notes.count == 1 ? L("1 thing to review") : L("%d things to review", notes.count))
                    .font(.title3.weight(.semibold)).lineLimit(1)
                if let last = model.lastCheck {
                    Text(L("Checked %@", Format.short(last))).font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// The three counts. Each one leads to its own tab.
struct CountTiles: View {
    @ObservedObject var model: AppModel
    let open: (MainView.Tab) -> Void

    var body: some View {
        HStack(spacing: 8) {
            tile("\(model.count(.startup))", .startup)
            tile("\(model.count(.browsers))", .extensions)
            tile("\(model.settingsInOrder)/\(model.settings.count)", .security)
        }
    }

    private func tile(_ value: String, _ tab: MainView.Tab) -> some View {
        Button { open(tab) } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text(value).font(.system(size: 20, weight: .semibold, design: .rounded))
                Text(L(tab.title)).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 12).padding(.vertical, 10)
            .background(RoundedRectangle(cornerRadius: 10).fill(Color.primary.opacity(0.06)))
            .contentShape(RoundedRectangle(cornerRadius: 10))
        }
        .buttonStyle(.plain)
    }
}
