import Foundation
import Security

/// Who signed the program a startup item runs.
public enum Signer: Codable, Hashable, Sendable {
    case apple
    case developer(name: String, team: String)
    case adHoc
    case unsigned
    case invalid
    /// The file is missing.
    case unknown
    /// The file is there but its signature can't be read.
    case unreadable

    /// A renamed company with the same team is still the same signer.
    func isSame(as other: Signer) -> Bool {
        if case .developer(_, let a) = self, case .developer(_, let b) = other { return a == b }
        return self == other
    }
}

public enum Signature {
    /// Reads the signature of the file at `path` and checks that it is intact. Resources inside
    /// large bundles are not re-hashed, which keeps this fast enough to run for a whole list.
    public static func signer(ofFileAt path: String) -> Signer {
        var status = stat()
        guard stat(path, &status) == 0 else { return errno == ENOENT || errno == ENOTDIR ? .unknown : .unreadable }
        var code: SecStaticCode?
        guard SecStaticCodeCreateWithPath(URL(fileURLWithPath: path) as CFURL, [], &code) == errSecSuccess,
              let code else { return .unreadable }
        var information: CFDictionary?
        guard SecCodeCopySigningInformation(code, SecCSFlags(rawValue: kSecCSSigningInformation), &information) == errSecSuccess,
              let info = information as? [String: Any] else { return .unreadable }
        guard info[kSecCodeInfoIdentifier as String] != nil else { return .unsigned }
        let valid = SecStaticCodeCheckValidityWithErrors(
            code, SecCSFlags(rawValue: kSecCSDoNotValidateResources), nil, nil)
        guard valid == errSecSuccess else { return .invalid }
        // The certificate names Apple uses for its own software vary, so ask for the trust anchor instead.
        var apple: SecRequirement?
        if SecRequirementCreateWithString("anchor apple" as CFString, [], &apple) == errSecSuccess,
           SecStaticCodeCheckValidityWithErrors(code, SecCSFlags(rawValue: kSecCSDoNotValidateResources), apple, nil) == errSecSuccess {
            return .apple
        }
        let flags = (info[kSecCodeInfoFlags as String] as? NSNumber)?.uint32Value ?? 0
        if flags & 0x0002 != 0 { return .adHoc }
        let certificates = info[kSecCodeInfoCertificates as String] as? [SecCertificate] ?? []
        guard let leaf = certificates.first else { return .adHoc }
        var name = (SecCertificateCopySubjectSummary(leaf) as String?) ?? ""
        let team = info[kSecCodeInfoTeamIdentifier as String] as? String ?? ""
        for prefix in ["Developer ID Application: ", "Apple Development: ", "Apple Distribution: "] where name.hasPrefix(prefix) {
            name.removeFirst(prefix.count)
        }
        // Apple signs what the App Store sells. The certificate doesn't name the developer, only the team does.
        if name == "Apple Mac OS Application Signing" { name = "App Store" }
        if !team.isEmpty, name.hasSuffix(" (\(team))") { name.removeLast(team.count + 3) }
        return .developer(name: clean(name), team: team)
    }
}
