import LFKit
import SwiftUI

/// Stashes: save away local changes, bring them back later.
struct StashSidebar: View {
    @Bindable var repository: RepositoryModel
    let app: AppModel

    var body: some View {
        VStack(spacing: 0) {
            ListActionBar {
                Menu {
                    Button("Stash All Changes…") { stash(.init()) }
                    Button("Stash Including Untracked Files…") { stash(.init(includeUntracked: true)) }
                    Button("Stash Staged Changes Only…") { stash(.init(stagedOnly: true)) }
                        .disabled(repository.changeListing.staged.isEmpty)
                    Button("Stash and Keep Staged Changes…") { stash(.init(keepIndex: true)) }
                } label: {
                    Label("Stash Changes", systemImage: "tray.and.arrow.down")
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .disabled(repository.status.isClean)
                .accessibilityIdentifier("stash-menu")
            }
            List(selection: $repository.stashSelection) {
                ForEach(repository.stashes) { stash in
                    SimpleRow(symbol: "tray.full", title: stash.message, subtitle: [stash.branch, stash.date.formatted(.relative(presentation: .named))]
                        .compactMap { $0 }.joined(separator: " · "), trailing: stash.ref, identifier: "stash-\(stash.message)")
                        .tag(stash.id)
                        .contextMenu { menu(for: stash) }
                }
            }
            .listStyle(.sidebar)
            .emptyOverlay(repository.stashes.isEmpty, String(localized: "No stashes"), symbol: "tray")
            .accessibilityIdentifier("stash-list")
        }
        .onChange(of: repository.stashSelection, initial: true) { show() }
        .onChange(of: repository.stashes) { show() }
    }

    private func show() {
        guard let stash = repository.stashes.first(where: { $0.id == repository.stashSelection }) else {
            Task { await repository.commitViewer.show(.fixed([])) }
            return
        }
        Task {
            await repository.commitViewer.show(.fixed([stash.commit]))
            await repository.commitViewer.select(stash.id)
        }
    }

    @ViewBuilder
    private func menu(for stash: GitStash) -> some View {
        Button("Apply") { act(String(localized: "Applying stash…")) { try $0.stashApply(stash) } }
        Button("Pop (Apply and Drop)") { act(String(localized: "Popping stash…")) { try $0.stashPop(stash) } }
        Button("New Branch from Stash…") { branch(from: stash) }
        Button("Rename…") { rename(stash) }
        Divider()
        Button("Drop…", role: .destructive) {
            repository.confirm(PendingConfirmation(title: String(localized: "Drop “\(stash.message)”?"), message: String(localized: "The stashed changes are deleted."),
                                                   confirmTitle: String(localized: "Drop Stash")) { act(String(localized: "Dropping stash…")) { try $0.stashDrop(stash) } })
        }
    }

    private func act(_ title: String, _ work: @escaping @Sendable (GitClient) throws -> Void) {
        app.run { try await repository.perform(title) { client, _ in try work(client) } }
    }

    private struct Options {
        var includeUntracked = false
        var stagedOnly = false
        var keepIndex = false
    }

    private func stash(_ options: Options) {
        repository.ask(PendingPrompt(title: String(localized: "Stash Changes"), message: String(localized: "A name helps you find it later (optional)."),
                                     placeholder: String(localized: "Message"), confirmTitle: String(localized: "Stash")) { message in
            act(String(localized: "Stashing…")) {
                try $0.stashPush(message: message.trimmingCharacters(in: .whitespaces), includeUntracked: options.includeUntracked,
                                 stagedOnly: options.stagedOnly, keepIndex: options.keepIndex)
            }
        })
    }

    private func rename(_ stash: GitStash) {
        repository.ask(PendingPrompt(title: String(localized: "Rename Stash"), message: "", placeholder: String(localized: "Message"), initialText: stash.message,
                                     confirmTitle: String(localized: "Rename")) { name in
            act(String(localized: "Renaming stash…")) { try $0.stashRename(stash, to: name) }
        })
    }

    private func branch(from stash: GitStash) {
        repository.ask(PendingPrompt(title: String(localized: "New Branch from Stash"), message: String(localized: "The stash is applied on the new branch and dropped."),
                                     placeholder: String(localized: "Branch name"), confirmTitle: String(localized: "Create")) { name in
            act(String(localized: "Creating branch…")) { try $0.stashBranch(name.trimmingCharacters(in: .whitespaces), from: stash) }
        })
    }
}

/// The stashed change: files and diff.
struct CommitViewerDetail: View {
    let repository: RepositoryModel
    let app: AppModel
    var emptyTitle = String(localized: "Select an item")

    var body: some View {
        if repository.commitViewer.selectedCommit == nil {
            EmptyPane(emptyTitle, symbol: "doc.text.magnifyingglass", message: String(localized: "Its changes show here."))
                .background(DotGridBackground())
        } else {
            HistoryDetailView(repository: repository, app: app, model: repository.commitViewer)
        }
    }
}

#if DEBUG
#Preview("Stash sidebar") {
    PreviewRepository(width: 340, height: 500) { repository, app in
        StashSidebar(repository: repository, app: app)
    }
}
#endif

#if DEBUG
#Preview("Commit viewer") {
    PreviewRepository(width: 800, height: 500) { repository, app in
        CommitViewerDetail(repository: repository, app: app)
    }
}
#endif
