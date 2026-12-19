import LFKit
import SwiftUI

/// Everything that can be done to one commit (or a few selected ones).
struct CommitContextMenu: View {
    let repository: RepositoryModel
    let app: AppModel
    let model: HistoryModel
    let commits: [GitCommit]

    private var commit: GitCommit { commits[0] }
    /// History can only be rewritten on the checked-out branch.
    private var canRewrite: Bool {
        if case .log(let revision) = model.source { return revision == nil && repository.operation == nil }
        return false
    }
    private var isFirst: Bool { model.commits.first?.hash == commit.hash }
    private var isLast: Bool { commit.parents.isEmpty }

    var body: some View {
        if commits.count > 1 {
            Button("Copy \(commits.count) Commits for Cherry-Pick") { repository.copyCommits(commits.reversed()) }
            Button("Compare the Two Ends") {
                if let newest = commits.first, let oldest = commits.last {
                    Task { await model.compare(from: oldest.hash, to: newest.hash) }
                }
            }
        } else {
            single
        }
    }

    @ViewBuilder
    private var single: some View {
        let commit = commit
        Section("Copy") {
            Button("Copy for Cherry-Pick") { repository.copyCommits([commit]) }
            Button("Copy Hash") { Clipboard.copy(commit.hash) }
            Button("Copy Subject") { Clipboard.copy(commit.subject) }
        }
        if !repository.copiedCommits.isEmpty {
            Button("Paste \(repository.copiedCommits.count) Copied Commit\(repository.copiedCommits.count == 1 ? "" : "s") Here (Cherry-Pick)…") {
                repository.requestPaste(app: app)
            }
            Button("Clear Copied Commits") { repository.clearCopiedCommits() }
        }
        if canRewrite {
            Section("Rewrite History") {
                Button("Reword…") { reword() }
                Button("Reset Author to Current User…") {
                    rewrite(String(localized: "Reset Author"), commit, String(localized: "gets you (user.name and user.email) as its author, dated now")) { try $0.resetAuthor(of: commit) }
                }
                Button("Edit (stop here)") { act(String(localized: "Starting edit…")) { try $0.editCommit(commit) } }
                Button("Squash into Previous…") { rewrite(String(localized: "Squash"), commit, String(localized: "is combined with the commit before it, keeping both messages")) { try $0.squashCommit(commit) } }
                    .disabled(isLast)
                Button("Fixup into Previous…") { rewrite(String(localized: "Fixup"), commit, String(localized: "is folded into the commit before it, dropping its message")) { try $0.fixupCommit(commit) } }
                    .disabled(isLast)
                Button("Drop…", role: .destructive) { drop() }
                Button("Move Up") { act(String(localized: "Moving…")) { try $0.moveCommitUp(commit) } }
                    .disabled(isFirst)
                Button("Move Down") { act(String(localized: "Moving…")) { try $0.moveCommitDown(commit) } }
                    .disabled(isLast)
                Button("Amend with Staged Changes") { act(String(localized: "Amending…")) { try $0.amendCommit(commit) } }
                    .disabled(repository.changeListing.staged.isEmpty)
                Button("Create Fixup Commit from Staged Changes") { act(String(localized: "Creating fixup…")) { try $0.createFixupCommit(for: commit) } }
                    .disabled(repository.changeListing.staged.isEmpty)
                Button("Squash All Fixup Commits Above…") { rewrite(String(localized: "Autosquash"), commit, String(localized: "and every fixup! or squash! commit above it are rebased and combined")) { try $0.autosquash(above: commit) } }
            }
        }
        Section("Apply") {
            Button("Revert…") { revert() }
            Menu("Reset Current Branch to Here") {
                ForEach(ResetMode.allCases, id: \.self) { mode in
                    Button(mode.rawValue.capitalized + "…") { reset(mode) }
                }
            }
            Button("Checkout (Detached HEAD)") { act(String(localized: "Checking out…")) { try $0.checkoutDetached(commit) } }
            Button("New Branch from Here…") { newBranch() }
            Button("New Tag Here…") { newTag(annotated: false) }
            Button("New Annotated Tag Here…") { newTag(annotated: true) }
        }
        Section("Compare and Search") {
            if let base = repository.compareBase, base.hash != commit.hash {
                Button("Compare with Selected (\(base.shortHash))") {
                    Task { await model.compare(from: base.hash, to: commit.hash) }
                }
            }
            Button("Select for Compare") { repository.compareBase = commit }
            Button("Compare with HEAD") {
                Task { await model.compare(from: commit.hash, to: "HEAD") }
            }
            Divider()
            Button("Bisect: Mark as Bad") { app.run { try await repository.markForBisect(.bad, commit: commit) } }
            Button("Bisect: Mark as Good") { app.run { try await repository.markForBisect(.good, commit: commit) } }
        }
    }

