import CryptoKit
import Foundation

public struct Environment: Sendable {
    public var home: URL
    public var root: URL
    /// False in tests: collectors that shell out to system tools return nothing.
    public var runCommands: Bool

    public init(home: URL, root: URL, runCommands: Bool) {
        self.home = home
        self.root = root
        self.runCommands = runCommands
    }

    /// `WARDFLARE_SCAN_ROOT` points the file-based checks at a folder with `home` and `root` inside,
    /// so a trial run can add and remove startup items without touching the real ones.
    public static var live: Environment {
        if let trial = ProcessInfo.processInfo.environment["WARDFLARE_SCAN_ROOT"], !trial.isEmpty {
            let base = URL(fileURLWithPath: trial).resolvingSymlinksInPath()
            return Environment(home: base.appendingPathComponent("home"), root: base.appendingPathComponent("root"), runCommands: true)
        }
        return Environment(home: FileManager.default.homeDirectoryForCurrentUser,
                    root: URL(fileURLWithPath: "/"), runCommands: true)
    }

    func system(_ path: String) -> URL { root.appendingPathComponent(path) }

    public var launchDirectories: [(URL, Category)] {
        [(home.appendingPathComponent("Library/LaunchAgents"), .launchAgentUser),
         (system("Library/LaunchAgents"), .launchAgentSystem),
         (system("Library/LaunchDaemons"), .launchDaemon)]
    }

    public var namedDirectories: [(URL, Category)] {
        [(system("Library/PrivilegedHelperTools"), .helper),
         (system("Library/Security/SecurityAgentPlugins"), .authPlugin),
         (system("Library/Extensions"), .kernelExtension)]
    }

    /// Directories worth watching for immediate checks.
    public var watchedDirectories: [URL] {
        launchDirectories.map(\.0) + namedDirectories.map(\.0)
    }
}

public struct Browser: Sendable {
    public let name: String
    public let app: String
    let support: String
    let scheme: String

    init(name: String, app: String, support: String, scheme: String = "chrome") {
        self.name = name
        self.app = app
        self.support = support
        self.scheme = scheme
    }

    public static let chromium: [Browser] = [
        Browser(name: "Chrome", app: "Google Chrome", support: "Google/Chrome"),
        Browser(name: "Brave", app: "Brave Browser", support: "BraveSoftware/Brave-Browser"),
        Browser(name: "Edge", app: "Microsoft Edge", support: "Microsoft Edge", scheme: "edge"),
        Browser(name: "Arc", app: "Arc", support: "Arc/User Data"),
        Browser(name: "Vivaldi", app: "Vivaldi", support: "Vivaldi"),
        Browser(name: "Chromium", app: "Chromium", support: "Chromium"),
    ]
}

struct Collector {
    let id: String
    let categories: [Category]
    /// Which items of its categories are its own, for collectors that share a category.
    var owns: (Item) -> Bool = { _ in true }
    let collect: (Environment) throws -> [Item]
}

enum Collectors {
    static let all: [Collector] = [
        Collector(id: "launch", categories: [.launchAgentUser, .launchAgentSystem, .launchDaemon], collect: launchItems),
        Collector(id: "app items", categories: [.appItem], collect: appItems),
        Collector(id: "named", categories: [.helper, .authPlugin, .kernelExtension], collect: namedItems),
        Collector(id: "files", categories: [.shellFile, .sshKeys, .hosts], collect: files),
        Collector(id: "cron", categories: [.cron], collect: cron),
        Collector(id: "system extensions", categories: [.systemExtension], collect: systemExtensions),
        Collector(id: "profiles", categories: [.profile], collect: profiles),
        Collector(id: "browser Firefox", categories: [.browserExtension], owns: { $0.browser == "Firefox" }) { env in
            try firefoxExtensions(env.home.appendingPathComponent("Library/Application Support/Firefox/Profiles"))
        },
        Collector(id: "safari", categories: [.browserExtension], owns: { $0.browser == "Safari" }, collect: safariExtensions),
    ] + Browser.chromium.map { browser in
        Collector(id: "browser " + browser.name, categories: [.browserExtension], owns: { $0.browser == browser.name }) { env in
            try extensions(of: browser, env)
        }
    } + settings.map { name, read in
        Collector(id: name, categories: [.setting], owns: { $0.name == name }) { env in
            guard env.runCommands else { return [] }
            let value = try read()
            return [Item(category: .setting, key: name, name: name, detail: value, fingerprint: value)]
        }
    }

