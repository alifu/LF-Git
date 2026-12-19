import LFKit
import SwiftUI

/// Remotes with their branches; add, rename, re-point, fetch, prune and remove them.
struct RemotesSidebar: View {
    @Bindable var repository: RepositoryModel
    let app: AppModel

    var body: some View {
        VStack(spacing: 0) {
            ListActionBar {
                Button { addRemote() } label: { Label("Add Remote", systemImage: "plus") }
                    .accessibilityIdentifier("add-remote")
                Button { repository.showsPullRequests = true } label: { Label("Pull Requests", systemImage: "arrow.triangle.pull") }
                    .accessibilityIdentifier("pull-requests")
                Button { repository.showsLFS = true } label: { Label("LFS", systemImage: "lock.doc") }
                    .accessibilityIdentifier("lfs")
            }
            List(selection: $repository.remoteSelection) {
                ForEach(repository.remotes) { remote in
                    SimpleRow(symbol: "externaldrive.connected.to.line.below", title: remote.name, subtitle: remote.fetchURL,
                              identifier: "remote-\(remote.name)")
                        .tag(remote.id)
                        .contextMenu { menu(for: remote) }
                }
            }
            .listStyle(.sidebar)
            .emptyOverlay(repository.remotes.isEmpty, String(localized: "No remotes"), symbol: "externaldrive")
            .accessibilityIdentifier("remotes-list")
        }
    }

    @ViewBuilder
    private func menu(for remote: GitRemote) -> some View {
        Button("Fetch") { remoteAct(String(localized: "Fetching \(remote.name)…")) { try $0.fetchRemote(remote.name, cancellation: $1) } }
        Button("Prune Stale Branches") { remoteAct(String(localized: "Pruning \(remote.name)…")) { try $0.pruneRemote(remote.name, cancellation: $1) } }
        Divider()
        Button("Edit URL…") {
            repository.ask(PendingPrompt(title: String(localized: "URL of \(remote.name)"), message: "", placeholder: String(localized: "https://…"), initialText: remote.fetchURL,
                                         confirmTitle: String(localized: "Save")) { url in
                act(String(localized: "Updating remote…")) { try $0.setRemoteURL(remote.name, url: url.trimmingCharacters(in: .whitespaces)) }
            })
        }
        Button("Rename…") {
            repository.ask(PendingPrompt(title: String(localized: "Rename \(remote.name)"), message: "", placeholder: String(localized: "Name"), initialText: remote.name,
                                         confirmTitle: String(localized: "Rename")) { name in
                act(String(localized: "Renaming remote…")) { try $0.renameRemote(remote.name, to: name.trimmingCharacters(in: .whitespaces)) }
            })
        }
        Button("Remove…", role: .destructive) {
            repository.confirm(PendingConfirmation(title: String(localized: "Remove remote \(remote.name)?"), message: String(localized: "Its remote-tracking branches are deleted locally. The remote repository itself is untouched."),
                                                   confirmTitle: String(localized: "Remove")) { act(String(localized: "Removing remote…")) { try $0.removeRemote(remote.name) } })
        }
        Divider()
        Button("Copy URL") { Clipboard.copy(remote.fetchURL) }
    }

    private func act(_ title: String, _ work: @escaping @Sendable (GitClient) throws -> Void) {
        app.run { try await repository.perform(title) { client, _ in try work(client) } }
    }

    private func remoteAct(_ title: String, _ work: @escaping @Sendable (GitClient, GitCancellation) throws -> Void) {
        app.run { try await repository.perform(title, cancellable: true, serialized: false, work) }
    }

    private func addRemote() {
        repository.ask(PendingPrompt(title: String(localized: "Add Remote"), message: String(localized: "Name, for example origin or upstream."), placeholder: String(localized: "Name"),
                                     confirmTitle: String(localized: "Next")) { name in
            let name = name.trimmingCharacters(in: .whitespaces)
            repository.ask(PendingPrompt(title: String(localized: "URL of \(name)"), message: "", placeholder: String(localized: "https://… or git@…"), confirmTitle: String(localized: "Add")) { url in
                act(String(localized: "Adding remote…")) { try $0.addRemote(name, url: url.trimmingCharacters(in: .whitespaces)) }
            })
        })
    }
}

/// The branches of the selected remote.
struct RemotesDetail: View {
    let repository: RepositoryModel
    let app: AppModel

    private var branches: [GitBranch] {
        guard let name = repository.remoteSelection else { return [] }
        return repository.branches.filter { $0.isRemote && $0.name.hasPrefix(name + "/") }
    }

    var body: some View {
        Group {
            if let name = repository.remoteSelection, let remote = repository.remotes.first(where: { $0.name == name }) {
                VStack(spacing: 0) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(remote.name).font(.headline).foregroundStyle(.theme(.text))
                        Text(remote.fetchURL).font(.callout.monospaced()).foregroundStyle(.theme(.textSubtle)).textSelection(.enabled)
                        if remote.pushURL != remote.fetchURL {
                            Text("push: \(remote.pushURL)").font(.caption.monospaced()).foregroundStyle(.theme(.textSubtle))
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
                    .background(.theme(.surfaceRaised))
                    Divider()
                    List(branches) { branch in
                        SimpleRow(symbol: "cloud", title: String(branch.name.dropFirst(name.count + 1)), trailing: branch.tip,
                                  identifier: "remote-branch-\(branch.name)")
                            .contextMenu { BranchContextMenu(repository: repository, app: app, branch: branch) }
                    }
                    .emptyOverlay(branches.isEmpty, String(localized: "No fetched branches"), symbol: "cloud")
                }
            } else {
                EmptyPane(String(localized: "Select a remote"), symbol: "externaldrive.connected.to.line.below",
                          message: String(localized: "Choose a remote to see its fetched branches."))
                    .background(DotGridBackground())
            }
        }
        .background(.theme(.background))
    }
}

#if DEBUG
#Preview("Remotes sidebar") {
    PreviewRepository(width: 340, height: 500) { repository, app in
        RemotesSidebar(repository: repository, app: app)
    }
}
#endif

#if DEBUG
#Preview("Remotes detail") {
    PreviewRepository(width: 700, height: 500) { repository, app in
        RemotesDetail(repository: repository, app: app)
    }
}
#endif
