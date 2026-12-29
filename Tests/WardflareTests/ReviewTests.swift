import AppKit
import WardflareCore
import SwiftUI
import XCTest
@testable import Wardflare

/// Clicks through the real view in a window outside the screen.
@MainActor
final class ReviewTests: XCTestCase {
    private var model: AppModel!
    private var window: NSWindow!

    override func setUp() async throws {
        model = AppModel(demo: true)
        model.snapshot = Snapshot()
        // Alike on purpose: the buttons are in the same place on every page.
        model.changes = (1...3).map { number in
            Change(date: Date(), kind: .added, item: Item(category: .cron, key: "\(number)", name: "Item \(number)"))
        }
        XCTAssertEqual(model.notes.count, 3)
        window = NSWindow(contentRect: NSRect(x: -5000, y: -5000, width: 540, height: 720), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentViewController = NSHostingController(rootView: MainView(model: model, reviewing: true))
        window.setContentSize(NSSize(width: 540, height: 720))
        window.orderBack(nil)
        wait(1)
    }

    override func tearDown() async throws { window.close() }

    private func wait(_ seconds: Double) { RunLoop.main.run(until: Date().addingTimeInterval(seconds)) }

    private func click(_ point: NSPoint, count: Int = 1) throws {
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            window.sendEvent(try XCTUnwrap(NSEvent.mouseEvent(
                with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: count, pressure: 1)))
            wait(0.03)
        }
    }

    /// Scans down the left edge until something is kept.
    private func findKeepButton() throws -> NSPoint {
        let height = try XCTUnwrap(window.contentView).bounds.height
        for y in stride(from: height - 150, to: 40, by: -8) {
            let point = NSPoint(x: 45, y: y)
            try click(point)
            if !model.preferences.kept.isEmpty { return point }
        }
        XCTFail("no Keep button found")
        return .zero
    }

    func testADoubleClickDecidesOnlyWhatWasSeen() throws {
        let keep = try findKeepButton()
        XCTAssertEqual(model.preferences.kept.count, 1)
        wait(1)
        try click(keep)
        wait(0.06)
        try click(keep, count: 2)
        wait(0.1)
        XCTAssertEqual(model.preferences.kept.count, 2, "the second click landed on the next item")
        wait(1)
        try click(keep)
        XCTAssertTrue(model.notes.isEmpty)
    }
}

@MainActor
final class LongAccessTests: XCTestCase {
    /// The window can't grow with the list, and text cut in the middle would hide names.
    func testALongListOfPermissionsScrollsAndLeavesRoomForTheButtons() {
        func height(_ count: Int) -> CGFloat {
            let model = AppModel(demo: true)
            model.snapshot = Snapshot()
            let item = Item(category: .browserExtension, key: "Chrome/Default/abc", name: "Tidy", detail: "abc")
            let gained = Access(permissions: (0..<count).map { "permission.number.\($0)" }, sites: [])
            model.changes = [Change(date: Date(), kind: .changed, item: item, gained: gained)]
            return NSHostingController(rootView: MainView(model: model, reviewing: true)).sizeThatFits(in: NSSize(width: 540, height: 720)).height
        }
        XCTAssertLessThanOrEqual(height(1), 720)
        XCTAssertLessThanOrEqual(height(300), 720)
    }
}

final class AccessTextTests: XCTestCase {
    func testAFloodOfSitesOrPermissionsHidesNothingThatMatters() {
        let names = (1...40).map { "a\($0)" }
        let text = accessText(Access(permissions: names + ["nativeMessaging"], sites: names.map { $0 + ".example" } + ["*"]))
        XCTAssertTrue(text.hasPrefix("All websites, "))
        XCTAssertTrue(text.contains("nativeMessaging"))
        XCTAssertFalse(text.contains("*"))
        XCTAssertTrue(text.hasSuffix("and 32 more"))

        let broad = accessText(Access(permissions: [], sites: names.map { $0 + ".example" } + ["http://*", "file://", "*.zone", "*.co.uk", "http://*.com"]))
        for site in ["http://*", "file://", "*.zone", "*.co.uk", "http://*.com"] { XCTAssertTrue(broad.contains(site), site) }
    }
}
