import SwiftUI
import WardflareCore

struct PillButtonStyle: ButtonStyle {
    var prominent = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.callout.weight(.medium))
            .padding(.horizontal, 12).padding(.vertical, 6)
            .foregroundStyle(prominent ? Color.accentColor : Color.primary)
            .background(Capsule().fill(prominent ? Color.accentColor.opacity(0.15) : Color.primary.opacity(0.07)))
            .opacity(configuration.isPressed ? 0.6 : 1)
            .contentShape(Capsule())
    }
}

struct SmallPillButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.caption.weight(.medium))
            .padding(.horizontal, 10).padding(.vertical, 4)
            .background(Capsule().fill(Color.primary.opacity(0.07)))
            .opacity(configuration.isPressed ? 0.6 : 1)
            .contentShape(Capsule())
    }
}

/// Drawn in SwiftUI so it looks the same in the app and in rendered screenshots.
struct SwitchStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack {
            configuration.label
            Spacer(minLength: 12)
            Capsule()
                .fill(configuration.isOn ? Color.green : Color.primary.opacity(0.15))
                .frame(width: 36, height: 22)
                .overlay(alignment: configuration.isOn ? .trailing : .leading) {
                    Circle().fill(.white).padding(2).shadow(color: .black.opacity(0.15), radius: 1, y: 1)
                }
                .animation(.easeOut(duration: 0.15), value: configuration.isOn)
                .onTapGesture { configuration.isOn.toggle() }
        }
    }
}

struct Choice<Value: Hashable>: View {
    let options: [(Value, String)]
    @Binding var selection: Value
    var body: some View {
        HStack(spacing: 2) {
            ForEach(options, id: \.0) { value, title in
                Button(title) { selection = value }
                    .buttonStyle(.plain)
                    .font(.callout.weight(.medium))
                    .padding(.horizontal, 10).padding(.vertical, 4)
                    .foregroundStyle(selection == value ? Color.accentColor : Color.secondary)
                    .background(Capsule().fill(selection == value ? Color.accentColor.opacity(0.18) : Color.clear))
                    .contentShape(Capsule())
            }
        }
        .padding(2)
        .background(Capsule().fill(Color.primary.opacity(0.06)))
    }
}

private struct DrawnAsPictureKey: EnvironmentKey { static let defaultValue = false }

extension EnvironmentValues {
    /// True in `--render`. ImageRenderer puts a warning sign in place of a Menu on macOS 27.
    var drawnAsPicture: Bool {
        get { self[DrawnAsPictureKey.self] }
        set { self[DrawnAsPictureKey.self] = newValue }
    }
}

/// For a choice with too many options to stand side by side.
struct PillMenu<Value: Hashable>: View {
    let options: [(Value, String)]
    @Binding var selection: Value
    @SwiftUI.Environment(\.drawnAsPicture) private var drawnAsPicture

    var body: some View {
        if drawnAsPicture {
            Button {} label: { label }.buttonStyle(SmallPillButtonStyle())
        } else {
            Menu {
                Picker("", selection: $selection) {
                    ForEach(options, id: \.0) { value, title in Text(title).tag(value) }
                }
                .pickerStyle(.inline).labelsHidden()
            } label: { label }
                .menuStyle(.button).buttonStyle(SmallPillButtonStyle()).menuIndicator(.hidden).fixedSize()
        }
    }

    private var label: some View {
        HStack(spacing: 5) {
            Text(options.first { $0.0 == selection }?.1 ?? "")
            Image(systemName: "chevron.up.chevron.down").font(.caption2)
        }
    }
}

struct Card<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        content
            .padding(.horizontal, 12).padding(.vertical, 9)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 10).fill(Color.primary.opacity(0.04)))
    }
}

struct SectionTitle: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View { Text(text).font(.caption.weight(.semibold)).foregroundStyle(.secondary) }
}

extension Change.Kind {
    var symbol: String {
        switch self {
        case .added: return "plus.circle.fill"
        case .removed: return "minus.circle.fill"
        case .changed: return "pencil.circle.fill"
        }
    }
    var color: Color {
        switch self {
        case .added: return .blue
        case .removed: return .gray
        case .changed: return .orange
        }
    }
}

extension Severity {
    var color: Color {
        switch self {
        case .high: return .red
        case .medium: return .orange
        case .low: return .gray
        }
    }
}

enum Format {
    static var locale: Locale = .current

    static func short(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = locale
        if Calendar.current.isDateInToday(date) {
            formatter.dateStyle = .none
            formatter.timeStyle = .short
            return formatter.string(from: date)
        }
        if Calendar.current.isDateInYesterday(date) { return L("Yesterday") }
        formatter.setLocalizedDateFormatFromTemplate("dMMM")
        return formatter.string(from: date)
    }

    static func full(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.setLocalizedDateFormatFromTemplate("dMMMHm")
        return formatter.string(from: date)
    }
}

/// Only names the app has given itself are translated. An extension may well be called "Privacy".
func displayName(_ item: Item) -> String { item.category == .setting || item.id == "profile|mdm" ? L(item.name) : item.name }

func displayDetail(_ item: Item) -> String {
    if item.category == .setting { return L(item.detail) }
    if item.id == "profile|mdm" {
        // "yes · mdm.example.com"
        let parts = item.detail.components(separatedBy: " · ")
        return ([L(parts[0])] + parts.dropFirst()).joined(separator: " · ")
    }
    if item.category == .systemExtension, item.detail.hasPrefix("Team ") { return L("Team %@", String(item.detail.dropFirst(5))) }
    return item.detail
}

func reviewCount(_ count: Int) -> String { count == 1 ? L("1 thing to review") : L("%d things to review", count) }
func displaySection(_ item: Item) -> String { item.section.isEmpty ? L(item.category.title) : item.section }

/// Every permission is written out and so is every site that covers more than one domain. Only ordinary sites are
/// cut short: an extension can list hundreds of them, and a long list must not hide what matters.
func accessText(_ access: Access) -> String {
    func isBroad(_ site: String) -> Bool {
        let host = site.hasPrefix("http://") ? site.dropFirst(7) : site[...]
        let domain = host.dropFirst(2).split(separator: ".")
        // `*.com`, and `*.co.uk` with a short name under a country.
        let wholeTopDomain = host.hasPrefix("*.") && (domain.count < 2 || domain.count == 2 && domain[0].count <= 3)
        return host == "*" || wholeTopDomain || host.contains("://")
    }
    let all = access.sites.contains("*") ? [L("All websites")] : []
    let broad = access.sites.filter { $0 != "*" && isBroad($0) }
    let ordinary = access.sites.filter { $0 != "*" && !isBroad($0) }
    return (all + broad + access.permissions + ordinary.prefix(8)).joined(separator: ", ")
        + (ordinary.count > 8 ? " " + L("and %d more", ordinary.count - 8) : "")
}

func signerText(_ signer: Signer?) -> (text: String, warning: Bool)? {
    switch signer {
    case .apple: return ("Apple", false)
    case .developer(let name, let team): return (team.isEmpty ? name : "\(name) · \(team)", false)
    case .adHoc: return (L("Signed locally, no developer identity"), true)
    case .unsigned: return (L("Not signed"), true)
    case .invalid: return (L("Signature is broken"), true)
    case .unreadable: return (L("Signature can't be checked"), true)
    case .unknown, nil: return nil
    }
}
