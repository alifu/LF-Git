import Foundation

/// The server and project behind a remote URL, to match it with a saved account.
public struct RemoteAddress: Sendable, Equatable {
    /// Lower-case host, with a port only for an `http(s)` remote on an unusual one.
    public let host: String
    /// `owner/name`, or a longer group path on GitLab.
    public let path: String
    public let isSSH: Bool

    /// Understands `https://`, `ssh://` and `user@host:path`. Anything else (a local folder) is nil.
    public init?(_ url: String) {
        let web: Bool
        var host: String
        var path: String
        if let parts = URLComponents(string: url), let scheme = parts.scheme?.lowercased(),
           ["https", "http", "ssh"].contains(scheme) {
            guard let name = parts.host, !name.isEmpty else { return nil }
            web = scheme != "ssh"
            host = web ? name + (parts.port.map { ":\($0)" } ?? "") : name
            path = parts.path
        } else if !url.contains("://"), let colon = url.firstIndex(of: ":"), !url[..<colon].contains("/") {
            web = false
            host = String(url[..<colon].split(separator: "@").last ?? "")
            path = String(url[url.index(after: colon)...])
        } else {
            return nil
        }
        while path.hasPrefix("/") { path.removeFirst() }
        while path.hasSuffix("/") { path.removeLast() }
        if path.hasSuffix(".git") { path.removeLast(4) }
        let segments = path.split(separator: "/", omittingEmptySubsequences: false)
        guard !host.isEmpty, segments.count >= 2,
              segments.allSatisfy({ $0.wholeMatch(of: #/[A-Za-z0-9_.-]+/#) != nil && $0 != "." && $0 != ".." }) else { return nil }
        self.host = GitCredentials.canonicalHost(host)
        self.path = path
        isSSH = !web
    }

    /// The one account for exactly this server. No suffix matching: a lookalike host gets nothing.
    public func account(in accounts: [GitAccount]) -> GitAccount? {
        let matches = accounts.filter { account in
            let saved = GitCredentials.canonicalHost(account.host)
            // An ssh remote says nothing about the https port, so only the host name has to agree.
            return isSSH ? saved.split(separator: ":").first.map(String.init) == host : saved == host
        }
        // With several accounts on one server, the first saved one is used; different ports are ambiguous.
        return Set(matches.map { GitCredentials.canonicalHost($0.host) }).count == 1 ? matches.first : nil
    }
}
