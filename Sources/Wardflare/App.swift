import AppKit
import ServiceManagement
import SwiftUI
import UserNotifications
import WardflareCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, UNUserNotificationCenterDelegate {
    static var shared: AppDelegate?
    let model = AppModel(demo: CommandLine.arguments.contains("--demo"))
    private var window: NSWindow?

    func applicationDidFinishLaunching(_ notification: Notification) {
        AppDelegate.shared = self
        let firstRun = model.snapshot == nil
        let smoke = CommandLine.arguments.contains("--smoke")
        if !smoke, Bundle.main.bundleIdentifier != nil {
            UNUserNotificationCenter.current().delegate = self
            model.requestNotificationPermission()
        }
        model.start()
        if smoke {
            // Start-up check for the build script: run one check, report, quit.
            DispatchQueue.main.asyncAfter(deadline: .now() + 6) {
                print("items=\(self.model.items.count) lastCheck=\(self.model.lastCheck != nil)")
                exit(self.model.lastCheck != nil ? 0 : 1)
            }
        } else if firstRun || model.demo {
            show(.startup)
        }
    }

    /// Without this macOS hides the banner whenever one of the app's own windows is in front.
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async
        -> UNNotificationPresentationOptions { [.banner, .list, .sound] }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        await MainActor.run { show(.history, reviewing: true) }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        show(.startup)
        return true
    }

    func show(_ tab: MainView.Tab, reviewing: Bool = false) {
        // A fresh view each time keeps the requested tab simple; the model holds all the state.
        let controller = NSHostingController(rootView: MainView(model: model, tab: tab, reviewing: reviewing))
        if window == nil {
            let created = NSWindow(contentViewController: controller)
            created.title = "Wardflare"
            created.styleMask = [.titled, .closable, .miniaturizable, .resizable]
            created.isReleasedWhenClosed = false
            created.setContentSize(NSSize(width: 540, height: 720))
            created.center()
            window = created
        } else {
            window?.contentViewController = controller
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }
}

struct MenuIcon: View {
    @ObservedObject var model: AppModel
    var body: some View {
        Image(nsImage: Mark.menuBarImage(alert: !model.notes.isEmpty))
            .accessibilityLabel(model.notes.isEmpty ? L("All clear") : reviewCount(model.notes.count))
    }
}

@main
struct WardflareApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    init() { CommandLineMode.runIfRequested() }

    var body: some Scene {
        MenuBarExtra {
            PopoverView(model: delegate.model, openWindow: { delegate.show($0) }, startReview: { delegate.show(.startup, reviewing: true) })
        } label: {
            MenuIcon(model: delegate.model)
        }
        .menuBarExtraStyle(.window)
    }
}

/// Ways to exercise the app without clicking through it.
///   --check                 run one check, print what changed, exit
///   --list                  print every startup item with its signer, exit
///   --login-item on|off|status   change or show "Open at login", exit
///   --remove <path>         move one startup item to the Trash, exit
///   --render <dir> [--lang fi]   draw every view with demo data into PNG files
///   --icon <file.png>       draw the app icon at 1024 px
@MainActor
enum CommandLineMode {
    static func value(after flag: String) -> String? {
        let arguments = CommandLine.arguments
        guard let index = arguments.firstIndex(of: flag), arguments.count > index + 1 else { return nil }
        return arguments[index + 1]
    }

