import Foundation
import LFKit
import LFTestSupport
import Testing

private final class Recorder: @unchecked Sendable {
    var requests: [URLRequest] = []
}

private func service(host: String = "github.com", path: String = "me/app", status: Int = 200, headers: [String: String] = [:],
                     body: String = "[]", recorder: Recorder = Recorder()) -> PullRequestService {
    PullRequestService(host: host, path: path, token: "secret-token") { request in
        recorder.requests.append(request)
        let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: headers)!
        return (Data(body.utf8), response)
    }
}

@Suite("Remote addresses and accounts")
struct RemoteAddressTests {
    @Test("https, ssh and scp forms name the same project")
    func forms() {
        for url in ["https://github.com/me/app.git", "ssh://git@github.com/me/app", "git@github.com:me/app.git",
                    "https://user@GitHub.com:443/me/app/"] {
            let address = RemoteAddress(url)
            #expect(address?.host == "github.com", "\(url)")
            #expect(address?.path == "me/app", "\(url)")
        }
        #expect(RemoteAddress("https://git.co:8443/g/sub/app")?.path == "g/sub/app")
        for url in ["/Users/me/app.git", "file:///tmp/a/b", "https://github.com/onlyowner", "https://h.co/a/../b", "ext::sh -c x"] {
            #expect(RemoteAddress(url) == nil, "\(url)")
        }
    }

    @Test("only the exact host gets the account")
    func lookalikes() {
        let accounts = [GitAccount(host: "github.com", username: "me")]
        for url in ["https://github.com.evil.io/me/app", "https://evil-github.com/me/app", "git@api.github.com:me/app",
                    "https://github.com:8443/me/app", "https://github.com@evil.io/me/app"] {
            #expect(RemoteAddress(url)?.account(in: accounts) == nil, "\(url)")
        }
        #expect(RemoteAddress("git@github.com:me/app")?.account(in: accounts) == accounts[0])
    }
}

@Suite("Pull requests")
struct PullRequestTests {
    @Test("a GitHub list is read, cleaned, and asked only of the API host")
    func github() async throws {
        let recorder = Recorder()
        let body = """
        [{"number": 7, "title": "Fix\\u202e\\nbug", "user": {"login": "ann"},
          "head": {"ref": "fix", "repo": {"full_name": "ann/app"}}, "base": {"repo": {"full_name": "me/app"}}}]
        """

        let list = try await service(body: body, recorder: recorder).list()

        #expect(list.map(\.title) == ["Fixbug"])
        #expect(list.first?.isFork == true)
        #expect(recorder.requests.first?.url?.absoluteString == "https://api.github.com/repos/me/app/pulls?state=open&per_page=50")
        #expect(recorder.requests.first?.value(forHTTPHeaderField: "Authorization") == "Bearer secret-token")
    }

    @Test("GitLab uses the account's own host and the encoded group path")
    func gitlab() async throws {
        let recorder = Recorder()
        let body = #"[{"iid": 3, "title": "T", "author": {"username": "bo"}, "source_branch": "b", "source_project_id": 1, "target_project_id": 1}]"#
        let api = service(host: "git.co", path: "g/sub/app", body: body, recorder: recorder)

        #expect(try await api.list().first?.isFork == false)

        #expect(recorder.requests.first?.url?.absoluteString.hasPrefix("https://git.co/api/v4/projects/g%2Fsub%2Fapp/merge_requests?") == true)
        #expect(api.webURL(of: 3)?.absoluteString == "https://git.co/g/sub/app/-/merge_requests/3")
    }

