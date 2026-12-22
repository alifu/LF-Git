import Foundation

public struct PullRequest: Sendable, Equatable, Identifiable {
    public let number: Int
    public let title: String
    public let author: String
    public let branch: String
    /// The changes come from somebody else's copy of the project.
    public let isFork: Bool

    public var id: Int { number }
}

/// The two kinds of server: github.com, and any other host is taken to be a GitLab.
public enum PullRequestHost: Sendable, Equatable {
    case github
    case gitlab

    public init(host: String) {
        self = host == "github.com" ? .github : .gitlab
    }

    public var requestName: String { self == .github ? "pull request" : "merge request" }

    /// Where the server keeps the commits of request `number`.
    public func ref(_ number: Int) -> String {
        self == .github ? "refs/pull/\(number)/head" : "refs/merge-requests/\(number)/head"
    }
}

/// Pull (merge) requests of one project, over the server's REST API.
public struct PullRequestService: Sendable {
    public enum Problem: Error, Equatable, LocalizedError, Sendable {
        case rateLimited(until: Date?)
        case unauthorized
        case redirected
        case server(status: Int, message: String)
        case unexpectedResponse
        case certificate

        public var errorDescription: String? {
            switch self {
            case .rateLimited(let until):
                "The server's request limit is reached." + (until.map { " Try again after \($0.formatted(date: .omitted, time: .shortened))." } ?? "")
            case .unauthorized: "The server refused the token. It needs access to this project's pull requests."
            case .redirected: "The server answered with a redirect, which is not followed. Check the remote's address."
            case .server(let status, let message): "The server answered \(status)" + (message.isEmpty ? "." : ": \(message)")
            case .unexpectedResponse: "The server's answer was not understood."
            case .certificate:
                "The secure connection failed: the server's certificate is not trusted. For a private server you trust, "
                    + "turn on “Allow untrusted certificate” for it under Settings › Account."
            }
        }
    }

    public typealias Transport = @Sendable (URLRequest) async throws -> (Data, HTTPURLResponse)

    public static let pageSize = 50

    public let kind: PullRequestHost
    private let host: String
    private let path: String
    private let token: String
    private let transport: Transport

    /// - Parameter host: the host of the saved account, never the one a server or remote suggested.
    public init(host: String, path: String, token: String, transport: @escaping Transport = PullRequestService.send) {
        self.host = GitCredentials.canonicalHost(host)
        self.path = path
        self.token = token
        self.transport = transport
        kind = PullRequestHost(host: self.host)
    }

    /// Open requests, newest first (one page).
    public func list() async throws -> [PullRequest] {
        let query = kind == .github ? "?state=open&per_page=\(Self.pageSize)"
            : "?state=opened&per_page=\(Self.pageSize)"
        let items = try await json(collection + query)
        guard let items = items as? [[String: Any]] else { throw Problem.unexpectedResponse }
        return items.compactMap(request(from:))
    }

    public func defaultBranch() async throws -> String {
        guard let project = try await json(project) as? [String: Any], let branch = project["default_branch"] as? String else {
            throw Problem.unexpectedResponse
        }
        return ServerText.clean(branch)
    }

    /// Opens a request for a branch that is already pushed; returns its number.
    public func create(from branch: String, into base: String, title: String, body: String) async throws -> Int {
        let fields = kind == .github ? ["head": branch, "base": base, "title": title, "body": body]
            : ["source_branch": branch, "target_branch": base, "title": title, "description": body]
        let created = try await json(collection, post: fields)
        guard let number = (created as? [String: Any])?[numberKey] as? Int else { throw Problem.unexpectedResponse }
        return number
    }

    /// Built here from the account's host: a link the server sends is never opened.
    public func webURL(of number: Int) -> URL? {
        URL(string: "https://\(host)/\(path)/\(kind == .github ? "pull" : "-/merge_requests")/\(number)")
    }

    // MARK: - Requests

    private var numberKey: String { kind == .github ? "number" : "iid" }

    private var project: String {
        switch kind {
        case .github: "https://api.github.com/repos/\(path)"
        // GitLab takes the whole group path as one URL component.
        case .gitlab: "https://\(host)/api/v4/projects/\(path.replacingOccurrences(of: "/", with: "%2F"))"
        }
    }

    private var collection: String { project + (kind == .github ? "/pulls" : "/merge_requests") }

    private func request(from item: [String: Any]) -> PullRequest? {
        guard let number = item[numberKey] as? Int, number > 0, let title = item["title"] as? String else { return nil }
        let author: String?
        let branch: String?
        let isFork: Bool
        switch kind {
        case .github:
            author = (item["user"] as? [String: Any])?["login"] as? String
            let head = item["head"] as? [String: Any]
            branch = head?["ref"] as? String
            let source = (head?["repo"] as? [String: Any])?["full_name"] as? String
            let target = ((item["base"] as? [String: Any])?["repo"] as? [String: Any])?["full_name"] as? String
            // A deleted fork has no repository: treat it as a fork.
            isFork = source == nil || source != target
        case .gitlab:
            author = (item["author"] as? [String: Any])?["username"] as? String
            branch = item["source_branch"] as? String
            isFork = item["source_project_id"] as? Int != item["target_project_id"] as? Int
        }
        return PullRequest(number: number, title: ServerText.clean(title), author: ServerText.clean(author ?? ""),
                           branch: ServerText.clean(branch ?? ""), isFork: isFork)
    }

