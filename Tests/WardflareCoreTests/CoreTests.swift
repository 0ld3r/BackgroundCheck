import XCTest
@testable import WardflareCore

final class CoreTests: XCTestCase {
    var temp: URL!
    var env: Environment!

    override func setUpWithError() throws {
        temp = FileManager.default.temporaryDirectory.appendingPathComponent("wardflare-" + UUID().uuidString).resolvingSymlinksInPath()
        env = Environment(home: temp.appendingPathComponent("home"), root: temp.appendingPathComponent("root"), runCommands: false)
        for directory in env.watchedDirectories {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        }
    }

    override func tearDown() { try? FileManager.default.removeItem(at: temp) }

    func agent(_ name: String, program: String = "/usr/bin/true") throws -> URL {
        let url = env.home.appendingPathComponent("Library/LaunchAgents/\(name).plist")
        let plist: [String: Any] = ["Label": name, "ProgramArguments": [program]]
        try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0).write(to: url)
        return url
    }

    func engine() -> Engine { Engine(store: Store(directory: temp.appendingPathComponent("data")), environment: env) }

    func testFirstCheckIsASilentBaseline() throws {
        _ = try agent("com.example.one")
        let result = engine().check()
        XCTAssertTrue(result.baselineCreated)
        XCTAssertTrue(result.changes.isEmpty)
        XCTAssertEqual(result.snapshot.items.count, 1)
    }

    func testAddedChangedAndRemovedAreReportedOnce() throws {
        let engine = engine()
        _ = engine.check()
        let url = try agent("com.example.new")
        var changes = engine.check().changes
        XCTAssertEqual(changes.map(\.kind), [.added])
        XCTAssertEqual(changes.first?.item.detail, "/usr/bin/true")
        XCTAssertTrue(engine.check().changes.isEmpty)

        _ = try agent("com.example.new", program: "/usr/bin/false")
        changes = engine.check().changes
        XCTAssertEqual(changes.map(\.kind), [.changed])

        try FileManager.default.removeItem(at: url)
        XCTAssertEqual(engine.check().changes.map(\.kind), [.removed])
        XCTAssertEqual(engine.store.loadChanges().count, 3)
    }

    func testScriptsShowTheirCommandInsteadOfTheShellsSignature() throws {
        let url = env.home.appendingPathComponent("Library/LaunchAgents/com.example.script.plist")
        let plist: [String: Any] = ["Label": "com.example.script", "ProgramArguments": ["/bin/sh", "-c", "/tmp/run.sh"]]
        try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0).write(to: url)
        _ = try agent("com.example.app", program: "/Applications/My App.app/Contents/MacOS/App")
        let items = try Collectors.launchItems(env)
        XCTAssertEqual(items.map(\.detail), ["/Applications/My App.app/Contents/MacOS/App", "/bin/sh -c /tmp/run.sh"])
        XCTAssertEqual(items.map(\.signedFile), ["/Applications/My App.app/Contents/MacOS/App", nil])
    }

    func testSwitchedOffGroupKeepsItsItemsAndStaysQuiet() throws {
        let engine = engine()
        _ = try agent("com.example.one")
        _ = engine.check()
        var preferences = Preferences()
        preferences.groups.remove(.startup)
        engine.store.save(preferences)
        _ = try agent("com.example.two")
        let result = engine.check()
        XCTAssertTrue(result.changes.isEmpty)
        XCTAssertEqual(result.snapshot.items.count, 1)
    }

    func testCategoryNewToTheSnapshotIsBaselinedSilently() {
        var old = Snapshot()
        old.categories = [.launchAgentUser]
        var new = Snapshot()
        new.categories = [.launchAgentUser, .browserExtension]
        let item = Item(category: .browserExtension, key: "Chrome/Default/abc", name: "Ext")
        new.items[item.id] = item
        XCTAssertTrue(Engine.diff(old: old, new: new, now: Date()).isEmpty)
    }

    func testCleanReplacesControlCharacters() {
        XCTAssertEqual(clean("a\u{0}b\nc\u{202E}d"), "a?b?c?d")
        XCTAssertEqual(clean(String(repeating: "x", count: 500)).count, 300)
        XCTAssertEqual(clean("Käynnistys ✓"), "Käynnistys ✓")
    }

    func testRemovalAcceptsOnlyPlainNamesInStartupDirectories() throws {
        let url = try agent("com.example.one")
        let good = Item(category: .launchAgentUser, key: "a", name: "com.example.one", path: url.path)
        XCTAssertEqual(try Removal.validate(good, environment: env).get(), url)

        func rejected(_ item: Item) -> Bool { (try? Removal.validate(item, environment: env).get()) == nil }
        let agents = env.home.appendingPathComponent("Library/LaunchAgents").path
        XCTAssertTrue(rejected(Item(category: .launchAgentUser, key: "b", name: "x", path: "/etc/hosts")))
        XCTAssertTrue(rejected(Item(category: .launchAgentUser, key: "c", name: "x", path: agents + "/../../secret")))
        XCTAssertTrue(rejected(Item(category: .launchAgentUser, key: "d", name: "x", path: agents + "/sub/x.plist")))
        XCTAssertTrue(rejected(Item(category: .launchAgentUser, key: "e", name: "x", path: agents + "/.hidden")))
        XCTAssertTrue(rejected(Item(category: .hosts, key: "f", name: "hosts", path: url.path)))
        XCTAssertTrue(rejected(Item(category: .launchAgentUser, key: "g", name: "io.github.0ld3r.wardflare.helper", path: url.path)))
    }

    func testFinderErrorsAreToldApart() {
        XCTAssertEqual(Removal.finderError("43:55: execution error: User canceled. (-128)"), .cancelled)
        XCTAssertEqual(Removal.finderError("43:55: execution error: Not authorized to send Apple events to Finder. (-1743)"), .finderNotAllowed)
        XCTAssertEqual(Removal.finderError("execution error: Finder got an error (-10000)"), .failed("execution error: Finder got an error (-10000)"))
    }

    func testRemovingALinkLeavesItsTargetAlone() throws {
        // Moves a file to the real Trash, so it only runs when asked for.
        try XCTSkipUnless(ProcessInfo.processInfo.environment["WARDFLARE_TRASH_TESTS"] == "1")
        let target = temp.appendingPathComponent("target.txt")
        try Data("keep".utf8).write(to: target)
        let link = env.home.appendingPathComponent("Library/LaunchAgents/com.example.link.plist")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: target)
        let item = Item(category: .launchAgentUser, key: "l", name: "com.example.link", path: link.path)
        XCTAssertNil(Removal.remove(item, environment: env))
        XCTAssertNil(try? FileManager.default.attributesOfItem(atPath: link.path))
        XCTAssertEqual(try String(contentsOf: target, encoding: .utf8), "keep")
    }

    func testOpenCommandsRejectOddIdentifiers() {
        let id = String(repeating: "a", count: 32)
        let good = Item(category: .browserExtension, key: "k", name: "Ext", detail: id, browser: "Chrome", profile: "Profile 1")
        XCTAssertEqual(Removal.openCommands(for: good), [["-na", "Google Chrome", "--args", "--profile-directory=Profile 1"],
                                                         ["-a", "Google Chrome", "chrome://extensions/?id=\(id)"]])
        let edge = Item(category: .browserExtension, key: "k", name: "Ext", detail: id, browser: "Edge", profile: "Default")
        XCTAssertEqual(Removal.openCommands(for: edge)?.last?.last, "edge://extensions/?id=\(id)")
        let badId = Item(category: .browserExtension, key: "k", name: "Ext", detail: "x --flag", browser: "Chrome", profile: "Default")
        XCTAssertNil(Removal.openCommands(for: badId))
        let badProfile = Item(category: .browserExtension, key: "k", name: "Ext", detail: id, browser: "Chrome", profile: "../x")
        XCTAssertNil(Removal.openCommands(for: badProfile))
    }

    func testAttention() {
        let now = Date()
        var snapshot = Snapshot()
        let firewall = Item(category: .setting, key: "Firewall", name: "Firewall", detail: "off", fingerprint: "off")
        let vault = Item(category: .setting, key: "FileVault", name: "FileVault", detail: "on", fingerprint: "on")
        snapshot.items = [firewall.id: firewall, vault.id: vault]
        let kept = Item(category: .launchDaemon, key: "kept", name: "com.example.kept")
        let gone = Item(category: .launchDaemon, key: "gone", name: "com.example.gone")
        let old = Item(category: .launchDaemon, key: "old", name: "com.example.old")
        let changes = [  // newest first
            Change(date: now.addingTimeInterval(-60), kind: .removed, item: gone),
            Change(date: now.addingTimeInterval(-120), kind: .added, item: gone),
            Change(date: now.addingTimeInterval(-180), kind: .added, item: kept),
            Change(date: now.addingTimeInterval(-9 * 86_400), kind: .added, item: old),
        ]
        var preferences = Preferences()
        var notes = Attention.notes(snapshot: snapshot, changes: changes, preferences: preferences, lastCheck: now, now: now)
        XCTAssertEqual(notes.map(\.id), ["setting|" + firewall.id, "change|" + changes[2].id])

        preferences.reviewedAt = now
        notes = Attention.notes(snapshot: snapshot, changes: changes, preferences: preferences, lastCheck: now, now: now)
        XCTAssertEqual(notes.map(\.id), ["setting|" + firewall.id])

        notes = Attention.notes(snapshot: nil, changes: [], preferences: Preferences(), lastCheck: now.addingTimeInterval(-3 * 3600), now: now)
        XCTAssertEqual(notes.map(\.id), ["stale"])
    }

    func testReviewGoesThroughWaitingItemsOneAtATime() throws {
        var snapshot = Snapshot()
        let firewall = Item(category: .setting, key: "Firewall", name: "Firewall", detail: "off", fingerprint: "off")
        let profile = Item(category: .profile, key: "id:a", name: "Work")
        let cron = Item(category: .cron, key: "crontab", name: "crontab")
        snapshot.items = [firewall.id: firewall, profile.id: profile, cron.id: cron]
        let changes = [Change(date: Date(), kind: .added, item: cron, severity: .low),
                       Change(date: Date(), kind: .added, item: profile, severity: .high)]
        var preferences = Preferences()
        func notes() -> [Note] {
            Attention.notes(snapshot: snapshot, changes: changes, preferences: preferences, lastCheck: Date(), failed: [.browsers])
        }
        // A failed check is shown but there is nothing to decide about it.
        XCTAssertEqual(notes().count, 4)
        var queue = try XCTUnwrap(ReviewQueue(notes()))
        XCTAssertEqual(queue.ids.count, 3)

        var current = try XCTUnwrap(queue.current(in: notes()))
        XCTAssertEqual(current.note.item, profile)
        XCTAssertEqual(current.number, 1)
        preferences.kept.insert(current.note.id)
        current = try XCTUnwrap(queue.current(in: notes()))
        XCTAssertEqual(current.note.item, firewall)
        XCTAssertEqual(current.number, 2)
        queue.skip(current.note)
        current = try XCTUnwrap(queue.current(in: notes()))
        XCTAssertEqual(current.note.item, cron)
        preferences.kept.insert(current.note.id)
        XCTAssertNil(queue.current(in: notes()))
        XCTAssertEqual(notes().compactMap(\.item), [firewall], "a skipped item stays in the list")

        XCTAssertNil(ReviewQueue([.incomplete([.browsers]), .stale(nil)]))
    }

    func testNothingLeavesTheListUnseen() {
        let now = Date()
        func change(_ key: String, _ severity: Severity, minutesAgo: Double) -> Change {
            Change(date: now.addingTimeInterval(-minutesAgo * 60), kind: .added, item: Item(category: .cron, key: key, name: key), severity: severity)
        }
        func ids(_ changes: [Change], _ preferences: Preferences) -> [String] {
            Attention.notes(snapshot: nil, changes: changes, preferences: preferences, lastCheck: now, now: now).compactMap(\.item?.name)
        }
        let seen = change("seen", .medium, minutesAgo: 5)
        var preferences = Preferences()
        preferences.keepChanges(in: [.change(seen), .stale(nil)])
        XCTAssertEqual(ids([seen], preferences), [])
        // A check that was running when the list was marked as reviewed dates its findings to its start.
        XCTAssertEqual(ids([change("late", .medium, minutesAgo: 1), seen], preferences), ["late"])

        let month = 30 * 24 * 60.0
        XCTAssertEqual(ids([change("low", .low, minutesAgo: month), change("high", .high, minutesAgo: month)], Preferences()), ["high"])
    }

    func testKeepingCoversOnlyWhatWasSeen() {
        let off = Item(category: .setting, key: "Firewall", name: "Firewall", detail: "off", fingerprint: "off")
        let on = Item(category: .setting, key: "Firewall", name: "Firewall", detail: "on", fingerprint: "on")
        let agent = Item(category: .launchAgentUser, key: "a.plist", name: "a")
        let first = Change(date: Date(), kind: .added, item: agent)
        var snapshot = Snapshot()
        snapshot.items = [off.id: off, agent.id: agent]
        var preferences = Preferences()
        preferences.kept = [Note.setting(off).id, Note.change(first).id, "change|long gone"]

        preferences.forgetSettledReviews(snapshot: snapshot, changes: [first])
        XCTAssertEqual(preferences.kept, [Note.setting(off).id, Note.change(first).id])
        XCTAssertTrue(Attention.notes(snapshot: snapshot, changes: [first], preferences: preferences, lastCheck: Date()).isEmpty)

        // The same item changing again is a new question.
        let second = Change(date: Date(), kind: .changed, item: agent)
        XCTAssertEqual(Attention.notes(snapshot: snapshot, changes: [second, first], preferences: preferences, lastCheck: Date()).map(\.id),
                       [Note.change(second).id])

        // So is a setting that was switched on in between.
        snapshot.items[on.id] = on
        preferences.forgetSettledReviews(snapshot: snapshot, changes: [first])
        XCTAssertEqual(preferences.kept, [Note.change(first).id])
    }

    func testSeverityFollowsWhoSignedTheProgram() {
        func startup(_ signer: Signer?, _ kind: Change.Kind = .added, _ category: WardflareCore.Category = .launchAgentUser,
                     launch: Item.Launch = .plain, program: String = "/a") -> Severity {
            var item = Item(category: category, key: "k", name: "n")
            (item.signer, item.launch, item.program) = (signer, launch, program)
            return .of(Change(date: Date(), kind: kind, item: item), knownTeams: ["KNOWN"])
        }
        let known = Signer.developer(name: "Known", team: "KNOWN")
        XCTAssertEqual(startup(.unsigned), .high)
        XCTAssertEqual(startup(.invalid), .high)
        XCTAssertEqual(startup(nil), .high, "a missing program has no signer")
        XCTAssertEqual(startup(.developer(name: "New", team: "NEW")), .medium)
        XCTAssertEqual(startup(known), .low)
        XCTAssertEqual(startup(.apple), .low)
        XCTAssertEqual(startup(known, launch: .customized), .medium)
        XCTAssertEqual(startup(.apple, launch: .command), .high)
        XCTAssertEqual(startup(known, launch: .injected), .high)
        XCTAssertEqual(startup(known, program: "/a\u{202E}b"), .high)
        XCTAssertEqual(startup(.unsigned, .removed), .low)
        XCTAssertEqual(startup(nil, .changed, .sshKeys), .high)
        XCTAssertEqual(startup(nil, .added, .browserExtension), .medium)

        func setting(_ name: String, _ value: String) -> Severity {
            .of(Change(date: Date(), kind: .changed, item: Item(category: .setting, key: name, name: name, detail: value)), knownTeams: [])
        }
        XCTAssertEqual(setting("FileVault", "off"), .high)
        XCTAssertEqual(setting("FileVault", "on"), .low)
        XCTAssertEqual(setting("Remote Login (SSH)", "open"), .medium)
    }

    func testEngineRatesChangesAndListsTheMostSevereFirst() throws {
        let engine = engine()
        let url = try agent("com.example.old")
        _ = engine.check()
        try FileManager.default.removeItem(at: url)
        let script = temp.appendingPathComponent("run.sh")
        try Data("#!/bin/sh".utf8).write(to: script)
        _ = try agent("com.example.script", program: script.path)
        let changes = engine.check().changes
        XCTAssertEqual(Dictionary(uniqueKeysWithValues: changes.map { ($0.item.name, $0.severity) }),
                       ["com.example.old": .low, "com.example.script": .high])

        let items = [Severity.low, .high, .medium].map { level in
            Change(date: Date(), kind: .added, item: Item(category: .cron, key: level.title, name: level.title), severity: level)
        }
        let notes = Attention.notes(snapshot: nil, changes: items, preferences: Preferences(), lastCheck: Date())
        XCTAssertEqual(notes.map(\.severity), [.high, .medium, .low])
    }

    func testAProgramThatCannotBeReadIsNotTheSameAsAMissingOne() throws {
        let folder = temp.appendingPathComponent("locked")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let program = folder.appendingPathComponent("tool")
        XCTAssertEqual(Signature.signer(ofFileAt: program.path), .unknown)
        try Data("#!/bin/sh".utf8).write(to: program)
        try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: folder.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: folder.path) }
        XCTAssertEqual(Signature.signer(ofFileAt: program.path), .unreadable)
    }

    func testSystemToolsAndInjectedCodeAreNotTrustedForTheirSignature() throws {
        func item(_ plist: [String: Any]) throws -> Item {
            let url = env.home.appendingPathComponent("Library/LaunchAgents/com.example.x.plist")
            try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0).write(to: url)
            return try XCTUnwrap(try Collectors.launchItems(env).first)
        }
        let curl = try item(["ProgramArguments": ["/usr/bin/curl", "-o", "/tmp/x", "https://example.com"]])
        XCTAssertEqual(curl.launch, .command)
        XCTAssertNil(curl.signer)
        XCTAssertEqual(curl.detail, "/usr/bin/curl -o /tmp/x https://example.com")
        XCTAssertEqual(try item(["ProgramArguments": ["/opt/../bin/SH", "run"]]).launch, .command)
        XCTAssertEqual(try item(["ProgramArguments": ["/opt/homebrew/bin/python3.12", "x.py"]]).launch, .command)
        XCTAssertEqual(try item(["Program": "/usr/bin/true", "EnvironmentVariables": ["DYLD_INSERT_LIBRARIES": "/tmp/x.dylib"]]).launch, .injected)
        XCTAssertEqual(try item(["ProgramArguments": ["/Applications/A.app/Contents/MacOS/A", "--wake"]]).launch, .customized)
        XCTAssertEqual(try item(["Program": "/usr/bin/tee", "WorkingDirectory": "/tmp"]).launch, .command)
        XCTAssertEqual(Signature.signer(ofFileAt: "/usr/bin/true"), .apple)

        XCTAssertEqual(try item(["Program": "/bin/sh", "StandardInPath": "/tmp/script"]).launch, .command)
        XCTAssertEqual(try item(["Program": "/usr/bin/tee", "StandardInPath": "/tmp/script"]).launch, .command)
        XCTAssertEqual(try item(["Program": "/a/App", "EnvironmentVariables": ["NODE_OPTIONS": "--require /tmp/x.js"]]).launch, .injected)
        let link = temp.appendingPathComponent("updater")
        try FileManager.default.createSymbolicLink(atPath: link.path, withDestinationPath: "/bin/bash")
        XCTAssertEqual(try item(["Program": link.path]).launch, .command)
        let copy = temp.appendingPathComponent("helper")
        try FileManager.default.copyItem(atPath: "/usr/bin/true", toPath: copy.path)
        XCTAssertEqual(try item(["Program": copy.path]).launch, .command, "an Apple tool outside its place")
        let detour = "/Library/Apple/../.." + copy.path
        XCTAssertEqual(Signature.signer(ofFileAt: detour), .apple)
        XCTAssertEqual(try item(["Program": detour]).launch, .command, "a path that only looks like Apple's folder")
    }

    func testAReplacedProgramIsAChangeAndCannotVouchForItself() throws {
        func snapshot(_ signer: Signer) -> Snapshot {
            var item = Item(category: .launchAgentUser, key: "a", name: "a")
            (item.program, item.launch, item.signer) = ("/a", .plain, signer)
            var snapshot = Snapshot()
            snapshot.categories = [.launchAgentUser]
            snapshot.items[item.id] = item
            return snapshot
        }
        let old = snapshot(.developer(name: "Good", team: "GOOD"))
        XCTAssertTrue(Engine.diff(old: old, new: snapshot(.developer(name: "Good Ltd", team: "GOOD")), now: Date()).isEmpty)
        let changes = Engine.diff(old: old, new: snapshot(.developer(name: "Other", team: "OTHER")), now: Date())
        XCTAssertEqual(changes.map(\.kind), [.changed])
        XCTAssertEqual(Severity.of(try XCTUnwrap(changes.first), knownTeams: ["GOOD"]), .medium)
    }

    func testSwappingAProgramWhileItIsMissingIsStillNoticed() throws {
        let program = temp.appendingPathComponent("tool")
        try Data("#!/bin/sh".utf8).write(to: program)
        _ = try agent("com.example.tool", program: program.path)
        let engine = engine()
        _ = engine.check()
        // Pretend the first check saw a signed program.
        var snapshot = try XCTUnwrap(engine.store.loadSnapshot())
        let id = try XCTUnwrap(snapshot.items.values.first { $0.name == "com.example.tool" }?.id)
        snapshot.items[id]?.signer = .developer(name: "Good", team: "GOOD")
        engine.store.save(snapshot)

        try FileManager.default.removeItem(at: program)
        XCTAssertTrue(engine.check().changes.isEmpty)
        XCTAssertTrue(engine.check().changes.isEmpty)
        try Data("#!/bin/sh".utf8).write(to: program)
        let changes = engine.check().changes
        XCTAssertEqual(changes.map(\.kind), [.changed])
        XCTAssertEqual(changes.first?.severity, .high)
        XCTAssertTrue(engine.check().changes.isEmpty)
    }

    func testAProgramAppearingBehindALeftoverItemIsNoticed() throws {
        let program = temp.appendingPathComponent("later")
        _ = try agent("com.example.leftover", program: program.path)
        let engine = engine()
        _ = engine.check()
        try Data("#!/bin/sh".utf8).write(to: program)
        XCTAssertEqual(engine.check().changes.map(\.severity), [.high])
    }

    func testUnclearOutputIsAFailedCheckNotASwitchedOffSetting() throws {
        XCTAssertEqual(try Collectors.state("/bin/echo", ["is On"], on: ["is On"], off: ["is Off"]), "on")
        XCTAssertEqual(try Collectors.state("/bin/echo", ["is Off"], on: ["is On"], off: ["is Off"]), "off")
        XCTAssertThrowsError(try Collectors.state("/bin/echo", ["error"], on: ["is On"], off: ["is Off"]))
    }

    func testAFolderThatCannotBeReadKeepsWhatWasKnown() throws {
        _ = try agent("com.example.one")
        let engine = engine()
        _ = engine.check()
        let folder = env.home.appendingPathComponent("Library/LaunchAgents")
        try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: folder.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: folder.path) }
        let result = engine.check()
        XCTAssertEqual(result.failures.map(\.group), [.startup])
        XCTAssertTrue(result.changes.isEmpty)
        XCTAssertEqual(result.snapshot.items.count, 1)
        let notes = Attention.notes(snapshot: result.snapshot, changes: [], preferences: Preferences(), lastCheck: Date(), failed: [.startup])
        XCTAssertEqual(notes.map(\.id), ["incomplete"])
    }

    func testACheckThatFirstWorksLaterStartsQuietly() throws {
        let profile = env.home.appendingPathComponent("Library/Application Support/Firefox/Profiles/x.default")
        try FileManager.default.createDirectory(at: profile, withIntermediateDirectories: true)
        let list = profile.appendingPathComponent("extensions.json")
        try Data("{".utf8).write(to: list)
        let engine = engine()
        XCTAssertEqual(engine.check().failures.map(\.group), [.browsers])
        func addons(_ ids: String...) -> Data {
            Data(("{\"addons\":[" + ids.map { "{\"id\":\"\($0)\",\"type\":\"extension\",\"location\":\"app-profile\"}" }.joined(separator: ",") + "]}").utf8)
        }
        try addons("a").write(to: list)
        XCTAssertTrue(engine.check().changes.isEmpty)
        try addons("a", "b").write(to: list)
        XCTAssertEqual(engine.check().changes.map(\.item.name), ["b"])
    }

    func testNewsIsNotSwallowedWhenASnapshotPredatesTheCollectorList() throws {
        let profile = env.home.appendingPathComponent("Library/Application Support/Firefox/Profiles/x.default")
        try FileManager.default.createDirectory(at: profile, withIntermediateDirectories: true)
        let list = profile.appendingPathComponent("extensions.json")
        try Data("{\"addons\":[]}".utf8).write(to: list)
        let engine = engine()
        _ = engine.check()
        var saved = try XCTUnwrap(engine.store.loadSnapshot())
        saved.collectors = []
        engine.store.save(saved)

        try Data("{".utf8).write(to: list)
        XCTAssertEqual(engine.check().failures.map(\.group), [.browsers])
        try Data(#"{"addons":[{"id":"new","type":"extension","location":"app-profile"}]}"#.utf8).write(to: list)
        XCTAssertEqual(engine.check().changes.map(\.item.name), ["new"])
    }

    func testSettingsOfASwitchedOffGroupRaiseNothing() {
        var snapshot = Snapshot()
        let firewall = Item(category: .setting, key: "Firewall", name: "Firewall", detail: "off", fingerprint: "off")
        snapshot.items = [firewall.id: firewall]
        var preferences = Preferences()
        XCTAssertEqual(Attention.notes(snapshot: snapshot, changes: [], preferences: preferences, lastCheck: Date()).count, 1)
        preferences.groups.remove(.settings)
        XCTAssertTrue(Attention.notes(snapshot: snapshot, changes: [], preferences: preferences, lastCheck: Date()).isEmpty)
    }

    func testDeviceManagement() throws {
        func rated(_ output: String) throws -> Severity {
            .of(Change(date: Date(), kind: .changed, item: try Collectors.parseEnrollment(output)), knownTeams: [])
        }
        XCTAssertEqual(try rated("Enrolled via DEP: No\nMDM enrollment: No"), .low)
        XCTAssertEqual(try rated("MDM enrollment: Yes (User Approved)\nMDM server: https://mdm.example.com/x"), .high)
        XCTAssertThrowsError(try rated("profiles: something else"))

        let profile: [String: Any] = ["_name": "Work", "spconfigprofile_profile_identifier": "com.example.work"]
        let report: [[String: Any]] = [["_items": [["_name": "device", "_items": [profile]], ["_name": "provisioning", "_items": [["_name": "x"]]]]]]
        let xml = try PropertyListSerialization.data(fromPropertyList: report, format: .xml, options: 0)
        XCTAssertEqual(try Collectors.parseProfiles(String(decoding: xml, as: UTF8.self)).map(\.name), ["Work"])
        XCTAssertThrowsError(try Collectors.parseProfiles("nope"))

        let imposter: [String: Any] = ["_name": "x", "spconfigprofile_profile_identifier": "mdm"]
        let fake: [[String: Any]] = [["_items": [["_name": "device", "_items": [imposter]]]]]
        let item = try XCTUnwrap(Collectors.parseProfiles(String(decoding: PropertyListSerialization.data(
            fromPropertyList: fake, format: .xml, options: 0), as: UTF8.self)).first)
        XCTAssertNotEqual(item.id, try Collectors.parseEnrollment("MDM enrollment: No").id)
        XCTAssertEqual(Severity.of(Change(date: Date(), kind: .added, item: item), knownTeams: []), .high)
    }

    func testADamagedFileIsSetAside() throws {
        let store = Store(directory: temp.appendingPathComponent("data"))
        try FileManager.default.createDirectory(at: store.directory, withIntermediateDirectories: true)
        let file = store.directory.appendingPathComponent("snapshot.json")
        try Data("{ half".utf8).write(to: file)
        XCTAssertNil(store.loadSnapshot())
        XCTAssertEqual(try String(contentsOf: store.directory.appendingPathComponent("snapshot.damaged.json"), encoding: .utf8), "{ half")
    }

    func testOnlyTheRunningItemIsStopped() {
        let output = "gui/501/com.example = {\n\tactive count = 1\n\tpath = /Library/LaunchAgents/com.example.plist\n}"
        XCTAssertTrue(Removal.isLoaded(from: "/Library/LaunchAgents/com.example.plist", output))
        XCTAssertFalse(Removal.isLoaded(from: "/Users/sam/Library/LaunchAgents/com.example.plist", output))
        XCTAssertFalse(Removal.isLoaded(from: "/Library/LaunchAgents/com.example", output))
    }

    func testOlderFilesKeepWorking() throws {
        let preferences = try JSONDecoder().decode(Preferences.self, from: Data(#"{"intervalMinutes":15,"muted":["a"]}"#.utf8))
        XCTAssertEqual(preferences.intervalMinutes, 15)
        XCTAssertEqual(preferences.muted, ["a"])
        XCTAssertEqual(preferences.notifyFrom, .low)

        var silent = Preferences()
        silent.notifyFrom = nil
        XCTAssertNil(try JSONDecoder().decode(Preferences.self, from: JSONEncoder().encode(silent)).notifyFrom)

        var entry = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(
            Change(date: Date(), kind: .added, item: Item(category: .cron, key: "k", name: "n")))) as? [String: Any])
        entry["severity"] = nil
        XCTAssertEqual(try JSONDecoder().decode(Change.self, from: JSONSerialization.data(withJSONObject: entry)).severity, .medium)
    }

    func testParsers() {
        let sysext = "1 extension(s)\n--- com.apple.system_extension.driver_extension\nenabled\tactive\tteamID\tbundleID (version)\tname\t[state]\n*\t*\tABCDE12345\tcom.example.driver (6.0.0/6)\tcom.example.driver\t[activated enabled]\n"
        let parsed = Collectors.parseSystemExtensions(sysext)
        XCTAssertEqual(parsed.map(\.name), ["com.example.driver"])
        XCTAssertEqual(parsed.first?.fingerprint, "ABCDE12345")
        let plugins = Collectors.parsePluginKit("""
        +    com.example.blocker(4.0.9)\tED5A11AC\t2026-12-11 09:27:33 +0000\t/Applications/A (b).app/Contents/PlugIns/My Blocker.appex
             com.example.other.web(1.2)
         (2 plug-ins)
        """)
        XCTAssertEqual(plugins.map(\.id), ["com.example.blocker", "com.example.other.web"])
        XCTAssertEqual(plugins.map(\.path), ["/Applications/A (b).app/Contents/PlugIns/My Blocker.appex", nil])
    }

    func testPartsOfTheBrowserItselfAreNotListed() throws {
        let (payments, text) = ("nmmhkkegccagdldgiimedpiccmgmieda", "jmjflgjpcpepeafmmgdpfkogkghcpiha")
        for browser in ["Google/Chrome", "Microsoft Edge"] {
            for id in [payments, text] {
                let folder = env.home.appendingPathComponent("Library/Application Support/\(browser)/Default/Extensions/\(id)")
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            }
        }
        // Each is a part of one browser only. Anywhere else it is an extension like any other.
        XCTAssertEqual(try Browser.chromium.flatMap { try Collectors.extensions(of: $0, env) }.map { [$0.browser, $0.detail] }, [["Chrome", text], ["Edge", payments]])
    }

    func testChromiumExtensionNameUsesDefaultLocale() throws {
        let base = temp.appendingPathComponent("ext/1.0_0")
        try FileManager.default.createDirectory(at: base.appendingPathComponent("_locales/en"), withIntermediateDirectories: true)
        try Data(#"{"name":"__MSG_appName__","default_locale":"en"}"#.utf8).write(to: base.appendingPathComponent("manifest.json"))
        try Data(#"{"appname":{"message":"Tidy Tabs"}}"#.utf8).write(to: base.appendingPathComponent("_locales/en/messages.json"))
        XCTAssertEqual(Collectors.newestVersion(in: temp.appendingPathComponent("ext")).flatMap(Collectors.extensionName), "Tidy Tabs")
    }

    func testTheTimeLimitHoldsWhenAChildKeepsTheOutputOpen() {
        for script in ["sleep 5 & echo done", "exec >&- 2>&-; sleep 5"] {
            let start = Date()
            XCTAssertThrowsError(try Shell.run("/bin/sh", ["-c", script], timeout: 0.5), script)
            XCTAssertLessThan(Date().timeIntervalSince(start), 3, script)
        }
        XCTAssertEqual(try Shell.run("/bin/sh", ["-c", "echo done; exit 3"]).status, 3)
    }

    func testCommandsThatRunOutOfTimeLeaveNothingBlocked() throws {
        DispatchQueue.concurrentPerform(iterations: 80) { _ in
            _ = try? Shell.run("/bin/sh", ["-c", "sleep 8 & echo done"], timeout: 0.05)
        }
        XCTAssertEqual(try Shell.run("/bin/echo", ["still here"], timeout: 3).output, "still here\n")
    }

    func testDetailsComeFromTheNewestVersionOfAnExtension() throws {
        for versions in [["9.0_0", "10.0_0"], ["1.0_0", "1.0.1_0"], ["2.0_9", "2.0_10"]] {
            let folder = temp.appendingPathComponent(UUID().uuidString)
            for version in versions {
                let base = folder.appendingPathComponent(version)
                try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
                try JSONSerialization.data(withJSONObject: ["name": version]).write(to: base.appendingPathComponent("manifest.json"))
            }
            // A folder without a manifest is a leftover, not a version.
            try FileManager.default.createDirectory(at: folder.appendingPathComponent("99.0_0"), withIntermediateDirectories: true)
            XCTAssertEqual(Collectors.newestVersion(in: folder).flatMap(Collectors.extensionName), versions[1])
        }
    }

    func testSafariExtensionsAreListedByName() throws {
        func item(_ info: [String: Any]?) throws -> Item {
            let bundle = temp.appendingPathComponent("\(UUID().uuidString)/My Blocker.appex")
            try FileManager.default.createDirectory(at: bundle.appendingPathComponent("Contents"), withIntermediateDirectories: true)
            if let info {
                try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
                    .write(to: bundle.appendingPathComponent("Contents/Info.plist"))
            }
            return Collectors.safariExtension("com.example.blocker", path: bundle.path)
        }
        let named = try item(["CFBundleDisplayName": "My\nBlocker", "CFBundleName": "Target"])
        XCTAssertEqual(named.name, "My?Blocker")
        XCTAssertEqual(try item(["CFBundleDisplayName": "", "CFBundleName": "Target"]).name, "Target")
        XCTAssertEqual(try item(nil).name, "com.example.blocker")

        // Listed by identifier until now. Getting a name is not news.
        let before = Collectors.safariExtension("com.example.blocker", path: nil)
        func snapshot(_ item: Item) -> Snapshot {
            var snapshot = Snapshot()
            snapshot.categories = [.browserExtension]
            snapshot.items = [item.id: item]
            return snapshot
        }
        XCTAssertTrue(Engine.diff(old: snapshot(before), new: snapshot(named), now: Date()).isEmpty)
    }

    // MARK: Extension access

    /// Installs a version of an extension next to the ones that are there already.
    private func install(_ version: String, _ manifest: [String: Any]) throws {
        let folder = env.home.appendingPathComponent("Library/Application Support/Google/Chrome/Default/Extensions/abc/\(version)_0")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try JSONSerialization.data(withJSONObject: manifest.merging(["name": "Tidy"]) { a, _ in a })
            .write(to: folder.appendingPathComponent("manifest.json"))
    }

    func testABrowserThatCannotBeReadHidesNothingInTheOthers() throws {
        let profile = env.home.appendingPathComponent("Library/Application Support/Firefox/Profiles/x.default")
        try FileManager.default.createDirectory(at: profile, withIntermediateDirectories: true)
        try Data("{\"addons\":[]}".utf8).write(to: profile.appendingPathComponent("extensions.json"))
        let engine = engine()
        _ = engine.check()
        // Saved when all browsers were read in one check. That it had worked must not be forgotten.
        var saved = try XCTUnwrap(engine.store.loadSnapshot())
        saved.collectors = ["browsers"]
        engine.store.save(saved)

        try Data("{".utf8).write(to: profile.appendingPathComponent("extensions.json"))
        try install("1", ["permissions": ["tabs"]])
        let result = engine.check()
        XCTAssertEqual(result.failures.map(\.group), [.browsers])
        XCTAssertEqual(result.changes.map(\.item.name), ["Tidy"])
        try Data(#"{"addons":[{"id":"new","type":"extension","location":"app-profile"}]}"#.utf8).write(to: profile.appendingPathComponent("extensions.json"))
        XCTAssertEqual(engine.check().changes.map(\.item.name), ["new"])
    }

    func testAnUpdateThatAsksForMoreIsReportedOnceWithWhatIsNew() throws {
        let engine = engine()
        try install("9.0", ["permissions": ["storage"], "content_scripts": [["matches": ["https://mail.example.com/*"]]]])
        _ = engine.check()
        try install("10.0", ["permissions": ["tabs", "storage"], "host_permissions": ["https://*.example.com/*"]])
        let changes = engine.check().changes
        XCTAssertEqual(changes.map(\.kind), [.changed])
        XCTAssertEqual(changes.first?.gained, Access(permissions: ["tabs"], sites: ["*.example.com"]))
        XCTAssertEqual(changes.first?.severity, .medium)
        XCTAssertEqual(engine.store.loadChanges().first?.gained, changes.first?.gained)
        XCTAssertTrue(engine.check().changes.isEmpty)
    }

    func testAnUpdateThatAsksForNothingNewIsQuiet() throws {
        let engine = engine()
        try install("1", ["permissions": ["tabs", "storage", "*://*.example.com/*"], "host_permissions": ["https://other.test/a/*"]])
        _ = engine.check()
        // Another order, one permission less, sites the old ones cover, another path and a stricter scheme.
        try install("2", ["permissions": ["storage"], "host_permissions": ["https://other.test/b/*", "https://example.com/*"],
                          "content_scripts": [["matches": ["https://a.b.example.com/x"]]], "optional_permissions": ["history"]])
        XCTAssertTrue(engine.check().changes.isEmpty)
        // What was given up and comes back is news.
        try install("3", ["permissions": ["storage", "tabs"]])
        XCTAssertEqual(engine.check().changes.first?.gained, Access(permissions: ["tabs"], sites: []))
    }

    func testAccessIsLearnedQuietlyAndNotForgotten() throws {
        let engine = engine()
        try install("1", ["permissions": ["storage"]])
        _ = engine.check()
        // Saved by a version that did not record access.
        var saved = try XCTUnwrap(engine.store.loadSnapshot())
        for id in saved.items.keys { saved.items[id]?.access = nil }
        engine.store.save(saved)
        XCTAssertTrue(engine.check().changes.isEmpty)

        // A manifest caught half written must not wipe what is known.
        try install("2", [:])
        let half = env.home.appendingPathComponent("Library/Application Support/Google/Chrome/Default/Extensions/abc/2_0/manifest.json")
        try Data("{".utf8).write(to: half)
        XCTAssertTrue(engine.check().changes.isEmpty)
        try install("2", ["permissions": ["storage", "nativeMessaging"]])
        XCTAssertEqual(engine.check().changes.first?.gained?.permissions, ["nativeMessaging"])
    }

    func testAccessInAManifest() {
        func access(_ manifest: [String: Any]) -> Access { Access(manifest: manifest) }
        XCTAssertEqual(access(["permissions": ["tabs", "http://*/*", "file:///*", ["usbDevices": []]]]),
                       Access(permissions: ["tabs", "usbDevices"], sites: ["file://", "http://*"]))
        XCTAssertEqual(access(["permissions": ["http://*/*", "https://*/*"]]).sites, ["*"])
        XCTAssertEqual(access(["host_permissions": ["<all_urls>", "*://localhost:8080/*", "https://A.example/*"]]).sites, ["*", "a.example", "localhost"])
        XCTAssertEqual(access([:]), Access(permissions: [], sites: []))
        XCTAssertEqual(access(["chrome_settings_overrides": ["homepage": "x"], "chrome_url_overrides": ["newtab": "x"], "devtools_page": "x"]).permissions,
                       ["chrome_settings_overrides", "chrome_url_overrides", "devtools_page"])
        func gained(_ old: String, _ new: String) -> [String]? { access(["permissions": [new]]).beyond(access(["permissions": [old]]))?.sites }
        XCTAssertNil(gained("<all_urls>", "https://a.example/*"))
        XCTAssertNil(gained("*://*/*", "http://a.example/*"))
        XCTAssertNil(gained("http://*/*", "http://a.example/*"))
        XCTAssertNil(gained("http://*.a.example/*", "http://b.a.example/*"))
        XCTAssertEqual(gained("http://*/*", "https://*/*"), ["*"])
        XCTAssertEqual(gained("http://a.example/*", "https://a.example/*"), ["a.example"])
        XCTAssertEqual(gained("*://*/*", "file:///*"), ["file://"])
        // A name that only ends the same is another site.
        XCTAssertEqual(access(["permissions": ["https://notexample.com/*"]]).beyond(access(["permissions": ["*://*.example.com/*"]]))?.sites, ["notexample.com"])
        XCTAssertEqual(access(["permissions": ["*://*.example.com/*"]]).beyond(access(["permissions": ["*://example.com/*"]]))?.sites, ["*.example.com"])
    }

    func testFirefoxAccess() throws {
        let profile = env.home.appendingPathComponent("Library/Application Support/Firefox/Profiles/x.default")
        try FileManager.default.createDirectory(at: profile, withIntermediateDirectories: true)
        func write(_ permissions: String, _ origins: String) throws {
            try Data(#"{"addons":[{"id":"a","type":"extension","location":"app-profile","userPermissions":{"permissions":[\#(permissions)],"origins":[\#(origins)]}}]}"#.utf8)
                .write(to: profile.appendingPathComponent("extensions.json"))
        }
        let engine = engine()
        try write(#""tabs""#, "")
        _ = engine.check()
        try write(#""tabs","history""#, #""https://*/*""#)
        XCTAssertEqual(engine.check().changes.first?.gained, Access(permissions: ["history"], sites: ["*"]))
    }

    func testTheReviewShowsEverythingGainedSinceTheLastDecision() {
        let item = Item(category: .browserExtension, key: "Chrome/Default/abc", name: "Tidy")
        func gain(_ permission: String, minutesAgo: Double) -> Change {
            Change(date: Date().addingTimeInterval(-60 * minutesAgo), kind: .changed, item: item, gained: Access(permissions: [permission], sites: []))
        }
        let changes = [gain("alarms", minutesAgo: 1), gain("nativeMessaging", minutesAgo: 2), gain("tabs", minutesAgo: 3)]
        var preferences = Preferences()
        preferences.kept = [Note.change(changes[2]).id]
        let notes = Attention.notes(snapshot: nil, changes: changes, preferences: preferences, lastCheck: Date())
        guard case .change(let shown)? = notes.first, notes.count == 1 else { return XCTFail("\(notes)") }
        XCTAssertEqual(shown.id, changes[0].id)
        XCTAssertEqual(shown.gained?.permissions, ["alarms", "nativeMessaging"])
    }

    func testAccessThatWasGivenUpAgainIsNotShownAsNew() {
        var item = Item(category: .browserExtension, key: "Chrome/Default/abc", name: "Tidy")
        item.access = Access(permissions: ["cookies"], sites: ["a.example"])
        let changes = [Change(date: Date(), kind: .changed, item: item, gained: Access(permissions: ["cookies"], sites: [])),
                       Change(date: Date().addingTimeInterval(-60), kind: .changed, item: item, gained: Access(permissions: ["tabs"], sites: ["*", "a.example"]))]
        guard case .change(let shown)? = Attention.notes(snapshot: nil, changes: changes, preferences: Preferences(), lastCheck: Date()).first else { return XCTFail() }
        XCTAssertEqual(shown.gained, Access(permissions: ["cookies"], sites: ["a.example"]))
    }

    func testAnExtensionNobodyHasReviewedStaysNewWhenItGainsAccess() {
        var item = Item(category: .browserExtension, key: "Chrome/Default/abc", name: "Tidy")
        item.access = Access(permissions: ["alarms", "nativeMessaging"], sites: ["*"])
        let added = Change(date: Date().addingTimeInterval(-120), kind: .added, item: item)
        let update = Change(date: Date(), kind: .changed, item: item, gained: Access(permissions: ["alarms"], sites: []))
        func shown(_ preferences: Preferences) -> Change? {
            guard case .change(let change)? = Attention.notes(snapshot: nil, changes: [update, added], preferences: preferences, lastCheck: Date()).first else { return nil }
            return change
        }
        XCTAssertEqual(shown(Preferences())?.kind, .added)
        XCTAssertEqual(shown(Preferences())?.gained, item.access)
        XCTAssertEqual(shown(Preferences())?.id, update.id)
        var preferences = Preferences()
        preferences.kept = [Note.change(added).id]
        XCTAssertEqual(shown(preferences)?.kind, .changed)
        XCTAssertEqual(shown(preferences)?.gained, update.gained)
    }

    // MARK: Startup items inside apps

    func testStartupItemsInsideAppsAreListedWhenTheyAreOn() throws {
        func write(_ plist: [String: Any], _ path: String) throws {
            let url = env.root.appendingPathComponent(path)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0).write(to: url)
        }
        try write(["CFBundleIdentifier": "com.example.on"], "Applications/Notes.app/Contents/Library/LoginItems/Helper.app/Contents/Info.plist")
        try write(["CFBundleIdentifier": "com.example.off"], "Applications/Mail.app/Contents/Library/LoginItems/Helper.app/Contents/Info.plist")
        try write(["CFBundleIdentifier": "com.example.never"], "Applications/Chat.app/Contents/Library/LoginItems/Helper.app/Contents/Info.plist")
        try write(["Label": "com.example.agent", "BundleProgram": "Contents/MacOS/Agent"], "Applications/Suite/Sync.app/Contents/Library/LaunchAgents/a.plist")
        try write(["Label": "com.example.script", "ProgramArguments": ["/bin/sh", "-c", "x"]], "Applications/Odd.app/Contents/Library/LaunchAgents/b.plist")
        try write(["Label": "com.example.daemon", "BundleProgram": "Contents/MacOS/D"], "Applications/Odd.app/Contents/Library/LaunchDaemons/c.plist")

        let user = ["com.example.on": true, "com.example.off": false, "com.example.agent": true, "com.example.script": true]
        let items = try Collectors.appItems(env, user: user, system: ["com.example.daemon": true])
        XCTAssertEqual(items.map(\.label), ["com.example.on", "com.example.script", "com.example.daemon", "com.example.agent"])
        XCTAssertEqual(items.map(\.name), ["Notes", "Odd", "Odd", "Sync"])
        XCTAssertEqual(items.map(\.launch), [.plain, .command, .plain, .plain])
        XCTAssertEqual(items[3].program, env.root.path + "/Applications/Suite/Sync.app/Contents/MacOS/Agent")
        XCTAssertTrue(items.allSatisfy { Removal.openCommands(for: $0) == nil && !$0.category.removable })
        XCTAssertEqual(Severity.of(Change(date: Date(), kind: .added, item: items[1]), knownTeams: []), .high)

        // Another item with a label that is already in use must not take the place of the first one.
        try write(["Label": "com.example.script", "BundleProgram": "Contents/MacOS/X"], "Applications/Zoo.app/Contents/Library/LaunchAgents/b.plist")
        try write(["Label": "com.example.script", "BundleProgram": "Contents/MacOS/X"], "Applications/Zoo.app/Contents/Library/LaunchDaemons/b.plist")
        let same = try Collectors.appItems(env, user: user, system: ["com.example.script": true]).filter { $0.label == "com.example.script" }
        XCTAssertEqual(same.count, 3)
        XCTAssertEqual(Set(same.map(\.id)).count, 3)
    }

    func testLaunchctlTellsWhatIsOn() throws {
        let new = "\n\tdisabled services = {\n\t\t\"com.example.a\" => enabled\n\t\t\"com.example.b\" => disabled\n\t}\n"
        XCTAssertEqual(try Collectors.parseEnabled(new), ["com.example.a": true, "com.example.b": false])
        // Older systems answer whether the item is disabled.
        let old = "disabled services = {\n\t\"com.example.a\" => false\n\t\"com.example.b\" => true\n}"
        XCTAssertEqual(try Collectors.parseEnabled(old), ["com.example.a": true, "com.example.b": false])
        XCTAssertEqual(try Collectors.parseEnabled("disabled services = {\n}"), [:])
        XCTAssertThrowsError(try Collectors.parseEnabled("Could not find domain"))
        XCTAssertThrowsError(try Collectors.parseEnabled("disabled services = {\n\t\"com.example.a\" => maybe\n}"))
        XCTAssertEqual(try Collectors.parseEnabled("disabled services = {\n\t\"odd\" => name\" => enabled\n}"), ["odd\" => name": true])
        XCTAssertThrowsError(try Collectors.parseEnabled("disabled services = {\n\t\"com.example\n.a\" => enabled\n}"))
    }
}