    static func runIfRequested() {
        let arguments = CommandLine.arguments
        if arguments.contains("--check") {
            let result = Engine(store: Store()).check()
            if result.baselineCreated { print("Baseline saved: \(result.snapshot.items.count) items") }
            for change in result.changes {
                print("\(change.kind.rawValue)\t\(change.item.category.rawValue)\t\(change.item.name)\t\(change.item.detail)")
            }
            for failure in result.failures { print("failed\t\(failure.message)") }
            exit(0)
        }
        if arguments.contains("--list") {
            let model = AppModel()
            model.snapshot = Engine(store: model.store).check().snapshot
            for (title, items) in model.sections({ $0.category.group == .startup }) {
                for item in items {
                    let signer = signerText(item.signer)?.text ?? "-"
                    print([title, item.name, signer].joined(separator: "\t"))
                }
            }
            exit(0)
        }
        if let action = value(after: "--login-item") {
            do {
                if action == "on" { try SMAppService.mainApp.register() }
                if action == "off" { try SMAppService.mainApp.unregister() }
            } catch { print("failed: \(error.localizedDescription)") }
            let names: [SMAppService.Status: String] = [.enabled: "enabled", .notRegistered: "not registered",
                                                        .requiresApproval: "requires approval", .notFound: "not found"]
            print(names[SMAppService.mainApp.status] ?? "unknown")
            exit(0)
        }
        if let path = value(after: "--remove") {
            _ = Engine(store: Store()).check()
            guard let item = Store().loadSnapshot()?.items.values.first(where: { $0.path == path }) else {
                print("not a watched item")
                exit(1)
            }
            let error = Removal.remove(item)
            print(error.map { "\($0)" } ?? "moved to Trash")
            exit(error == nil ? 0 : 1)
        }
        if let directory = value(after: "--render") {
            let model = AppModel(demo: true)
            if let language = value(after: "--lang") {
                model.update { $0.language = language }
            }
            let folder = URL(fileURLWithPath: directory)
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            save(framed(PopoverView(model: model)), to: folder.appendingPathComponent("menu.png"))
            save(framed(MainView(model: model, reviewing: true, scrolls: false)), to: folder.appendingPathComponent("review.png"))
            save(hero(model), to: folder.appendingPathComponent("hero.png"))
            for tab in MainView.Tab.allCases {
                save(framed(MainView(model: model, tab: tab, scrolls: false)), to: folder.appendingPathComponent("\(tab.rawValue).png"))
            }
            exit(0)
        }
        if let file = value(after: "--icon") {
            save(AppIcon().frame(width: 1024, height: 1024), to: URL(fileURLWithPath: file), scale: 1)
            exit(0)
        }
    }

    static func framed<V: View>(_ view: V) -> some View {
        view
            .modifier(Panel())
            .padding(36)
            .background(LinearGradient(colors: [Color(red: 0.90, green: 0.93, blue: 0.97), Color(red: 0.84, green: 0.89, blue: 0.94)],
                                       startPoint: .top, endPoint: .bottom))
            .environment(\.colorScheme, .light)
    }

    /// The wide picture at the top of the README: the menu next to the window.
    static func hero(_ model: AppModel) -> some View {
        HStack(alignment: .top, spacing: 28) {
            PopoverView(model: model).modifier(Panel())
            MainView(model: model, scrolls: false).frame(height: 528, alignment: .top).modifier(Panel())
        }
            .padding(48)
            .background(LinearGradient(colors: [Color(red: 0.80, green: 0.92, blue: 1.0), Color(red: 0.47, green: 0.71, blue: 0.98)],
                                       startPoint: .topLeading, endPoint: .bottomTrailing))
            .environment(\.colorScheme, .light)
    }

    static func save<V: View>(_ view: V, to url: URL, scale: CGFloat = 2) {
        let renderer = ImageRenderer(content: view.environment(\.drawnAsPicture, true))
        renderer.scale = scale
        guard let image = renderer.nsImage, let tiff = image.tiffRepresentation,
              let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) else {
            print("could not render \(url.lastPathComponent)")
            return
        }
        try? png.write(to: url)
    }
}

private struct Panel: ViewModifier {
    func body(content: Content) -> some View {
        content
            .background(Color(nsColor: .windowBackgroundColor))
            .clipShape(RoundedRectangle(cornerRadius: 14))
            .compositingGroup()
            .shadow(color: .black.opacity(0.18), radius: 18, y: 8)
    }
}