    static func digest(_ data: Data) -> String {
        SHA256.hash(data: data).prefix(8).map { String(format: "%02x", $0) }.joined()
    }

    /// Empty when the folder does not exist. A folder that can't be read throws, because "nothing there"
    /// and "not allowed to look" are different answers.
    static func visibleNames(in directory: URL) throws -> [String] {
        guard let handle = opendir(directory.path) else {
            if errno == ENOENT || errno == ENOTDIR { return [] }
            throw ShellError(message: "\(directory.path): \(String(cString: strerror(errno)))")
        }
        closedir(handle)
        return try FileManager.default.contentsOfDirectory(atPath: directory.path).filter { !$0.hasPrefix(".") }.sorted()
    }

    // MARK: Startup

    static func launchItems(_ env: Environment) throws -> [Item] {
        var items: [Item] = []
        for (directory, category) in env.launchDirectories {
            for name in try visibleNames(in: directory) {
                let url = directory.appendingPathComponent(name)
                var item = Item(category: category, key: name, name: name.hasSuffix(".plist") ? String(name.dropLast(6)) : name,
                                path: url.path, fingerprint: "unreadable")
                if let data = try? Data(contentsOf: url) {
                    item.fingerprint = digest(data)
                    if let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] {
                        describe(&item, from: plist)
                    }
                }
                items.append(item)
            }
        }
        return items
    }

    /// Startup items that live inside an app and are switched on through macOS's newer login item system. An app
    /// that registers itself instead of a part of itself leaves no trace that can be read without root.
    static func appItems(_ env: Environment) throws -> [Item] {
        guard env.runCommands else { return [] }
        func enabled(_ domain: String) throws -> [String: Bool] {
            try parseEnabled(Shell.run("/bin/launchctl", ["print-disabled", domain]).output)
        }
        return try appItems(env, user: enabled("gui/\(getuid())"), system: enabled("system"))
    }

    static func appItems(_ env: Environment, user: [String: Bool], system: [String: Bool]) throws -> [Item] {
        var items: [Item] = []
        for app in try apps(in: env.system("Applications")) + apps(in: env.home.appendingPathComponent("Applications")) {
            let name = app.deletingPathExtension().lastPathComponent
            func contents(_ folder: String) -> [URL] {
                let url = app.appendingPathComponent("Contents/Library/" + folder)
                return ((try? visibleNames(in: url)) ?? []).map(url.appendingPathComponent)
            }
            for helper in contents("LoginItems") {
                guard let info = NSDictionary(contentsOf: helper.appendingPathComponent("Contents/Info.plist")),
                      let label = info["CFBundleIdentifier"] as? String, user[label] == true else { continue }
                items.append(appItem(label, name, at: helper, from: ["Label": label, "Program": helper.path]))
            }
            for (folder, enabled) in [("LaunchAgents", user), ("LaunchDaemons", system)] {
                for file in contents(folder) where file.pathExtension == "plist" {
                    guard var plist = NSDictionary(contentsOf: file) as? [String: Any],
                          let label = plist["Label"] as? String, enabled[label] == true else { continue }
                    if let program = plist["BundleProgram"] as? String { plist["Program"] = app.appendingPathComponent(program).path }
                    var item = appItem(label, name, at: file, from: plist)
                    if let data = try? Data(contentsOf: file) { item.fingerprint = digest(data) }
                    items.append(item)
                }
            }
        }
        return items
    }

    private static func appItem(_ label: String, _ app: String, at file: URL, from plist: [String: Any]) -> Item {
        // Two apps, or an agent and a daemon of one app, can use the same label.
        var item = Item(category: .appItem, key: label + "|" + file.path, name: app, path: file.path)
        describe(&item, from: plist)
        return item
    }

    /// Apps in the folder and one level down, where suites keep theirs.
    private static func apps(in folder: URL) throws -> [URL] {
        try visibleNames(in: folder).flatMap { name -> [URL] in
            let url = folder.appendingPathComponent(name)
            if name.hasSuffix(".app") { return [url] }
            return ((try? visibleNames(in: url)) ?? []).filter { $0.hasSuffix(".app") }.map(url.appendingPathComponent)
        }
    }

    /// Lines look like `"com.example.helper" => enabled`. Older systems say `false` for the same: not disabled.
    static func parseEnabled(_ output: String) throws -> [String: Bool] {
        guard output.contains("disabled services = {") else { throw ShellError(message: "launchctl: \(output.prefix(80))") }
        var states: [String: Bool] = [:]
        for line in output.split(separator: "\n") {
            let line = line.trimmingCharacters(in: .whitespaces)
            guard line.hasPrefix("\"") else { continue }
            // Apps choose their labels, so a label can contain the separator too. The state is after the last one.
            let separator = line.range(of: "\" => ", options: .backwards)
            let label = separator.map { String(line[..<$0.lowerBound].dropFirst()) } ?? ""
            switch separator.map({ line[$0.upperBound...] }) {
            case "enabled", "false": states[label] = true
            case "disabled", "true": states[label] = false
            default: throw ShellError(message: "launchctl: \(line.prefix(80))")
            }
        }
        return states
    }

    private static func describe(_ item: inout Item, from plist: [String: Any]) {
        let command = plist["ProgramArguments"] as? [String] ?? []
        let program = plist["Program"] as? String ?? command.first ?? ""
        let environment = plist["EnvironmentVariables"] as? [String: Any] ?? [:]
        item.label = (plist["Label"] as? String).map(clean)
        item.detail = clean(program)
        item.program = program
        let customized = command.count > 1 || !environment.isEmpty || plist["StandardInPath"] != nil
        if customized { item.detail = clean(([program] + command.dropFirst()).joined(separator: " ")) }
        if environment.keys.contains(where: loadsCode) {
            item.launch = .injected
        } else if isInterpreter(program) || isSystemTool(program) {
            item.launch = .command
        } else {
            item.launch = customized ? .customized : .plain
        }
        if let file = item.signedFile {
            let signer = Signature.signer(ofFileAt: file)
            if signer == .apple, !paths(file).allSatisfy({ $0.hasPrefix("/library/apple/") }) {
                // Apple's own programs start from its protected folders. This is a copy of one,
                // possibly renamed to hide what it is.
                item.launch = .command
            } else {
                item.signer = signer
            }
        }
    }

    /// The path as written and the file it leads to, so a link can't hide either.
    private static func paths(_ program: String) -> [String] {
        let url = URL(fileURLWithPath: program)
        return [url.standardizedFileURL.path, url.resolvingSymlinksInPath().path].map { $0.lowercased() }
    }

    static func isInterpreter(_ program: String) -> Bool {
        paths(program).contains { path in
            let name = (path as NSString).lastPathComponent
            return ["sh", "bash", "zsh", "dash", "ksh", "csh", "tcsh", "fish", "env", "osascript", "node", "deno", "bun", "java", "php", "lua"].contains(name)
                || ["python", "ruby", "perl", "tclsh", "wish"].contains(where: name.hasPrefix)
        }
    }

    /// Tools that ship with macOS do what they are told, and there are too many ways to tell them
    /// (arguments, input files, sockets, a working directory) to sort the harmless uses from the rest.
    static func isSystemTool(_ program: String) -> Bool {
        paths(program).contains { path in
            ["/bin/", "/sbin/", "/usr/bin/", "/usr/sbin/", "/usr/libexec/", "/system/"].contains(where: path.hasPrefix)
        }
    }

    /// Environment variables known to make a program load or run something else. Any other variable
    /// still keeps the item from rating low.
    static func loadsCode(_ variable: String) -> Bool {
        let name = variable.uppercased()
        return ["DYLD_", "PYTHON", "PERL", "RUBY", "NODE_", "ELECTRON_", "LUA_", "PHP"].contains(where: name.hasPrefix)
            || ["BASH_ENV", "ENV", "ZDOTDIR"].contains(name) || (name.contains("JAVA") || name.contains("JDK")) && name.contains("OPTIONS")
    }

    static func namedItems(_ env: Environment) throws -> [Item] {
        try env.namedDirectories.flatMap { directory, category in
            try visibleNames(in: directory).map { name in
                let path = directory.appendingPathComponent(name).path
                var item = Item(category: category, key: name, name: name,
                                detail: category == .helper ? path : "", path: path)
                item.signer = Signature.signer(ofFileAt: path)
                return item
            }
        }
    }

    // MARK: Files

    static func files(_ env: Environment) -> [Item] {
        var items: [Item] = []
        for name in [".zshrc", ".zprofile", ".zshenv", ".zlogin", ".profile", ".bash_profile", ".bashrc"] {
            let url = env.home.appendingPathComponent(name)
            if let data = try? Data(contentsOf: url) {
                items.append(Item(category: .shellFile, key: name, name: name, path: url.path, fingerprint: digest(data)))
            }
        }
        let keys = env.home.appendingPathComponent(".ssh/authorized_keys")
        if let data = try? Data(contentsOf: keys) {
            items.append(Item(category: .sshKeys, key: "authorized_keys", name: "authorized_keys",
                              path: keys.path, fingerprint: digest(data)))
        }
        let hosts = env.system("etc/hosts")
        if let data = try? Data(contentsOf: hosts) {
            items.append(Item(category: .hosts, key: "hosts", name: "/etc/hosts", path: hosts.path, fingerprint: digest(data)))
        }
        return items
    }

    static func cron(_ env: Environment) throws -> [Item] {
        guard env.runCommands else { return [] }
        let (status, output) = try Shell.run("/usr/bin/crontab", ["-l"])
        if output.contains("no crontab") { return [] }
        guard status == 0 else { throw ShellError(message: "crontab: \(output.prefix(80))") }
        return [Item(category: .cron, key: "crontab", name: "crontab", fingerprint: digest(Data(output.utf8)))]
    }

    // MARK: System

    static func systemExtensions(_ env: Environment) throws -> [Item] {
        guard env.runCommands else { return [] }
        return parseSystemExtensions(try Shell.run("/usr/bin/systemextensionsctl", ["list"]).output)
    }

    static func parseSystemExtensions(_ output: String) -> [Item] {
        output.split(separator: "\n").compactMap { line in
            let parts = line.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
            guard parts.count >= 4, parts[2] != "teamID", parts[3].contains(".") else { return nil }
            let bundle = parts[3].split(separator: " ").first.map(String.init) ?? parts[3]
            return Item(category: .systemExtension, key: bundle, name: bundle,
                        detail: "Team " + parts[2], fingerprint: parts[2])
        }
    }

    static func profiles(_ env: Environment) throws -> [Item] {
        guard env.runCommands else { return [] }
        // `profiles list` leaves out the device's own profiles unless run as root.
        let report = try Shell.run("/usr/sbin/system_profiler", ["SPConfigurationProfileDataType", "-xml"]).output
        let enrollment = try Shell.run("/usr/bin/profiles", ["status", "-type", "enrollment"]).output
        return try parseProfiles(report) + [parseEnrollment(enrollment)]
    }

    static func parseProfiles(_ report: String) throws -> [Item] {
        guard let root = try? PropertyListSerialization.propertyList(from: Data(report.utf8), format: nil) as? [[String: Any]] else {
            throw ShellError(message: "system_profiler: unexpected output")
        }
        func children(_ node: [String: Any]) -> [[String: Any]] { node["_items"] as? [[String: Any]] ?? [] }
        return root.flatMap(children).flatMap(children).compactMap { profile in
            guard let id = profile["spconfigprofile_profile_identifier"] as? String else { return nil }
            // The prefix keeps a profile from passing itself off as the enrollment item.
            return Item(category: .profile, key: "id:" + id, name: profile["_name"] as? String ?? id, detail: id)
        }
    }

    static func parseEnrollment(_ output: String) throws -> Item {
        var enrolled: String?, server = ""
        for line in output.split(separator: "\n") {
            if line.hasPrefix("MDM enrollment:") {
                enrolled = line.dropFirst("MDM enrollment:".count).trimmingCharacters(in: .whitespaces).lowercased()
            } else if line.hasPrefix("MDM server:") {
                let value = line.dropFirst("MDM server:".count).trimmingCharacters(in: .whitespaces)
                server = URL(string: value)?.host ?? ""
            }
        }
        guard let enrolled else { throw ShellError(message: "profiles: unexpected output") }
        let value = server.isEmpty ? enrolled : "\(enrolled) · \(server)"
        return Item(category: .profile, key: "mdm", name: "Device management (MDM)", detail: value, fingerprint: value)
    }

    // MARK: Browsers

    /// Parts of the browser that sit among the extensions in every profile. The browser's own extensions
    /// page leaves them out, so there is nothing to review or remove.
    private static let builtIn = [
        "Chrome": "nmmhkkegccagdldgiimedpiccmgmieda", // Chrome Web Store Payments
        "Edge": "jmjflgjpcpepeafmmgdpfkogkghcpiha", // Edge relevant text changes
    ]

    static func extensions(of browser: Browser, _ env: Environment) throws -> [Item] {
        let base = env.home.appendingPathComponent("Library/Application Support/" + browser.support)
        var items: [Item] = []
        let names = profileNames(base)
        for profile in try visibleNames(in: base) {
            let extensions = base.appendingPathComponent(profile).appendingPathComponent("Extensions")
            for id in try visibleNames(in: extensions) where id != "Temp" && id != builtIn[browser.name] {
                let directory = extensions.appendingPathComponent(id)
                var isDirectory: ObjCBool = false
                guard FileManager.default.fileExists(atPath: directory.path, isDirectory: &isDirectory),
                      isDirectory.boolValue else { continue }
                let newest = newestVersion(in: directory)
                var item = Item(category: .browserExtension, key: "\(browser.name)/\(profile)/\(id)",
                                name: newest.flatMap(extensionName) ?? id, detail: id,
                                section: "\(browser.name) · \(names[profile] ?? profile)",
                                path: directory.path, browser: browser.name, profile: profile)
                item.access = newest.map { Access(manifest: $0.manifest) }
                items.append(item)
            }
        }
        return items
    }

    static func profileNames(_ base: URL) -> [String: String] {
        guard let data = try? Data(contentsOf: base.appendingPathComponent("Local State")),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let cache = (json["profile"] as? [String: Any])?["info_cache"] as? [String: Any] else { return [:] }
        return cache.compactMapValues { ($0 as? [String: Any])?["name"] as? String }
    }

    /// The newest version that has a manifest. A browser can leave an empty folder behind.
    static func newestVersion(in directory: URL) -> (folder: URL, manifest: [String: Any])? {
        let versions = ((try? visibleNames(in: directory)) ?? []).sorted { isOlderVersion($1, $0) }
        return versions.lazy.map(directory.appendingPathComponent)
            .compactMap { folder in json(folder.appendingPathComponent("manifest.json")).map { (folder, $0) } }.first
    }

    /// `__MSG_key__` is looked up in the default locale.
    static func extensionName(_ folder: URL, _ manifest: [String: Any]) -> String? {
        guard var name = manifest["name"] as? String else { return nil }
        if name.hasPrefix("__MSG_"), name.hasSuffix("__") {
            let key = String(name.dropFirst(6).dropLast(2)).lowercased()
            let locale = manifest["default_locale"] as? String ?? "en"
            let messages = json(folder.appendingPathComponent("_locales/\(locale)/messages.json")) ?? [:]
            let match = messages.first { $0.key.lowercased() == key }?.value as? [String: Any]
            name = match?["message"] as? String ?? ""
        }
        return name.isEmpty ? nil : String(name.prefix(80))
    }

    /// Version folders are named like `10.2.1_0`. The number after the line tells apart installs of the same version.
    static func isOlderVersion(_ a: String, _ b: String) -> Bool {
        func numbers(_ name: String) -> [[Int]] {
            name.split(separator: "_").map { part in part.split(separator: ".").map { Int($0) ?? 0 } }
        }
        let (a, b) = (numbers(a), numbers(b))
        for (left, right) in zip(a, b) where left != right { return left.lexicographicallyPrecedes(right) }
        return a.count < b.count
    }

    static func json(_ url: URL) -> [String: Any]? {
        guard var data = try? Data(contentsOf: url) else { return nil }
        if data.starts(with: [0xEF, 0xBB, 0xBF]) { data.removeFirst(3) }
        return try? JSONSerialization.jsonObject(with: data) as? [String: Any]
    }

    static func firefoxExtensions(_ profiles: URL) throws -> [Item] {
        var items: [Item] = []
        for profile in try visibleNames(in: profiles) {
            let list = profiles.appendingPathComponent(profile).appendingPathComponent("extensions.json")
            guard FileManager.default.fileExists(atPath: list.path) else { continue }
            guard let addons = json(list)?["addons"] as? [[String: Any]] else {
                throw ShellError(message: "Firefox: extensions.json can't be read")
            }
            let shown = profile.split(separator: ".").dropFirst().joined(separator: ".")
            for addon in addons where addon["type"] as? String == "extension" && addon["location"] as? String == "app-profile" {
                guard let id = addon["id"] as? String else { continue }
                let name = (addon["defaultLocale"] as? [String: Any])?["name"] as? String ?? id
                var item = Item(category: .browserExtension, key: "Firefox/\(profile)/\(id)", name: name, detail: id,
                                section: "Firefox · \(shown.isEmpty ? profile : shown)", browser: "Firefox", profile: profile)
                if let granted = addon["userPermissions"] as? [String: Any] {
                    item.access = Access(entries: (granted["permissions"] as? [Any] ?? []) + (granted["origins"] as? [Any] ?? []))
                }
                items.append(item)
            }
        }
        return items
    }

    static func safariExtensions(_ env: Environment) throws -> [Item] {
        guard env.runCommands else { return [] }
        var seen = Set<String>(), items: [Item] = []
        for point in ["com.apple.Safari.web-extension", "com.apple.Safari.extension", "com.apple.Safari.content-blocker"] {
            for plugin in parsePluginKit(try Shell.run("/usr/bin/pluginkit", ["-m", "-v", "-p", point]).output)
            where seen.insert(plugin.id).inserted {
                items.append(safariExtension(plugin.id, path: plugin.path))
            }
        }
        return items
    }

    static func safariExtension(_ id: String, path: String?) -> Item {
        let info = path.flatMap { NSDictionary(contentsOfFile: $0 + "/Contents/Info.plist") }
        let name = ["CFBundleDisplayName", "CFBundleName"].lazy.compactMap { info?[$0] as? String }.first { !$0.isEmpty }
        var item = Item(category: .browserExtension, key: "Safari/\(id)", name: name ?? id, detail: id, section: "Safari", browser: "Safari")
        // Only extensions built like those of other browsers have a manifest.
        item.access = path.flatMap { json(URL(fileURLWithPath: $0 + "/Contents/Resources/manifest.json")) }.map(Access.init(manifest:))
        return item
    }

    /// Lines look like `+    com.example.extension(1.2)`, then the UUID, the date and the path after tabs.
    /// The version is dropped so an update is not a change.
    static func parsePluginKit(_ output: String) -> [(id: String, path: String?)] {
        output.split(separator: "\n").compactMap { line in
            let fields = line.split(separator: "\t")
            let first = (fields.first ?? "").trimmingCharacters(in: CharacterSet(charactersIn: "+-!? "))
            guard let paren = first.firstIndex(of: "("), first.contains(".") else { return nil }
            return (String(first[..<paren]), fields.last.map(String.init).flatMap { $0.hasPrefix("/") ? $0 : nil })
        }
    }

    // MARK: Security settings

    static let settings: [(String, () throws -> String)] = [
        ("FileVault", { try state("/usr/bin/fdesetup", ["status"], on: ["FileVault is On"], off: ["FileVault is Off"]) }),
        ("Firewall", { try state("/usr/libexec/ApplicationFirewall/socketfilterfw", ["--getglobalstate"],
                                 on: ["State = 1", "State = 2"], off: ["State = 0"]) }),
        // "unknown" is a custom configuration: part of the protection has been switched off.
        ("System Integrity Protection", { try state("/usr/bin/csrutil", ["status"], on: ["status: enabled"],
                                                    off: ["status: disabled", "status: unknown"]) }),
        ("Gatekeeper", { try state("/usr/sbin/spctl", ["--status"], on: ["assessments enabled"], off: ["assessments disabled"]) }),
        ("Automatic macOS updates", { try update("AutomaticallyInstallMacOSUpdates") }),
        ("Security responses and system files", { try update("CriticalUpdateInstall") }),
        ("XProtect and Gatekeeper data updates", { try update("ConfigDataInstall") }),
        ("Remote Login (SSH)", { try port(22) }),
        ("Screen Sharing", { try port(5900) }),
        ("File Sharing", { try port(445) }),
    ]

    /// Output that says neither on nor off is a failed check, not a switched-off setting.
    static func state(_ tool: String, _ arguments: [String], on: [String], off: [String]) throws -> String {
        let output = try Shell.run(tool, arguments).output
        if on.contains(where: output.contains) { return "on" }
        if off.contains(where: output.contains) { return "off" }
        throw ShellError(message: "\(tool): \(output.prefix(80))")
    }

    private static func update(_ key: String) throws -> String {
        let result = try Shell.run("/usr/bin/defaults", ["read", "/Library/Preferences/com.apple.SoftwareUpdate", key])
        let value = result.output.trimmingCharacters(in: .whitespacesAndNewlines)
        return result.status != 0 ? "default" : (value == "1" ? "on" : value == "0" ? "off" : value)
    }

    private static func port(_ number: Int) throws -> String {
        try Shell.run("/usr/bin/nc", ["-z", "-G", "1", "127.0.0.1", String(number)], timeout: 5).status == 0 ? "open" : "closed"
    }
}

public enum SecuritySettings {
    /// Value each setting should have. "default" (key never written) is accepted for updates.
    public static let expected: [String: String] = [
        "FileVault": "on", "Firewall": "on", "System Integrity Protection": "on", "Gatekeeper": "on",
        "Automatic macOS updates": "on", "Security responses and system files": "on",
        "XProtect and Gatekeeper data updates": "on",
        "Remote Login (SSH)": "closed", "Screen Sharing": "closed", "File Sharing": "closed",
    ]

    public static func isAsExpected(_ item: Item) -> Bool {
        guard item.category == .setting, let wanted = expected[item.name] else { return true }
        return item.detail == wanted || item.detail == "default"
    }
}
