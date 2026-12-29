import Foundation

/// What a browser extension may use: named permissions and the sites whose pages it can read and change.
public struct Access: Codable, Hashable, Sendable {
    public var permissions: [String]
    /// `*` for every site, `*.example.com` for a domain and everything under it. `http://` in front means that
    /// only unencrypted pages can be read, and any other scheme is written out, such as `file://`.
    public var sites: [String]

    public init(permissions: [String], sites: [String]) {
        self.permissions = Set(permissions).sorted()
        let all = Set(sites)
        // Older manifests list http and https separately. Together they are the whole site.
        self.sites = all.filter { !($0.hasPrefix(Access.http) && all.contains(String($0.dropFirst(Access.http.count)))) }.sorted()
    }

    /// Browsers take sites from the list of permissions too, and older manifests have no other place for them.
    init(entries: [Any], sites: [String] = []) {
        // A permission with settings of its own is a dictionary with the name as the key.
        let names = entries.flatMap { entry in (entry as? String).map { [$0] } ?? (entry as? [String: Any]).map { Array($0.keys) } ?? [] }
        func isSite(_ name: String) -> Bool { name == "<all_urls>" || name.contains("://") }
        self.init(permissions: names.filter { !isSite($0) }.map(clean), sites: (names.filter(isSite) + sites).compactMap(Access.site))
    }

    init(manifest: [String: Any]) {
        let scripts = manifest["content_scripts"] as? [[String: Any]] ?? []
        // Taking over the search engine, the home page or the new tab page needs no permission of its own.
        let takeovers = ["chrome_settings_overrides", "chrome_url_overrides", "devtools_page"].filter { manifest[$0] != nil }
        self.init(entries: (manifest["permissions"] as? [Any] ?? []) + takeovers,
                  sites: (manifest["host_permissions"] as? [Any] ?? []).compactMap { $0 as? String }
                    + scripts.flatMap { ($0["matches"] as? [Any] ?? []).compactMap { $0 as? String } })
    }

    private static let http = "http://"

    /// The site in a pattern such as `https://*.example.com/mail/*`. The path and the port are left out: they change
    /// in ordinary updates and say little about what can be read.
    private static func site(_ pattern: String) -> String? {
        if pattern == "<all_urls>" { return "*" }
        guard let separator = pattern.range(of: "://") else { return nil }
        let scheme = pattern[..<separator.lowerBound].lowercased()
        var host = pattern[separator.upperBound...].prefix { $0 != "/" }.lowercased()
        if let colon = host.lastIndex(of: ":"), host[colon...].dropFirst().allSatisfy({ $0.isNumber || $0 == "*" }) {
            host = String(host[..<colon])
        }
        switch scheme {
        case "*", "https", "wss": return host.isEmpty ? nil : clean(host)
        case "http", "ws": return host.isEmpty ? nil : clean(http + host)
        default: return clean(scheme + "://" + host)
        }
    }

    /// What is here and was not in `old`, or nil when nothing is.
    func beyond(_ old: Access) -> Access? {
        let known = Set(old.sites)
        func covered(_ site: String) -> Bool {
            if known.contains(site) { return true }
            let plain = site.hasPrefix(Access.http)
            let host = plain ? site.dropFirst(Access.http.count) : site[...]
            // Access to web pages says nothing about files or the browser's own pages.
            if host.contains("://") { return false }
            func has(_ pattern: String) -> Bool { known.contains(pattern) || plain && known.contains(Access.http + pattern) }
            if has("*") || has(String(host)) { return true }
            var name = host.hasPrefix("*.") ? host.dropFirst(2) : host
            while true {
                if has("*." + name) { return true }
                guard let dot = name.firstIndex(of: ".") else { return false }
                name = name[name.index(after: dot)...]
            }
        }
        let gained = Access(permissions: permissions.filter { !old.permissions.contains($0) }, sites: sites.filter { !covered($0) })
        return gained.permissions.isEmpty && gained.sites.isEmpty ? nil : gained
    }

    /// Leaves out what `current` no longer includes.
    func stillIn(_ current: Access) -> Access {
        let gone = beyond(current)
        return Access(permissions: permissions.filter { !(gone?.permissions.contains($0) ?? false) },
                      sites: sites.filter { !(gone?.sites.contains($0) ?? false) })
    }

    func adding(_ other: Access) -> Access {
        Access(permissions: permissions + other.permissions, sites: sites + other.sites)
    }
}
