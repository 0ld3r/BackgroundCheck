import AppKit
import ServiceManagement
import UserNotifications
import WardflareCore

@MainActor
final class AppModel: ObservableObject {
    @Published var snapshot: Snapshot?
    @Published var changes: [Change] = []
    @Published var preferences: Preferences
    @Published var lastCheck: Date?
    @Published var checking = false
    @Published var failedGroups: [WatchGroup] = []
    @Published var message: Message?
    @Published var availableUpdate: String?
    /// Answer to the last check the user asked for.
    @Published var updateStatus: String?
    @Published var launchAtLogin = false

    struct Message {
        var text: String
        /// The item it is about, so that it is never read as advice about another one.
        var item: String?
    }

    let store: Store
    let engine: Engine
    let demo: Bool
    private lazy var updater = Updater()
    private var timer: Timer?
    private var sources: [String: DispatchSourceFileSystemObject] = [:]
    private var pending: DispatchWorkItem?
    private var checkAgain = false

    static let repository = "0ld3r/Wardflare"
    static var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.0.0"
    }

    init(demo: Bool = false, loginItemEnabled: () -> Bool = { SMAppService.mainApp.status == .enabled }) {
        self.demo = demo
        store = Store()
        engine = Engine(store: store)
        preferences = demo ? Preferences() : store.loadPreferences()
        Language.apply(preferences.language)
        if demo {
            Demo.fill(self)
        } else {
            snapshot = store.loadSnapshot()
            changes = store.loadChanges()
            // macOS opens the copy that asked last, so a trial run doesn't ask.
            launchAtLogin = !Store.isTrial && loginItemEnabled()
        }
    }

    // MARK: Derived

    var items: [Item] { snapshot.map { Array($0.items.values) } ?? [] }
    var notes: [Note] {
        Attention.notes(snapshot: snapshot, changes: changes, preferences: preferences,
                        lastCheck: lastCheck ?? (demo ? Date() : nil), failed: failedGroups)
    }
    var canReview: Bool { notes.contains { $0.item != nil } }
    var hasUnreviewedChanges: Bool { notes.contains { if case .change = $0 { return true } else { return false } } }

    /// Set while a new or changed item waits for review.
    func severity(of item: Item) -> Severity? {
        for case .change(let change) in notes where change.item.id == item.id { return change.severity }
        return nil
    }
    func count(_ group: WatchGroup) -> Int { items.filter { $0.category.group == group }.count }
    var settings: [Item] { items.filter { $0.category == .setting }.sorted { $0.name < $1.name } }
    var settingsInOrder: Int { settings.filter(SecuritySettings.isAsExpected).count }

    func sections(_ filter: (Item) -> Bool) -> [(String, [Item])] {
        let grouped = Dictionary(grouping: items.filter(filter)) { $0.section.isEmpty ? L($0.category.title) : $0.section }
        let order = WardflareCore.Category.allCases.map { L($0.title) }
        return grouped.map { ($0.key, $0.value.sorted { $0.name.lowercased() < $1.name.lowercased() }) }
            .sorted { (order.firstIndex(of: $0.0) ?? 99, $0.0) < (order.firstIndex(of: $1.0) ?? 99, $1.0) }
    }

    // MARK: Checking

    func start() {
        guard !demo else { return }
        check()
        reschedule()
        // Timers stand still while the Mac sleeps.
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 5_000_000_000)
                self?.check()
            }
        }
        checkForUpdate()
    }

    func reschedule() {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: TimeInterval(preferences.intervalMinutes * 60), repeats: true) { [weak self] _ in
            Task { @MainActor in self?.check(); self?.checkForUpdate() }
        }
    }

    /// A startup directory changing is the moment that matters, so it triggers a check right away
    /// (after a short pause, because installers write several files in a row). Runs again on every
    /// check, so a directory that did not exist at launch or was replaced is picked up later.
    private func watchDirectories() {
        for directory in engine.environment.watchedDirectories where sources[directory.path] == nil {
            // A Mac where nothing has installed a launch agent has no LaunchAgents folder yet.
            // Watching the parent catches the moment the first installer creates it.
            var descriptor = open(directory.path, O_EVTONLY)
            let missing = descriptor < 0
            if missing { descriptor = open(directory.deletingLastPathComponent().path, O_EVTONLY) }
            guard descriptor >= 0 else { continue }
            let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: descriptor, eventMask: [.write, .delete, .rename], queue: .main)
            source.setEventHandler { [weak self, weak source] in
                if missing, !FileManager.default.fileExists(atPath: directory.path) { return }
                if let source, missing || !source.data.isDisjoint(with: [.delete, .rename]) {
                    source.cancel()
                    self?.sources[directory.path] = nil
                }
                self?.pending?.cancel()
                let work = DispatchWorkItem { self?.check() }
                self?.pending = work
                DispatchQueue.main.asyncAfter(deadline: .now() + 4, execute: work)
            }
            source.setCancelHandler { close(descriptor) }
            source.resume()
            sources[directory.path] = source
        }
    }

    func check() {
        guard !demo else { return }
        // Something changed while a check was running: it may have looked too early.
        guard !checking else { checkAgain = true; return }
        checking = true
        watchDirectories()
        Task {
            let engine = self.engine
            let result = await Task.detached { engine.check() }.value
            snapshot = result.snapshot
            lastCheck = Date()
            checking = false
            if let item = message?.item, result.snapshot.items[item] == nil { message = nil }
            failedGroups = WatchGroup.allCases.filter { group in result.failures.contains { $0.group == group } }
            if !result.changes.isEmpty {
                changes = store.loadChanges()
                notify(result.changes.filter { change in
                    !preferences.muted.contains(change.item.id) && preferences.notifyFrom.map { change.severity >= $0 } ?? false
                })
            }
            var settled = preferences
            settled.forgetSettledReviews(snapshot: result.snapshot, changes: changes)
            if settled != preferences { update { $0 = settled } }
            if checkAgain { checkAgain = false; check() }
        }
    }

    // MARK: Notifications

    func requestNotificationPermission() {
        guard !demo, Bundle.main.bundleIdentifier != nil else { return }
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    private func notify(_ changes: [Change]) {
        guard !changes.isEmpty, Bundle.main.bundleIdentifier != nil else { return }
        let content = UNMutableNotificationContent()
        content.title = changes.count == 1 ? L("1 change on this Mac") : L("%d changes on this Mac", changes.count)
        let changes = changes.sorted { $0.severity > $1.severity }
        content.body = changes.prefix(4).map(describe).joined(separator: "\n")
            + (changes.count > 4 ? "\n" + L("and %d more", changes.count - 4) : "")
        if preferences.sound { content.sound = .default }
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil))
    }

    func describe(_ change: Change) -> String {
        let verb: String
        switch change.kind {
        case .added: verb = L("Added")
        case .removed: verb = L("Removed")
        case .changed: verb = change.gained != nil ? L("More access") : L("Changed")
        }
        return "\(verb): \(L(change.item.name)) (\(change.item.section.isEmpty ? L(change.item.category.title) : change.item.section))"
    }

    // MARK: Actions

    func update(_ change: (inout Preferences) -> Void) {
        change(&preferences)
        Language.apply(preferences.language)
        if !demo { store.save(preferences) }
        objectWillChange.send()
    }

    func markReviewed() { update { $0.keepChanges(in: notes) } }

    func keep(_ note: Note) { update { $0.kept.insert(note.id) } }

    func toggleMute(_ item: Item) {
        update { if !$0.muted.insert(item.id).inserted { $0.muted.remove(item.id) } }
    }

    func remove(_ item: Item) {
        guard !demo else { return }
        message = nil
        Task {
            let error = await Task.detached { Removal.remove(item) }.value
            @MainActor func say(_ text: String) { message = Message(text: text, item: item.id) }
            switch error {
            case nil, .cancelled: message = nil
            case .notAllowed: say(L("This item cannot be removed from here."))
            case .symbolicLink: say(L("This item is a link. Remove it in Finder."))
            case .finderNotAllowed:
                say(L("Wardflare may not control Finder. Move the item to the Trash in the Finder window that opened."))
                reveal(item)
            case .failed(let text): say(L("Could not remove the item.") + " " + text)
            }
            check()
        }
    }

    func openInBrowser(_ item: Item) {
        guard !demo, let commands = Removal.openCommands(for: item) else { return }
        Task {
            for (index, arguments) in commands.enumerated() {
                // Gives the browser time to bring the profile's window to the front.
                if index > 0 { try? await Task.sleep(nanoseconds: 1_500_000_000) }
                let process = Process()
                process.executableURL = URL(fileURLWithPath: "/usr/bin/open")
                process.arguments = arguments
                try? process.run()
            }
        }
    }

    func reveal(_ item: Item) {
        guard let path = item.path else { return }
        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
    }

    func openSettings(_ item: Item) {
        guard !demo, let pane = settingsPane(item), let url = URL(string: "x-apple.systempreferences:" + pane) else { return }
        NSWorkspace.shared.open(url)
    }

    func setLaunchAtLogin(_ on: Bool) {
        guard !demo, !Store.isTrial else { launchAtLogin = on; return }
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            message = Message(text: L("Could not change the login item.") + " " + error.localizedDescription)
        }
        launchAtLogin = SMAppService.mainApp.status == .enabled
    }

    func resetBaseline() {
        guard !demo else { return }
        store.reset()
        snapshot = nil
        changes = []
        check()
    }

    func showDataFolder() { NSWorkspace.shared.open(store.directory) }

    func openProjectPage(_ section: String = "") {
        if let url = URL(string: "https://github.com/\(Self.repository)\(section)") { NSWorkspace.shared.open(url) }
    }

    /// The bug report form with the versions filled in. Nothing is sent until the user submits it.
    static func bugReport(version: String, system: OperatingSystemVersion) -> URL? {
        #if arch(arm64)
        let mac = "Apple silicon"
        #else
        let mac = "Intel"
        #endif
        var form = URLComponents(string: "https://github.com/\(repository)/issues/new")
        form?.queryItems = [
            URLQueryItem(name: "template", value: "bug.yml"),
            URLQueryItem(name: "version", value: version),
            URLQueryItem(name: "macos", value: "\(system.majorVersion).\(system.minorVersion).\(system.patchVersion)"),
            URLQueryItem(name: "mac", value: mac),
        ]
        return form?.url
    }

    func reportBug() {
        if let url = Self.bugReport(version: Self.version, system: ProcessInfo.processInfo.operatingSystemVersion) {
            NSWorkspace.shared.open(url)
        }
    }

    func showLicense() {
        if let file = Bundle.main.url(forResource: "LICENSE", withExtension: "txt") { NSWorkspace.shared.open(file) }
    }

    // MARK: Updates

    /// One request a day to GitHub for the list of versions. Nothing about this Mac is sent. A trial run doesn't
    /// ask, because Sparkle would write to the preferences of the real app.
    func checkForUpdate(force: Bool = false) {
        guard !demo, !Store.isTrial, preferences.checkForUpdates || force,
              force || Date().timeIntervalSince(preferences.lastUpdateCheck) > 86_400 else { return }
        updateStatus = nil
        updater.look { [weak self] answer in
            guard let self else { return }
            // Without a connection the next check tries again instead of waiting for a day.
            if answer != .failed { update { $0.lastUpdateCheck = Date() } }
            switch answer {
            case .available(let version): availableUpdate = version
            case .upToDate:
                availableUpdate = nil
                if force { updateStatus = L("Up to date") }
            case .failed: if force { updateStatus = L("Could not check") }
            }
        }
    }

    var isFromHomebrew: Bool { Updater.isFromHomebrew(Bundle.main.bundleURL) }

    /// The user's own check. Homebrew updates the copies it has installed, so for those it only tells.
    func lookForUpdate() {
        guard !demo, !Store.isTrial else { return }
        if isFromHomebrew { checkForUpdate(force: true) } else { updater.show() }
    }

    func getUpdate() {
        if isFromHomebrew { openProjectPage("#update") } else { lookForUpdate() }
    }
}
