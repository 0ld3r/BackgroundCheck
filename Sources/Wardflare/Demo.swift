import Foundation
import WardflareCore

/// Made-up data for screenshots and for trying the interface without touching a real Mac's state.
enum Demo {
    @MainActor static func fill(_ model: AppModel) {
        var snapshot = Snapshot()
        func add(_ item: Item, _ signer: Signer? = nil) {
            var item = item
            item.signer = signer
            snapshot.items[item.id] = item
        }
        func agent(_ category: WardflareCore.Category, _ name: String, _ program: String, _ signer: Signer) -> Item {
            var item = Item(category: category, key: name, name: name, detail: program,
                            path: "/Library/LaunchAgents/\(name).plist", fingerprint: "a", label: name)
            item.program = program
            add(item, signer)
            return item
        }
        let northwind = Signer.developer(name: "Northwind Software Ltd", team: "8KQ2N7XWLD")
        let harbor = Signer.developer(name: "Harbor Audio Inc.", team: "T4M9ZC6PRA")
        _ = agent(.launchAgentUser, "com.northwind.sync.agent", "/Applications/Northwind Sync.app/Contents/MacOS/SyncAgent", northwind)
        _ = agent(.launchAgentUser, "com.harboraudio.updater", "/Applications/Harbor.app/Contents/Helpers/Updater", harbor)
        let odd = agent(.launchAgentUser, "com.quickconvert.helper", "/Users/sam/.local/share/qc/helper", .unsigned)
        let menu = agent(.launchAgentSystem, "com.northwind.menu", "/Applications/Northwind Sync.app/Contents/MacOS/Menu", northwind)
        _ = agent(.launchDaemon, "com.northwind.sync.daemon", "/Library/PrivilegedHelperTools/com.northwind.sync.helper", northwind)
        _ = agent(.launchDaemon, "com.harboraudio.driver.loader", "/Library/Audio/Plug-Ins/HAL/Harbor.driver/Contents/MacOS/Loader", harbor)
        _ = agent(.appItem, "Harbor", "/Applications/Harbor.app/Contents/Library/LoginItems/Harbor Launcher.app", harbor)
        add(Item(category: .helper, key: "h", name: "com.northwind.sync.helper", path: "/Library/PrivilegedHelperTools/com.northwind.sync.helper"), northwind)
        add(Item(category: .systemExtension, key: "s", name: "com.harboraudio.driver", detail: "Team T4M9ZC6PRA"))

        func ext(_ browser: String, _ profile: String, _ name: String, _ id: String) -> Item {
            let item = Item(category: .browserExtension, key: "\(browser)/\(profile)/\(id)", name: name, detail: id,
                            section: "\(browser) · \(profile)", browser: browser, profile: "Default")
            add(item)
            return item
        }
        _ = ext("Safari", "Extensions", "Content Shield", "com.contentshield.safari")
        _ = ext("Chrome", "Personal", "Password Vault", "abcdefghijklmnopabcdefghijklmnop")
        _ = ext("Chrome", "Personal", "Tab Tidy", "bcdefghijklmnopabcdefghijklmnopa")
        let coupon = ext("Chrome", "Personal", "Coupon Finder Plus", "cdefghijklmnopabcdefghijklmnopab")
        _ = ext("Chrome", "Work", "Password Vault", "abcdefghijklmnopabcdefghijklmnop")
        let meeting = ext("Chrome", "Work", "Meeting Notes", "defghijklmnopabcdefghijklmnopabc")
        _ = ext("Brave", "Personal", "Password Vault", "abcdefghijklmnopabcdefghijklmnop")
        _ = ext("Firefox", "default-release", "Reader Colors", "reader@example.org")

        for (name, value) in [("FileVault", "on"), ("Firewall", "on"), ("System Integrity Protection", "on"), ("Gatekeeper", "on"),
                              ("Automatic macOS updates", "on"), ("Security responses and system files", "on"),
                              ("XProtect and Gatekeeper data updates", "on"), ("Remote Login (SSH)", "closed"),
                              ("Screen Sharing", "open"), ("File Sharing", "closed")] {
            add(Item(category: .setting, key: name, name: name, detail: value, fingerprint: value))
        }
        add(Item(category: .profile, key: "mdm", name: "Device management (MDM)", detail: "no", fingerprint: "no"))
        add(Item(category: .shellFile, key: ".zshrc", name: ".zshrc", path: "/Users/sam/.zshrc", fingerprint: "a"))
        add(Item(category: .hosts, key: "hosts", name: "/etc/hosts", path: "/etc/hosts", fingerprint: "a"))
        snapshot.categories = Set(WardflareCore.Category.allCases)

        let now = Date()
        let screen = snapshot.items.values.first { $0.name == "Screen Sharing" }!
        let old = Item(category: .launchAgentUser, key: "old", name: "com.printworks.statusmonitor")
        let zshrc = snapshot.items.values.first { $0.name == ".zshrc" }!
        model.snapshot = snapshot
        model.lastCheck = now.addingTimeInterval(-240)
        model.changes = [
            Change(date: now.addingTimeInterval(-1_500), kind: .added, item: odd, severity: .high),
            Change(date: now.addingTimeInterval(-9_000), kind: .added, item: coupon),
            Change(date: now.addingTimeInterval(-9_020), kind: .changed, item: meeting,
                   gained: Access(permissions: ["history", "tabs"], sites: ["*"])),
            Change(date: now.addingTimeInterval(-9_050), kind: .changed, item: menu, previous: "b", severity: .low),
            Change(date: now.addingTimeInterval(-9_100), kind: .changed, item: screen, previous: "closed"),
            Change(date: now.addingTimeInterval(-100_000), kind: .removed, item: old),
            Change(date: now.addingTimeInterval(-270_000), kind: .changed, item: zshrc, previous: "b"),
        ]
        model.preferences.reviewedAt = now.addingTimeInterval(-86_400)
        model.launchAtLogin = true
    }
}
