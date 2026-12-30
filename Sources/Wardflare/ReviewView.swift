import AppKit
import WardflareCore
import SwiftUI

/// What is waiting, most severe first. The same list in the menu and at the top of the window.
struct ReviewList: View {
    @ObservedObject var model: AppModel
    let start: () -> Void

    var body: some View {
        let notes = model.notes
        if !notes.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    SectionTitle(L("Review"))
                    Spacer()
                    if model.canReview {
                        Button(L("Start review"), action: start)
                            .buttonStyle(.plain).font(.caption.weight(.medium)).foregroundStyle(Color.accentColor)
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
    }

    private func text(_ note: Note) -> String {
        switch note {
        case .setting(let item): return L("%@: %@", displayName(item), displayDetail(item))
        case .change(let change):
            return L("%@: %@", change.kind == .added ? L("New") : change.gained != nil ? L("More access") : L("Changed"), displayName(change.item))
        case .incomplete(let groups):
            return L("Could not check: %@", groups.map { L($0.title) }.joined(separator: ", "))
        case .stale(let date):
            return date.map { L("Not checked since %@", Format.short($0)) } ?? L("Not checked yet")
        }
    }
}

/// One finding with what is known about it, and the decision.
struct ReviewView: View {
    @ObservedObject var model: AppModel
    let note: Note
    let number: Int
    let total: Int
    let remove: (Item) -> Void
    let skip: () -> Void
    let close: () -> Void
    /// The note whose buttons work. Without the pause a double-click would also decide the next one, unseen.
    @State private var decidable: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text(L("%d of %d", number, total)).font(.title3.weight(.semibold))
                Spacer()
                Button(L("Close"), action: close).buttonStyle(PillButtonStyle())
            }
            if let recorded = note.item {
                // The snapshot may know more than the change did when it was written.
                let item = model.snapshot?.items[recorded.id] ?? recorded
                Card {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Circle().fill(note.severity.color).frame(width: 8, height: 8)
                            Text(displayName(item)).font(.title3.weight(.semibold)).lineLimit(2).truncationMode(.middle)
                            Spacer(minLength: 8)
                            Text(L(note.severity.title)).font(.callout).foregroundStyle(note.severity.color)
                        }
                        Text(L(explanation(item.category))).font(.callout).fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.vertical, 5)
                }
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(facts(item), id: \.title) { fact($0) }
                }
                if let message = model.message, message.item == item.id {
                    Text(message.text).font(.callout).foregroundStyle(.orange)
                }
                HStack(spacing: 8) {
                    Button(L("Keep")) { model.keep(note) }.buttonStyle(PillButtonStyle())
                    action(item)
                    Spacer()
                    Button(L("Later"), action: skip).buttonStyle(.plain).font(.callout).foregroundStyle(.secondary)
                }
                .allowsHitTesting(decidable == note.id)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .task(id: note.id) {
            try? await Task.sleep(nanoseconds: 500_000_000)
            if !Task.isCancelled { decidable = note.id }
        }
        // Removing an extension or changing a setting happens in another app: look again on the way back.
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in model.check() }
    }

    @ViewBuilder private func action(_ item: Item) -> some View {
        if item.category.removable, !Removal.isOwn(item) {
            Button(L("Remove")) { remove(item) }.buttonStyle(PillButtonStyle())
        } else if Removal.openCommands(for: item) != nil {
            Button(L("Remove in browser")) { model.openInBrowser(item) }.buttonStyle(PillButtonStyle())
        } else if settingsPane(item) != nil {
            Button(L("Open System Settings")) { model.openSettings(item) }.buttonStyle(PillButtonStyle())
        } else if item.path != nil {
            Button(L("Show in Finder")) { model.reveal(item) }.buttonStyle(PillButtonStyle())
        }
    }

    private struct Fact { var title, value: String; var warning = false; var shownWhole = false }

    private func fact(_ fact: Fact) -> some View {
        Card {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(fact.title).font(.callout).foregroundStyle(.secondary).frame(width: 110, alignment: .leading)
                let value = Text(fact.value).font(.callout).foregroundStyle(fact.warning ? Color.orange : Color.primary).textSelection(.enabled)
                if fact.shownWhole {
                    // Text cut in the middle could hide the one name that matters, so a long list scrolls.
                    ViewThatFits(in: .vertical) {
                        value.fixedSize(horizontal: false, vertical: true)
                        ScrollView { value.frame(maxWidth: .infinity, alignment: .leading) }
                    }
                    .frame(maxHeight: 160)
                    .fixedSize(horizontal: false, vertical: true)
                } else {
                    value.lineLimit(4).truncationMode(.middle)
                }
            }
        }
    }

    private func facts(_ item: Item) -> [Fact] {
        var facts = [Fact(title: L("Type"), value: displaySection(item))]
        if item.category == .setting {
            facts.append(Fact(title: L("Now"), value: displayDetail(item), warning: true))
        } else if !item.detail.isEmpty, item.detail != item.path {
            facts.append(Fact(title: item.program == nil ? L("Details") : L("Runs"), value: displayDetail(item)))
        }
        if let signer = signerText(item.signer) { facts.append(Fact(title: L("Signed by"), value: signer.text, warning: signer.warning)) }
        if let path = item.path { facts.append(Fact(title: L("File"), value: clean(path))) }
        if case .change(let change) = note {
            if let gained = change.gained { facts.insert(Fact(title: L("New access"), value: accessText(gained), warning: true, shownWhole: true), at: 1) }
            facts.append(Fact(title: change.kind == .added ? L("Added") : L("Changed"), value: Format.full(change.date)))
        }
        return facts
    }
}

