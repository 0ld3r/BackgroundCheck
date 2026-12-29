import XCTest
@testable import BackgroundCheck

@MainActor
final class TrialRunTests: XCTestCase {
    /// Asking is enough to make macOS open the asking copy at the next login.
    func testATrialRunLeavesTheLoginItemAlone() {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        setenv("BACKGROUNDCHECK_HOME", folder.path, 1)
        defer { unsetenv("BACKGROUNDCHECK_HOME") }
        var asked = false
        let model = AppModel(loginItemEnabled: { asked = true; return true })
        XCTAssertFalse(asked)
        XCTAssertFalse(model.launchAtLogin)
    }
}