    private func json(_ address: String, post: [String: String]? = nil) async throws -> Any {
        guard let url = URL(string: address), url.scheme == "https" else { throw Problem.unexpectedResponse }
        var request = URLRequest(url: url, timeoutInterval: 30)
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("LF-Git", forHTTPHeaderField: "User-Agent")
        if let post {
            request.httpMethod = "POST"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONSerialization.data(withJSONObject: post)
        }
        let (data, response): (Data, HTTPURLResponse)
        do {
            (data, response) = try await transport(request)
        } catch let error as URLError where Self.certificateFailures.contains(error.code) {
            throw Problem.certificate
        }
        try Self.check(response, data: data)
        guard let value = try? JSONSerialization.jsonObject(with: data) else { throw Problem.unexpectedResponse }
        return value
    }

    static func check(_ response: HTTPURLResponse, data: Data) throws(Problem) {
        let status = response.statusCode
        if (200..<300).contains(status) { return }
        if (300..<400).contains(status) { throw .redirected }
        func header(_ name: String) -> String? { response.value(forHTTPHeaderField: name) }
        let exhausted = header("X-RateLimit-Remaining") == "0" || header("RateLimit-Remaining") == "0"
        if status == 429 || (status == 403 && (exhausted || header("Retry-After") != nil)) {
            let after = header("Retry-After").flatMap(TimeInterval.init).map { Date(timeIntervalSinceNow: $0) }
            let reset = (header("X-RateLimit-Reset") ?? header("RateLimit-Reset")).flatMap(TimeInterval.init)
                .map { Date(timeIntervalSince1970: $0) }
            throw .rateLimited(until: after ?? reset)
        }
        if status == 401 || status == 403 { throw .unauthorized }
        let message = ((try? JSONSerialization.jsonObject(with: data)) as? [String: Any])?["message"]
        throw .server(status: status, message: ServerText.clean(message.map { "\($0)" } ?? ""))
    }

    // MARK: - Network

    /// No cookies, no cache, and no redirects: the token must not travel anywhere but the address asked for.
    public static func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        try await send(request, trustedHost: nil)
    }

    /// The transport for an account: when it allows an untrusted certificate, that one host skips the check.
    public static func transport(for account: GitAccount) -> Transport {
        let trusted = account.allowsUntrustedCertificate ? account.host : nil
        return { try await send($0, trustedHost: trusted) }
    }

    private static let certificateFailures: Set<URLError.Code> = [
        .secureConnectionFailed, .serverCertificateUntrusted, .serverCertificateHasUnknownRoot,
        .serverCertificateHasBadDate, .serverCertificateNotYetValid,
    ]

    private static func send(_ request: URLRequest, trustedHost: String?) async throws -> (Data, HTTPURLResponse) {
        let session = URLSession(configuration: .ephemeral, delegate: RedirectRefusal(trustedHost: trustedHost), delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw Problem.unexpectedResponse }
        return (data, http)
    }
}

/// Whether a certificate that fails the system's check may be accepted for a server.
public enum CertificateTrust {
    /// Only the account's own host, never a host a redirect or a lookalike name leads to. The port is not part of the name.
    public static func allows(challengeHost: String, trustedHost: String?) -> Bool {
        guard let trustedHost else { return false }
        let trusted = trustedHost.split(separator: ":").first.map(String.init) ?? trustedHost
        return challengeHost.lowercased() == trusted.lowercased()
    }
}

public final class RedirectRefusal: NSObject, URLSessionTaskDelegate, Sendable {
    private let trustedHost: String?

    /// - Parameter trustedHost: a server whose certificate is accepted even when the system does not trust it.
    public init(trustedHost: String? = nil) {
        self.trustedHost = trustedHost
    }

    public func urlSession(_ session: URLSession, didReceive challenge: URLAuthenticationChallenge,
                           completionHandler: @escaping @Sendable (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
        let space = challenge.protectionSpace
        guard space.authenticationMethod == NSURLAuthenticationMethodServerTrust, let trust = space.serverTrust,
              CertificateTrust.allows(challengeHost: space.host, trustedHost: trustedHost) else {
            completionHandler(.performDefaultHandling, nil)
            return
        }
        completionHandler(.useCredential, URLCredential(trust: trust))
    }

    public func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                           newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

extension GitClient {
    /// Fetches request `number` into the local branch `pr/<number>` and switches to it. The server's branch
    /// name is never used, and an existing `pr/<number>` only moves forward.
    public func checkoutPullRequest(_ number: Int, on kind: PullRequestHost, remote: String,
                                    allowUntrustedCertificate: Bool = false,
                                    timeout: TimeInterval? = defaultRemoteTimeout,
                                    cancellation: GitCancellation? = nil) throws {
        try requireName(remote, what: "remote name")
        // Only for this fetch: the setting is never written to the repository's or the user's configuration.
        let tls = allowUntrustedCertificate ? ["-c", "http.sslVerify=false"] : []
        guard number > 0 else { throw GitClientError.unsupported("\(number) is not a \(kind.requestName) number.") }
        let branch = "pr/\(number)"
        let current = try git.run(["symbolic-ref", "-q", "--short", "HEAD"], allowedStatuses: [0, 1]).text
        if current == branch {
            try git.run(tls + ["fetch", "-q", remote, kind.ref(number)], timeout: timeout, cancellation: cancellation)
            try git.run(["merge", "-q", "--ff-only", "FETCH_HEAD"])
        } else {
            try git.run(tls + ["fetch", "-q", remote, "\(kind.ref(number)):refs/heads/\(branch)"],
                        timeout: timeout, cancellation: cancellation)
            try git.run(["switch", "-q", branch])
        }
    }
}
