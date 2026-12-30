import AppKit
import SwiftUI
import XCTest
@testable import Wardflare

/// Opens the menu with a click in a window outside the screen and picks from it.
@MainActor
final class PillMenuTests: XCTestCase {
    private final class Chosen: ObservableObject { @Published var code = "de" }

    private struct Host: View {
        @ObservedObject var chosen: Chosen
        var body: some View {
            PillMenu(options: [("system", "System"), ("de", "Deutsch"), ("ja", "日本語")], selection: $chosen.code)
                .frame(width: 200, height: 100)
        }
    }

    private func wait(_ seconds: Double) { RunLoop.main.run(until: Date().addingTimeInterval(seconds)) }

    func testPickingFromTheMenu() throws {
        let chosen = Chosen()
        let window = NSWindow(contentRect: NSRect(x: -5000, y: -5000, width: 200, height: 100), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentViewController = NSHostingController(rootView: Host(chosen: chosen))
        window.orderBack(nil)
        defer { window.close() }
        wait(0.5)

        var ticked: [String] = []
        let opened = NotificationCenter.default.addObserver(forName: NSMenu.didBeginTrackingNotification, object: nil, queue: nil) { note in
            guard let menu = note.object as? NSMenu else { return }
            // An open menu holds up everything but timers in the common modes.
            RunLoop.main.add(Timer(timeInterval: 0.3, repeats: false) { _ in
                ticked = menu.items.filter { $0.state == .on }.map(\.title)
                menu.performActionForItem(at: menu.indexOfItem(withTitle: "日本語"))
                menu.cancelTracking()
            }, forMode: .common)
        }
        defer { NotificationCenter.default.removeObserver(opened) }

        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            window.sendEvent(try XCTUnwrap(NSEvent.mouseEvent(
                with: type, location: NSPoint(x: 100, y: 50), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)))
            wait(0.05)
        }
        wait(1)
        XCTAssertEqual(ticked, ["Deutsch"])
        XCTAssertEqual(chosen.code, "ja")
    }
}
