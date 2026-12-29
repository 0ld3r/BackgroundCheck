import SwiftUI
import BackgroundCheckCore

struct MainView: View {
    enum Tab: String, CaseIterable {
        case startup, extensions, security, history, settings
        var title: String {
            switch self {
            case .startup: return "Startup"
            case .extensions: return "Extensions"
            case .security: return "Security"
            case .history: return "History"
            case .settings: return "Settings"
            }
        }
    }

    @ObservedObject var model: AppModel
    @State private var tab: Tab
    @State private var removing: Item?
    @State private var resetting = false
    /// Set while going through what is waiting, one at a time.
    @State private var review: ReviewQueue?
    /// Off when rendering screenshots: the renderer does not draw scroll view content.
    let scrolls: Bool

    init(model: AppModel, tab: Tab = .startup, reviewing: Bool = false, scrolls: Bool = true) {
        self.model = model
        self.scrolls = scrolls
        _tab = State(initialValue: tab)
        _review = State(initialValue: reviewing ? ReviewQueue(model.notes) : nil)
    }

    var body: some View {
        Group {
            if let review, let (note, number) = review.current(in: model.notes) {
                ReviewView(model: model, note: note, number: number, total: review.ids.count,
                           remove: { removing = $0 }, skip: { self.review?.skip(note) }, close: { self.review = nil })
            } else {
                overview
            }
        }
        // A finished round must not open again by itself when something in it comes back.
        .onChange(of: review?.current(in: model.notes) == nil) { finished in if finished { review = nil } }
        .padding(18)
        .frame(width: 540)
        .frame(minHeight: scrolls ? 520 : nil, alignment: .top)
        .alert(L("Move to Trash?"), isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } })) {
            Button(L("Move to Trash"), role: .destructive) { if let item = removing { model.remove(item) } }
            Button(L("Cancel"), role: .cancel) {}
        } message: {
            Text(clean(removing?.path ?? ""))
        }
        .alert(L("Reset the baseline?"), isPresented: $resetting) {
            Button(L("Reset"), role: .destructive) { model.resetBaseline() }
            Button(L("Cancel"), role: .cancel) {}
        } message: {
            Text(L("History is cleared and the current state becomes the new starting point."))
        }
    }

    private var overview: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) {
                StatusSummary(model: model, size: 34)
                Spacer()
                if model.hasUnreviewedChanges {
                    Button(L("Mark as reviewed")) { model.markReviewed() }.buttonStyle(PillButtonStyle())
                }
                Button(model.checking ? L("Checking…") : L("Check now")) { model.check() }
                    .buttonStyle(PillButtonStyle(prominent: true)).disabled(model.checking)
            }
            CountTiles(model: model) { tab = $0 }
            ReviewList(model: model) { review = ReviewQueue(model.notes) }
            Choice(options: Tab.allCases.map { ($0, L($0.title)) }, selection: $tab)
            if let message = model.message {
                Text(message.text).font(.callout).foregroundStyle(.orange)
            }
            if scrolls {
                ScrollView { content.padding(.bottom, 10) }
            } else {
                content
            }
        }
    }

    @ViewBuilder var content: some View {
        switch tab {
        case .startup: itemList(model.sections { $0.category.group == .startup }, empty: L("No startup items found"))
        case .extensions: itemList(model.sections { $0.category == .browserExtension }, empty: L("No browser extensions found"))
        case .security: security
        case .history: history
        case .settings: SettingsView(model: model, resetting: $resetting)
        }
    }

    func itemList(_ sections: [(String, [Item])], empty: String) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            if sections.isEmpty { Text(empty).font(.callout).foregroundStyle(.secondary) }
            ForEach(sections, id: \.0) { title, items in
                VStack(alignment: .leading, spacing: 6) {
                    SectionTitle(title)
                    ForEach(items) { item in row(item) }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    func row(_ item: Item) -> some View {
        let signer = signerText(item.signer)
        let muted = model.preferences.muted.contains(item.id)
        return Card {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 5) {
                        if let severity = model.severity(of: item) {
                            Circle().fill(severity.color).frame(width: 7, height: 7).accessibilityLabel(L(severity.title))
                        }
                        Text(item.name).font(.callout).lineLimit(1).truncationMode(.middle)
                        if muted { Image(systemName: "bell.slash").font(.caption2).foregroundStyle(.secondary) }
                    }
                    if item.category != .browserExtension, !item.detail.isEmpty, item.detail != item.path || item.category != .helper {
                        Text(item.detail).font(.caption2).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                    }
                    if let signer {
                        Text(signer.text).font(.caption2).foregroundStyle(signer.warning ? Color.orange : Color.secondary).lineLimit(1)
                    }
                }
                Spacer(minLength: 8)
                if item.category.removable, !Removal.isOwn(item) {
                    Button(L("Remove")) { removing = item }.buttonStyle(SmallPillButtonStyle())
                } else if Removal.openCommands(for: item) != nil {
                    Button(L("Remove in browser")) { model.openInBrowser(item) }.buttonStyle(SmallPillButtonStyle())
                }
            }
        }
        .contextMenu {
            if item.path != nil { Button(L("Show in Finder")) { model.reveal(item) } }
            muteButton(item)
        }
    }

    func muteButton(_ item: Item) -> some View {
        Button(model.preferences.muted.contains(item.id) ? L("Notify about this item") : L("Do not notify about this item")) {
            model.toggleMute(item)
        }
    }

    var security: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 6) {
                SectionTitle(L("Security settings"))
                ForEach(model.settings) { item in
                    Card {
                        HStack(spacing: 10) {
                            Circle().fill(SecuritySettings.isAsExpected(item) ? Color.green : Color.orange).frame(width: 8, height: 8)
                            Text(L(item.name)).font(.callout)
                            if model.preferences.muted.contains(item.id) {
                                Image(systemName: "bell.slash").font(.caption2).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text(L(item.detail)).font(.callout).foregroundStyle(.secondary)
                        }
                    }
                    .contextMenu { muteButton(item) }
                }
            }
            itemList(model.sections { $0.category.group == .profiles || $0.category.group == .files }, empty: "")
        }
    }

    var history: some View {
        VStack(alignment: .leading, spacing: 6) {
            if model.changes.isEmpty { Text(L("No changes yet")).font(.callout).foregroundStyle(.secondary) }
            ForEach(model.changes.prefix(150)) { change in
                Card {
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Image(systemName: change.kind.symbol).foregroundStyle(change.kind.color)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(displayName(change.item)).font(.callout).lineLimit(1).truncationMode(.middle)
                            Text(displaySection(change.item)).font(.caption2).foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 8)
                        Text(Format.full(change.date)).font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct SettingsView: View {
    @ObservedObject var model: AppModel
    @Binding var resetting: Bool

    func toggle(_ title: String, _ value: Binding<Bool>) -> some View {
        Card { Toggle(isOn: value) { Text(title).font(.callout) }.toggleStyle(SwitchStyle()) }
    }

    private var about: some View {
        VStack(spacing: 12) {
            AppIcon().frame(width: 1024, height: 1024).scaleEffect(84 / 1024).frame(width: 68, height: 68)
            VStack(spacing: 2) {
                Text("BackgroundCheck").font(.title3.weight(.semibold))
                Text(L("Version %@", AppModel.version)).font(.callout).foregroundStyle(.secondary)
            }
            if let version = model.availableUpdate {
                Button(L("Get version %@", version)) { model.openReleasePage() }.buttonStyle(SmallPillButtonStyle())
            } else {
                Button(model.updateStatus ?? L("Check now")) { model.checkForUpdate(force: true) }.buttonStyle(SmallPillButtonStyle())
            }
            HStack(spacing: 18) {
                Button("GitHub") { model.openProjectPage() }
                Button(L("Report a bug")) { model.reportBug() }
                Button(L("License")) { model.showLicense() }
                Button(L("Privacy")) { model.openProjectPage("#privacy") }
            }
            .buttonStyle(.plain).font(.callout).foregroundStyle(Color.accentColor)
            Text(verbatim: "Copyright © 2026 0ld3r").font(.caption).foregroundStyle(.secondary)
        }
    }

    func preference<T>(_ path: WritableKeyPath<Preferences, T>) -> Binding<T> {
        Binding(get: { model.preferences[keyPath: path] }, set: { value in model.update { $0[keyPath: path] = value } })
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 6) {
                SectionTitle(L("General"))
                toggle(L("Open at login"), Binding(get: { model.launchAtLogin }, set: { model.setLaunchAtLogin($0) }))
                Card {
                    HStack {
                        Text(L("Check every")).font(.callout)
                        Spacer()
                        Choice(options: [(15, L("15 min")), (60, L("Hour")), (360, L("6 hours"))],
                               selection: Binding(get: { model.preferences.intervalMinutes },
                                                  set: { value in model.update { $0.intervalMinutes = value }; model.reschedule() }))
                    }
                }
                Card {
                    HStack {
                        Text(L("Language")).font(.callout)
                        Spacer()
                        Choice(options: Language.available.map { ($0.0, $0.0 == "system" ? L("System") : $0.1) },
                               selection: preference(\.language))
                    }
                }
            }
            VStack(alignment: .leading, spacing: 6) {
                SectionTitle(L("Notifications"))
                Card {
                    HStack {
                        Text(L("Notify about")).font(.callout)
                        Spacer()
                        Choice(options: [(Severity?.some(.low), L("All")), (.medium, L("Medium and high")), (.high, L("High")), (nil, L("Nothing"))],
                               selection: preference(\.notifyFrom))
                    }
                }
                toggle(L("Play a sound"), preference(\.sound))
            }
            VStack(alignment: .leading, spacing: 6) {
                SectionTitle(L("What to watch"))
                ForEach(WatchGroup.allCases, id: \.self) { group in
                    toggle(L(group.title), Binding(
                        get: { model.preferences.groups.contains(group) },
                        set: { on in model.update { if on { $0.groups.insert(group) } else { $0.groups.remove(group) } } }))
                }
            }
            VStack(alignment: .leading, spacing: 6) {
                SectionTitle(L("Data"))
                Card {
                    HStack {
                        Text(L("Everything stays on this Mac")).font(.callout)
                        Spacer()
                        Button(L("Show folder")) { model.showDataFolder() }.buttonStyle(SmallPillButtonStyle())
                        Button(L("Reset baseline")) { resetting = true }.buttonStyle(SmallPillButtonStyle())
                    }
                }
            }
            VStack(alignment: .leading, spacing: 6) {
                SectionTitle(L("About"))
                toggle(L("Check for updates"), preference(\.checkForUpdates))
                Card { about.padding(.vertical, 10).frame(maxWidth: .infinity) }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
