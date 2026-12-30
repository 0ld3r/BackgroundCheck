import Foundation
import WardflareCore
import XCTest
@testable import Wardflare

final class TranslationTests: XCTestCase {
    private let resources = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Resources")

    private func table(_ language: String) throws -> [String: String] {
        let file = resources.appendingPathComponent("\(language).lproj/Localizable.strings")
        return try XCTUnwrap(NSDictionary(contentsOf: file) as? [String: String], "\(file.path) can't be read. Is a quote or a semicolon missing?")
    }

    /// The letters after each %, such as ["@", "d"].
    private func placeholders(_ text: String) -> [Character] {
        text.components(separatedBy: "%").dropFirst().map { $0.first ?? "%" }
    }

    /// A wrong placeholder can crash the app, and a changed key is never shown. A missing line is only
    /// mentioned, so that a new text in the app doesn't have to wait for every translator.
    func testTranslationsFitTheApp() throws {
        let languages = try FileManager.default.contentsOfDirectory(atPath: resources.path)
            .filter { $0.hasSuffix(".lproj") && $0 != "en.lproj" }.map { String($0.dropLast(6)) }
        XCTAssertTrue(languages.contains("fi"))
        let keys = Set(try table("fi").keys)
        for language in languages {
            let table = try table(language)
            for (key, text) in table {
                XCTAssertTrue(keys.contains(key), "\(language): the app has no text \"\(key)\"")
                XCTAssertEqual(placeholders(key), placeholders(text), "\(language): \(key)")
            }
            for key in keys.subtracting(table.keys).sorted() { print("::warning::\(language): not translated: \(key)") }
        }
    }

    func testLanguagesAreNamedInTheirOwnLanguage() {
        XCTAssertEqual(["fi", "de", "fr", "ja"].map(Language.name), ["Suomi", "Deutsch", "Français", "日本語"])
    }

    /// The Finnish file is the list the others are compared with, so it has to have every text in the code.
    func testEveryTextInTheCodeIsInTheList() throws {
        let keys = Set(try table("fi").keys)
        let sources = resources.deletingLastPathComponent().appendingPathComponent("Sources/Wardflare")
        let pattern = try NSRegularExpression(pattern: #"\bL\("([^"]+)""#)
        for file in try FileManager.default.contentsOfDirectory(at: sources, includingPropertiesForKeys: nil) where file.pathExtension == "swift" {
            let text = try String(contentsOf: file, encoding: .utf8)
            for match in pattern.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
                let key = String(text[Range(match.range(at: 1), in: text)!])
                XCTAssertTrue(keys.contains(key), "\(file.lastPathComponent): \(key)")
            }
        }
    }

    @MainActor
    func testOnlyTheAppsOwnNamesAreTranslated() throws {
        // The model applies the language of its own settings when it is made.
        let model = AppModel(demo: true)
        Language.apply("fi", from: try XCTUnwrap(Bundle(url: resources)))
        defer { Language.apply("system") }
        func described(_ item: Item) -> String { model.describe(Change(date: Date(), kind: .added, item: item)) }

        XCTAssertEqual(described(Item(category: .browserExtension, key: "p", name: "Privacy", section: "Firefox")), "Lisätty: Privacy (Firefox)")
        XCTAssertEqual(described(Item(category: .setting, key: "Firewall", name: "Firewall")), "Lisätty: Palomuuri (Turva-asetukset)")

        let managed = Item(category: .profile, key: "mdm", name: "Device management (MDM)", detail: "yes (user approved) · mdm.example.com")
        XCTAssertEqual(displayName(managed), "Laitehallinta (MDM)")
        XCTAssertEqual(displayDetail(managed), "Kyllä (käyttäjän hyväksymä) · mdm.example.com")
        XCTAssertEqual(displayDetail(Item(category: .systemExtension, key: "s", name: "s", detail: "Team T4M9ZC6PRA")), "Tiimi T4M9ZC6PRA")
        XCTAssertEqual(reviewCount(1), "1 tarkistettava")
    }
}
