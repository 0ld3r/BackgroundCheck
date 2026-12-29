import XCTest
@testable import Wardflare

@MainActor
final class TrialRunTests: XCTestCase {
    /// Asking is enough to make macOS open the asking copy at the next login.
    func testATrialRunLeavesTheLoginItemAlone() {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        setenv("WARDFLARE_HOME", folder.path, 1)
        defer { unsetenv("WARDFLARE_HOME") }
        var asked = false
        let model = AppModel(loginItemEnabled: { asked = true; return true })
        XCTAssertFalse(asked)
        XCTAssertFalse(model.launchAtLogin)
    }

    func testDemoModeLeavesTheDataFolderAlone() {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        setenv("WARDFLARE_HOME", folder.path, 1)
        defer { unsetenv("WARDFLARE_HOME") }
        let model = AppModel(demo: true)
        model.update { $0.sound = false }
        XCTAssertFalse(FileManager.default.fileExists(atPath: folder.path))
    }
}
