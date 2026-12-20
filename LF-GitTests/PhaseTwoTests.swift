import Foundation
import LFKit
import LFTestSupport
import Testing
@testable import LF_Git

@Suite("Lock warning")
struct LockWarningTests {
    @Test("only staged files locked by others are named")
    func held() {
        let locks = [LFSLock(id: "1", path: "a.psd", owner: "me", isMine: true),
                     LFSLock(id: "2", path: "b.psd", owner: "bo", isMine: false),
                     LFSLock(id: "3", path: "c.psd", owner: "cy", isMine: false)]

        #expect(LockWarning.message(staged: ["a.psd", "b.psd"], locks: locks) == "• b.psd: locked by bo")
        #expect(LockWarning.message(staged: ["a.psd"], locks: locks) == nil)
    }

    @Test("a repository without LFS is not asked for locks")
    func unused() async throws {
        let fixture = try GitFixture()
        try fixture.commit("a.txt", "1\n")

        #expect(await LockWarning.check(GitLFS(directory: fixture.directory), staged: ["a.txt"]) == nil)
    }
}

private final class Calls: @unchecked Sendable {
    var urls: [String] = []
}

@MainActor
@Suite("Pull requests model")
struct PullRequestsModelTests {
    /// A repository whose origin is on a server, with a token in a throwaway credential store.
    private func setup(accountHost: String = "git.co", status: Int = 200, calls: Calls) async throws -> (GitFixture, PullRequestsModel) {
        let fixture = try GitFixture()
        try fixture.commit("a.txt", "1\n")
        try fixture.git.run(["remote", "add", "origin", "git@git.co:team/app.git"])
        let config = fixture.directory.appendingPathComponent(".git/test-gitconfig")
        let store = fixture.directory.appendingPathComponent(".git/test-store").path
        fixture.sandbox.write(".git/test-gitconfig", "[credential]\n\thelper = \"store --file=\(store)\"\n")
        let credentials = GitCredentials(configFile: config)
        let account = GitAccount(host: accountHost, username: "me")
        try credentials.save(account, password: "t0ken")
        let repository = try RepositoryModel.open(at: fixture.directory)
        await repository.refresh()
        let model = PullRequestsModel(repository: repository, accounts: [account], credentials: credentials) { request in
            await MainActor.run { calls.urls.append(request.url?.absoluteString ?? "") }
            let body = request.url?.path.hasSuffix("merge_requests") == true ? "[]" : #"{"default_branch": "main"}"#
            let headers = ["Retry-After": "600"]
            return (Data(body.utf8), HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: headers)!)
        }
        return (fixture, model)
    }

    @Test("an ssh remote uses the account of the same server")
    func load() async throws {
        let calls = Calls()
        let (fixture, model) = try await setup(calls: calls)
        defer { withExtendedLifetime(fixture) {} }

        await model.load()

        #expect(model.defaultBranch == "main")
        #expect(model.message == "No open merge requests.")
        #expect(calls.urls.allSatisfy { $0.hasPrefix("https://git.co/api/v4/") })
    }

    @Test("an account for another server is never used")
    func otherHost() async throws {
        let calls = Calls()
        let (fixture, model) = try await setup(accountHost: "evil.co", calls: calls)
        defer { withExtendedLifetime(fixture) {} }

        await model.load()

        #expect(model.targets.isEmpty)
        #expect(calls.urls.isEmpty)
    }

    @Test("after a rate limit the server is left alone")
    func rateLimit() async throws {
        let calls = Calls()
        let (fixture, model) = try await setup(status: 429, calls: calls)
        defer { withExtendedLifetime(fixture) {} }

        await model.load()
        await model.load()

        #expect(calls.urls.count == 1)
        #expect(model.blockedUntil != nil)
    }
}
