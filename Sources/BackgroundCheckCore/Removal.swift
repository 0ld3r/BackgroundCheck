import Foundation

public enum RemovalError: Error, Equatable {
    case notAllowed, symbolicLink, cancelled, finderNotAllowed, failed(String)
}

public enum Removal {
    /// Checks that an item may be moved to the Trash and returns its URL.
    /// The path comes from our own snapshot, but it is validated anyway: only a plain name directly
    /// inside one of the startup directories qualifies, and BackgroundCheck's own files do not.
    public static func validate(_ item: Item, environment: Environment = .live) -> Result<URL, RemovalError> {
        guard item.category.removable, let path = item.path else { return .failure(.notAllowed) }
        let url = URL(fileURLWithPath: path)
        let parent = url.deletingLastPathComponent()
        let allowed = (environment.launchDirectories + environment.namedDirectories)
            .filter { $0.1.removable }.map { $0.0.standardizedFileURL.path }
        guard allowed.contains(parent.path), url.standardizedFileURL.path == path,
              !url.lastPathComponent.hasPrefix("."), !url.lastPathComponent.contains("/"),
              // The directory itself must not be a link to somewhere else.
              parent.resolvingSymlinksInPath().path == parent.path,
              !isOwn(item) else { return .failure(.notAllowed) }
        return .success(url)
    }

    public static func isOwn(_ item: Item) -> Bool {
        item.name.lowercased().contains("io.github.0ld3r.backgroundcheck") || (item.label ?? "").lowercased().contains("io.github.0ld3r.backgroundcheck")
    }

    /// Moves a startup item to the Trash, where it can be put back.
    /// A user-level launch agent is stopped at once; a daemon keeps running until the next restart.
    /// In system directories Finder does the move and asks for the administrator password itself:
    /// BackgroundCheck never sees a password and never runs anything as root.
    public static func remove(_ item: Item, environment: Environment = .live) -> RemovalError? {
        let url: URL
        switch validate(item, environment: environment) {
        case .success(let valid): url = valid
        case .failure(let error): return error
        }
        func stillThere() -> Bool { (try? FileManager.default.attributesOfItem(atPath: url.path)) != nil }
        guard stillThere() else { return .failed("The item no longer exists") }
        // Two folders can hold an item with the same label. Only the one that is running is stopped.
        let running = item.label.flatMap { label in try? Shell.run("/bin/launchctl", ["print", "gui/\(getuid())/\(label)"]).output }
        // Stopped only after the file is gone: a cancelled password prompt must leave the item running.
        func stop() {
            guard item.category == .launchAgentUser || item.category == .launchAgentSystem,
                  let label = item.label, !label.isEmpty, isLoaded(from: url.path, running ?? "") else { return }
            _ = try? Shell.run("/bin/launchctl", ["bootout", "gui/\(getuid())/\(label)"])
        }
        let isLink = (try? url.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) ?? true

        // trashItem moves a link itself. Finder's alias would follow it and delete the target
        // with administrator rights, so links never take that path.
        if (try? FileManager.default.trashItem(at: url, resultingItemURL: nil)) != nil {
            if stillThere() { return .failed("The item is still in place") }
            stop()
            return nil
        }
        if isLink { return .symbolicLink }
        guard let result = try? Shell.run("/usr/bin/osascript", [
            "-e", "on run argv", "-e", "set f to POSIX file (item 1 of argv) as alias",
            "-e", "tell application \"Finder\" to delete f", "-e", "end run", "--", url.path,
        ], timeout: 600) else { return .failed("Finder could not be reached") }
        if result.status == 0 {
            if stillThere() { return .failed("The item is still in place") }
            stop()
            return nil
        }
        return finderError(result.output)
    }

    /// `launchctl print` names the file a job was loaded from on a line of its own.
    static func isLoaded(from path: String, _ output: String) -> Bool {
        output.split(separator: "\n").contains { $0.trimmingCharacters(in: .whitespaces) == "path = \(path)" }
    }

    static func finderError(_ output: String) -> RemovalError {
        if output.contains("(-128)") { return .cancelled }
        // The user has turned down the request to control Finder, now or earlier.
        if output.contains("(-1743)") { return .finderNotAllowed }
        return .failed(String(output.prefix(160)))
    }

    /// `open` commands, in order, that show an extension's page in the right browser profile, or nil
    /// when the item cannot be opened. Removing the folder from disk would leave the browser with a
    /// broken entry, so the removal itself happens in the browser.
    ///
    /// Two steps for Chromium: it ignores its own internal pages when they come from the command
    /// line, but opens them when macOS hands over the address, in the profile used last. So the
    /// first command brings up the profile and the second one opens the page.
    public static func openCommands(for item: Item) -> [[String]]? {
        guard item.category == .browserExtension, let name = item.browser else { return nil }
        if name == "Safari" { return [["-a", "Safari"]] }
        if name == "Firefox" { return [["-a", "Firefox"]] }
        guard let browser = Browser.chromium.first(where: { $0.name == name }), let profile = item.profile,
              item.detail.range(of: "^[a-p]{32}$", options: .regularExpression) != nil,
              profile.range(of: "^[A-Za-z0-9 ]+$", options: .regularExpression) != nil else { return nil }
        return [["-na", browser.app, "--args", "--profile-directory=\(profile)"],
                ["-a", browser.app, "\(browser.scheme)://extensions/?id=\(item.detail)"]]
    }
}
