import XCTest
@testable import Wardflare

@MainActor
final class BugReportTests: XCTestCase {
    /// The names have to match the field ids in the form, or GitHub leaves the fields empty.
    func testTheFormIsFilledWithVersionsOnly() throws {
        let system = OperatingSystemVersion(majorVersion: 26, minorVersion: 7, patchVersion: 3)
        let url = try XCTUnwrap(AppModel.bugReport(version: "1.1.0", system: system))
        XCTAssertTrue(url.absoluteString.hasPrefix("https://github.com/0ld3r/Wardflare/issues/new?"))
        let fields = try XCTUnwrap(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems)
        XCTAssertEqual(fields.map(\.name), ["template", "version", "macos", "mac"])
        XCTAssertEqual(fields.prefix(3).map(\.value), ["bug.yml", "1.1.0", "26.7.3"])

        let form = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("../../.github/ISSUE_TEMPLATE/bug.yml")
        let text = try String(contentsOf: form, encoding: .utf8)
        // GitHub fills in text fields from the address but leaves a drop-down menu empty.
        for field in fields.dropFirst() { XCTAssertTrue(text.contains("- type: input\n    id: \(field.name)\n"), field.name) }
    }
}
