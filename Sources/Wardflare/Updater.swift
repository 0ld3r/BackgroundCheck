import Foundation
import Sparkle

/// Looks for a new version and installs it when the user asks. When to look is decided by the app, so there is
/// one setting for it and nothing is downloaded before the user has said yes.
@MainActor
final class Updater: NSObject, SPUUpdaterDelegate {
    enum Answer: Equatable { case available(String), upToDate, failed }

    private var updater: SPUUpdater?
    private var found: String?
    private var answer: ((Answer) -> Void)?

    override init() {
        super.init()
        let driver = SPUStandardUserDriver(hostBundle: .main, delegate: nil)
        let updater = SPUUpdater(hostBundle: .main, applicationBundle: .main, userDriver: driver, delegate: self)
        do {
            try updater.start()
            self.updater = updater
        } catch {
            NSLog("Updates are not available: %@", error.localizedDescription)
        }
    }

    func look(_ answer: @escaping (Answer) -> Void) {
        guard let updater else { return answer(.failed) }
        found = nil
        self.answer = answer
        updater.checkForUpdateInformation()
    }

    /// Shows what is new and installs it if the user accepts. Finds a version the user has skipped, too, which
    /// `look` leaves out, and says so when there is nothing newer.
    func show() { updater?.checkForUpdates() }

    func updater(_ updater: SPUUpdater, didFindValidUpdate item: SUAppcastItem) { found = item.displayVersionString }

    func updater(_ updater: SPUUpdater, didFinishUpdateCycleFor check: SPUUpdateCheck, error: Error?) {
        guard check == .updateInformation else { return }
        answer?(Self.answer(found: found, error: error))
        answer = nil
    }

    /// Having nothing newer is reported as an error too.
    static func answer(found: String?, error: Error?) -> Answer {
        if let found { return .available(found) }
        guard let error = error as NSError? else { return .upToDate }
        return error.domain == SUSparkleErrorDomain && error.code == Int(SUError.noUpdateError.rawValue) ? .upToDate : .failed
    }

    /// Homebrew keeps a link to each app it has installed. Replacing such an app would leave Homebrew with the
    /// wrong idea of its version, so those are updated with Homebrew.
    static func isFromHomebrew(_ app: URL, prefixes: [String] = ["/opt/homebrew", "/usr/local"]) -> Bool {
        prefixes.contains { prefix in
            let cask = URL(fileURLWithPath: prefix + "/Caskroom/wardflare")
            let versions = (try? FileManager.default.contentsOfDirectory(at: cask, includingPropertiesForKeys: nil)) ?? []
            return versions.contains { version in
                let link = version.appendingPathComponent("Wardflare.app")
                return link.resolvingSymlinksInPath().path == app.resolvingSymlinksInPath().path
            }
        }
    }
}