/// What this kind of item can do. English text, also the localization key.
func explanation(_ category: WardflareCore.Category) -> String {
    switch category {
    case .launchAgentUser, .launchAgentSystem: return "Starts by itself when you log in."
    case .launchDaemon: return "Starts with the Mac, before anyone logs in, usually with administrator rights."
    case .appItem: return "Part of an app that starts by itself. The app or System Settings can switch it off."
    case .helper: return "Lets an app do things that need administrator rights."
    case .authPlugin: return "Takes part in logging in to this Mac."
    case .kernelExtension: return "Runs inside the macOS kernel, with access to everything."
    case .systemExtension: return "Extends macOS, for example with a driver or a network filter."
    case .cron: return "Runs commands on a schedule."
    case .shellFile: return "Runs every time a Terminal window opens."
    case .sshKeys: return "Lets the holder of a listed key log in to this Mac without a password."
    case .hosts: return "Decides which server a web address leads to."
    case .profile: return "Can change and lock settings on this Mac. Common on a work or school Mac."
    case .browserExtension: return "May read and change the web pages you visit, depending on what it was allowed to do."
    case .setting: return "This setting is not in its safe state."
    }
}

/// The page in System Settings where the item can be changed, or nil when there is none.
func settingsPane(_ item: Item) -> String? {
    switch item.category {
    case .profile: return "com.apple.Profiles-Settings.extension"
    case .systemExtension, .appItem: return "com.apple.LoginItems-Settings.extension"
    case .setting:
        switch item.name {
        case "FileVault", "Gatekeeper": return "com.apple.settings.PrivacySecurity.extension"
        case "Firewall": return "com.apple.Network-Settings.extension?Firewall"
        case "Remote Login (SSH)", "Screen Sharing", "File Sharing": return "com.apple.Sharing-Settings.extension"
        case "Automatic macOS updates", "Security responses and system files", "XProtect and Gatekeeper data updates":
            return "com.apple.Software-Update-Settings.extension"
        // System Integrity Protection can only be changed in recovery mode.
        default: return nil
        }
    default: return nil
    }
}
