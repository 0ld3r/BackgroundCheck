import Foundation

/// English text is the key. A translation is one `Localizable.strings` file in `Resources/<code>.lproj`, and
/// adding the folder is enough: the app lists what it finds. A missing entry falls back to English.
enum Language {
    static let available = [("system", "System")] + Bundle.main.localizations.filter { $0 != "Base" }
        .map { ($0, name($0)) }.sorted { $0.1.localizedStandardCompare($1.1) == .orderedAscending }
    private(set) static var bundle = Bundle.main

    /// The language's name for itself, with a capital letter because it stands alone.
    static func name(_ code: String) -> String {
        let name = Locale(identifier: code).localizedString(forIdentifier: code) ?? code
        return name.prefix(1).uppercased() + name.dropFirst()
    }

    static func apply(_ code: String, from app: Bundle = .main) {
        Format.locale = code == "system" ? .current : Locale(identifier: code)
        if code != "system", let path = app.path(forResource: code, ofType: "lproj"),
           let chosen = Bundle(path: path) {
            bundle = chosen
        } else {
            bundle = .main
        }
    }
}

func L(_ key: String, _ arguments: CVarArg...) -> String {
    let format = Language.bundle.localizedString(forKey: key, value: key, table: nil)
    return arguments.isEmpty ? format : String(format: format, arguments: arguments)
}
