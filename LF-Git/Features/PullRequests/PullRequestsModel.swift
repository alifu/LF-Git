import Foundation
import LFKit
import Observation

/// The open pull (merge) requests of one remote, and what can be done with them.
@Observable
final class PullRequestsModel {
    /// A remote that has a saved account for its server.
    struct Target: Equatable, Identifiable {
        let remote: String
        let path: String
        let account: GitAccount

        var id: String { remote }
        var kind: PullRequestHost { PullRequestHost(host: account.host) }
    }

    private(set) var targets: [Target] = []
    var selectedRemote = ""
    private(set) var requests: [PullRequest] = []
    private(set) var defaultBranch = ""
    private(set) var message: String?
    private(set) var isLoading = false
    /// The server asked to be left alone until then.
    private(set) var blockedUntil: Date?

    @ObservationIgnored private let repository: RepositoryModel
    @ObservationIgnored private let accounts: [GitAccount]
    @ObservationIgnored private let credentials: GitCredentials
    @ObservationIgnored private let transport: PullRequestService.Transport?

    var target: Target? { targets.first { $0.remote == selectedRemote } }

    init(repository: RepositoryModel, accounts: [GitAccount] = GitAccountsModel().accounts,
         credentials: GitCredentials = GitCredentials(),
         transport: PullRequestService.Transport? = nil) {
        self.repository = repository
        self.accounts = accounts
        self.credentials = credentials
        self.transport = transport
        targets = repository.remotes.compactMap { remote in
            guard let address = RemoteAddress(remote.fetchURL), let account = address.account(in: accounts) else { return nil }
            return Target(remote: remote.name, path: address.path, account: account)
        }
        selectedRemote = (targets.first { $0.remote == "origin" } ?? targets.first)?.remote ?? ""
    }

    func load() async {
        requests = []
        guard target != nil else {
            message = String(localized: "No remote has an account. Add an access token for its server under Settings › Account.")
            return
        }
        await attempt {
            let service = try await self.service()
            requests = try await service.list()
            defaultBranch = try await service.defaultBranch()
            message = requests.isEmpty ? String(localized: "No open \(service.kind.requestName)s.") : nil
        }
    }

    func webURL(of request: PullRequest) -> URL? {
        guard let target else { return nil }
        return PullRequestService(host: target.account.host, path: target.path, token: "").webURL(of: request.number)
    }

    func checkout(_ request: PullRequest) async throws {
        guard let target else { return }
        let remote = target.remote, kind = target.kind, untrusted = target.account.allowsUntrustedCertificate
        try await repository.perform(String(localized: "Checking out #\(String(request.number))…"), cancellable: true) { client, token in
            try client.checkoutPullRequest(request.number, on: kind, remote: remote,
                                          allowUntrustedCertificate: untrusted, cancellation: token)
        }
    }

    /// Pushes the current branch and opens a request for it. Returns false when `message` says why not.
    @discardableResult
    func create(title: String, body: String, base: String) async -> Bool {
        guard let target, repository.status.branch != nil else {
            message = String(localized: "Switch to a branch first.")
            return false
        }
        var created = false
        await attempt {
            let service = try await self.service()
            try await repository.push()
            let prefix = target.remote + "/"
            guard let upstream = repository.status.upstream, upstream.hasPrefix(prefix) else {
                message = String(localized: "This branch does not push to \(target.remote).")
                return
            }
            let number = try await service.create(from: String(upstream.dropFirst(prefix.count)), into: base,
                                                  title: title, body: body)
            requests = try await service.list()
            message = String(localized: "Created #\(String(number)).")
            created = true
        }
        return created
    }

    private func service() async throws -> PullRequestService {
        guard let target else { throw PullRequestService.Problem.unauthorized }
        let account = target.account
        guard let token = try await Self.password(for: account, in: credentials) else {
            throw PullRequestService.Problem.unauthorized
        }
        return PullRequestService(host: account.host, path: target.path, token: token,
                                  transport: transport ?? PullRequestService.transport(for: account))
    }

    private func attempt(_ work: () async throws -> Void) async {
        if let blockedUntil, blockedUntil > Date() {
            message = PullRequestService.Problem.rateLimited(until: blockedUntil).errorDescription
            return
        }
        isLoading = true
        defer { isLoading = false }
        message = nil
        do {
            try await work()
        } catch {
            if case .rateLimited(let until) = error as? PullRequestService.Problem { blockedUntil = until }
            message = error.localizedDescription
        }
    }

    @concurrent
    nonisolated private static func password(for account: GitAccount, in credentials: GitCredentials) async throws -> String? {
        try credentials.password(for: account)
    }
}