    // MARK: Actions

    private func act(_ title: String, _ work: @escaping @Sendable (GitClient) throws -> Void) {
        app.run { try await repository.perform(title) { client, _ in try work(client) } }
    }

    private func reword() {
        let commit = commit
        app.run {
            let message = try await repository.message(of: commit)
            repository.messageEdit = PendingMessageEdit(title: String(localized: "Reword Commit"), initialText: message, confirmTitle: String(localized: "Reword")) { text in
                act(String(localized: "Rewording…")) { try $0.rewordCommit(commit, message: text) }
            }
        }
    }

    private func drop() {
        let commit = commit
        repository.confirm(PendingConfirmation(
            title: String(localized: "Drop “\(commit.subject)”?"), message: String(localized: "The commit and its changes are removed from the history."),
            confirmTitle: String(localized: "Drop Commit")
        ) { act(String(localized: "Dropping…")) { try $0.dropCommit(commit) } })
    }

    private func revert() {
        let commit = commit
        repository.confirm(PendingConfirmation(
            title: String(localized: "Revert “\(commit.subject)”?"), message: String(localized: "A new commit that undoes it is added."),
            confirmTitle: String(localized: "Revert"), isDestructive: false
        ) { act(String(localized: "Reverting…")) { try $0.revert(commit) } })
    }

    /// Asks before a rebase-style rewrite of history, saying what will be combined.
    private func rewrite(_ verb: String, _ commit: GitCommit, _ effect: String, _ work: @escaping @Sendable (GitClient) throws -> Void) {
        repository.confirm(PendingConfirmation(
            title: String(localized: "\(verb) “\(commit.subject)”?"),
            message: String(localized: "\(commit.shortHash) \(effect). The commits after it get new hashes (a rebase)."),
            confirmTitle: verb, isDestructive: false
        ) { act(String(localized: "\(verb)…")) { try work($0) } })
    }

    private func reset(_ mode: ResetMode) {
        let commit = commit
        let branch = repository.status.branch ?? "HEAD"
        let detail: String = switch mode {
        case .soft: String(localized: "‘\(branch)’ moves to \(commit.shortHash); the later changes stay staged.")
        case .mixed: String(localized: "‘\(branch)’ moves to \(commit.shortHash); the later changes stay in your files, unstaged.")
        case .hard: String(localized: "Uncommitted changes and the commits after it are lost from this branch (the reflog keeps them for a while).")
        }
        repository.confirm(PendingConfirmation(
            title: String(localized: "\(mode.rawValue.capitalized) reset ‘\(branch)’ to \(commit.shortHash)?"), message: detail,
            confirmTitle: String(localized: "\(mode.rawValue.capitalized) Reset"), isDestructive: mode == .hard
        ) { act(String(localized: "Resetting…")) { try $0.reset(to: commit.hash, mode: mode) } })
    }

    private func newBranch() {
        let hash = commit.hash
        repository.ask(PendingPrompt(title: String(localized: "New Branch"), message: String(localized: "Created at \(commit.shortHash) and switched to."),
                                     placeholder: String(localized: "Branch name"), confirmTitle: String(localized: "Create")) { name in
            app.run { try await repository.createBranch(name.trimmingCharacters(in: .whitespaces), from: hash) }
        })
    }

    private func newTag(annotated: Bool) {
        let hash = commit.hash
        repository.ask(PendingPrompt(title: annotated ? String(localized: "New Annotated Tag") : String(localized: "New Tag"), message: String(localized: "At \(commit.shortHash)."),
                                     placeholder: String(localized: "Tag name"), confirmTitle: annotated ? String(localized: "Next") : String(localized: "Create")) { name in
            let name = name.trimmingCharacters(in: .whitespaces)
            guard annotated else {
                act(String(localized: "Tagging…")) { try $0.createTag(name, at: hash) }
                return
            }
            repository.messageEdit = PendingMessageEdit(title: String(localized: "Message for \(name)"), initialText: "", confirmTitle: String(localized: "Create Tag")) { text in
                act(String(localized: "Tagging…")) { try $0.createTag(name, at: hash, message: text) }
            }
        })
    }
}
