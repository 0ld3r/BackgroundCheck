import Sparkle
import XCTest
@testable import Wardflare

@MainActor
final class UpdaterTests: XCTestCase {
    func testAFailedCheckIsNotTheSameAsUpToDate() {
        func error(_ code: SUError) -> Error { NSError(domain: SUSparkleErrorDomain, code: Int(code.rawValue)) }
        XCTAssertEqual(Updater.answer(found: "1.3.0", error: nil), .available("1.3.0"))
        XCTAssertEqual(Updater.answer(found: nil, error: error(.noUpdateError)), .upToDate)
        XCTAssertEqual(Updater.answer(found: nil, error: error(.appcastError)), .failed)
        XCTAssertEqual(Updater.answer(found: nil, error: URLError(.notConnectedToInternet)), .failed)
    }

    func testOnlyTheCopyHomebrewInstalledIsLeftToHomebrew() throws {
        let files = FileManager.default
        let base = files.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? files.removeItem(at: base) }
        let app = base.appendingPathComponent("Applications/Wardflare.app"), other = base.appendingPathComponent("Downloads/Wardflare.app")
        let cask = base.appendingPathComponent("Caskroom/wardflare/1.2.0")
        for folder in [app, other, cask] { try files.createDirectory(at: folder, withIntermediateDirectories: true) }
        try files.createSymbolicLink(at: cask.appendingPathComponent("Wardflare.app"), withDestinationURL: app)
        XCTAssertTrue(Updater.isFromHomebrew(app, prefixes: ["/nowhere", base.path]))
        XCTAssertFalse(Updater.isFromHomebrew(other, prefixes: ["/nowhere", base.path]))
    }
}
