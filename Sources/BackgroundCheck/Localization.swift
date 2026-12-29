import Foundation

/// English text is the key. A translation is one `Localizable.strings` file in `Resources/<code>.lproj`;
/// a missing entry falls back to English.
enum Language {
    static let available = [("system", "System"), ("en", "English"), ("fi", "Suomi")]
    private(set) static var bundle = Bundle.main

    static func apply(_ code: String) {
        Format.locale = code == "system" ? .current : Locale(identifier: code)
        if code != "system", let path = Bundle.main.path(forResource: code, ofType: "lproj"),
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