    @Test("creating posts the fields as JSON and returns the number")
    func create() async throws {
        let recorder = Recorder()

        let number = try await service(status: 201, body: #"{"number": 9}"#, recorder: recorder)
            .create(from: "topic", into: "main", title: "A \"title\"", body: "")

        #expect(number == 9)
        let sent = try JSONSerialization.jsonObject(with: recorder.requests[0].httpBody!) as? [String: String]
        #expect(sent == ["head": "topic", "base": "main", "title": "A \"title\"", "body": ""])
    }

    @Test("rate limits, refused tokens and redirects are told apart")
    func failures() async {
        await #expect(throws: PullRequestService.Problem.rateLimited(until: Date(timeIntervalSince1970: 100))) {
            try await service(status: 403, headers: ["X-RateLimit-Remaining": "0", "X-RateLimit-Reset": "100"]).list()
        }
        await #expect(throws: PullRequestService.Problem.unauthorized) { try await service(status: 401).list() }
        await #expect(throws: PullRequestService.Problem.redirected) {
            try await service(status: 302, headers: ["Location": "https://evil.io/"]).list()
        }
    }

    @Test("the network layer follows no redirect")
    func redirect() async {
        let task = URLSession.shared.dataTask(with: URL(string: "https://example.invalid")!)
        let response = HTTPURLResponse(url: URL(string: "https://a.invalid")!, statusCode: 302, httpVersion: nil, headerFields: nil)!
        let followed = await withCheckedContinuation { continuation in
            RedirectRefusal().urlSession(.shared, task: task, willPerformHTTPRedirection: response,
                                         newRequest: URLRequest(url: URL(string: "https://b.invalid")!)) {
                continuation.resume(returning: $0)
            }
        }
        #expect(followed == nil)
    }

    @Test("checking out a request creates pr/N and only ever moves it forward")
    func checkout() throws {
        let fixture = try GitFixture()
        try fixture.commit("a.txt", "1\n")
        let bare = try fixture.addOrigin()
        let client = GitClient(directory: fixture.directory)
        try client.createBranch("work")
        try fixture.commit("b.txt", "2\n", message: "proposed")
        try fixture.git.run(["push", "-q", "origin", "work:refs/pull/7/head"])
        try client.switchBranch("main")
        try fixture.git.run(["branch", "-q", "-D", "work"])

        try client.checkoutPullRequest(7, on: .github, remote: "origin")
        #expect(try client.log().first?.subject == "proposed")
        // Again while on the branch.
        try client.checkoutPullRequest(7, on: .github, remote: "origin")

        try fixture.commit("c.txt", "3\n", message: "local")
        try client.switchBranch("main")
        try Git(directory: bare).run(["update-ref", "refs/pull/7/head", "refs/heads/main"])
        #expect(throws: GitError.self) { try client.checkoutPullRequest(7, on: .github, remote: "origin") }
        #expect(throws: GitClientError.self) { try client.checkoutPullRequest(0, on: .github, remote: "origin") }
    }

    @Test("a stored token is read back through git's credential helper")
    func token() throws {
        let sandbox = Sandbox()
        defer { withExtendedLifetime(sandbox) {} }
        let config = sandbox.root.appendingPathComponent("gitconfig")
        let store = sandbox.root.appendingPathComponent("store").path
        sandbox.write("gitconfig", "[credential]\n\thelper = \"store --file=\(store)\"\n")
        let credentials = GitCredentials(configFile: config)
        let account = GitAccount(host: "git.co", username: "me")

        #expect(try credentials.password(for: account) == nil)
        try credentials.save(account, password: "t0ken")
        #expect(try credentials.password(for: account) == "t0ken")
    }
}

@Suite("Servers with a certificate the system does not trust")
struct UntrustedCertificateTests {
    @Test("an account saved before the option existed still loads, with the check on")
    func oldAccounts() throws {
        let old = Data(#"{"host":"git.corp","username":"ada"}"#.utf8)
        let account = try JSONDecoder().decode(GitAccount.self, from: old)
        #expect(!account.allowsUntrustedCertificate)
        var relaxed = account
        relaxed.allowsUntrustedCertificate = true
        let again = try JSONDecoder().decode(GitAccount.self, from: JSONEncoder().encode(relaxed))
        #expect(again.allowsUntrustedCertificate)
    }

    @Test("only the account's own host is trusted, whatever the case or port")
    func onlyThatHost() {
        #expect(CertificateTrust.allows(challengeHost: "Git.Corp", trustedHost: "git.corp:8443"))
        #expect(CertificateTrust.allows(challengeHost: "git.corp", trustedHost: "git.corp"))
        #expect(!CertificateTrust.allows(challengeHost: "evil.io", trustedHost: "git.corp"))
        #expect(!CertificateTrust.allows(challengeHost: "git.corp.evil.io", trustedHost: "git.corp"))
        #expect(!CertificateTrust.allows(challengeHost: "git.corp", trustedHost: nil))
    }

    @Test("a failed secure connection tells where to allow the certificate")
    func hint() async {
        for code in [URLError.secureConnectionFailed, .serverCertificateUntrusted, .serverCertificateHasUnknownRoot] {
            let failing = PullRequestService(host: "git.corp", path: "g/app", token: "t") { _ in throw URLError(code) }
            do {
                _ = try await failing.list()
                Issue.record("expected a failure")
            } catch {
                #expect(error as? PullRequestService.Problem == .certificate)
                #expect(error.localizedDescription.contains("Settings"))
            }
        }
    }

    @Test("other network errors are not mistaken for a certificate problem")
    func otherErrors() async {
        let offline = PullRequestService(host: "git.corp", path: "g/app", token: "t") { _ in throw URLError(.notConnectedToInternet) }
        await #expect(throws: URLError.self) { try await offline.list() }
    }

    @Test("a checkout can skip the certificate check for its fetch")
    func checkout() throws {
        let fixture = try GitFixture()
        try fixture.commit("a.txt", "1\n")
        _ = try fixture.addOrigin()
        let client = GitClient(directory: fixture.directory)
        try client.createBranch("work")
        try fixture.commit("b.txt", "2\n", message: "proposed")
        try fixture.git.run(["push", "-q", "origin", "work:refs/pull/7/head"])
        try client.switchBranch("main")

        try client.checkoutPullRequest(7, on: .github, remote: "origin", allowUntrustedCertificate: true)
        #expect(try client.log().first?.subject == "proposed")
    }
}
