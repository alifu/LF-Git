import LFKit
import SwiftUI

/// Every action on one branch, for the context menu of the branches list.
struct BranchContextMenu: View {
    let repository: RepositoryModel
    let app: AppModel
    let branch: GitBranch

    private var current: GitBranch? { repository.currentBranch }
    private var remoteName: String? { branch.isRemote ? branch.name.split(separator: "/").first.map(String.init) : nil }
    private var branchOnRemote: String { branch.name.split(separator: "/", maxSplits: 1).dropFirst().first.map(String.init) ?? branch.name }

    var body: some View {
        Button("Checkout") { act(String(localized: "Switching to \(branch.name)…")) { try $0.switchBranch(branch.name) } }
            .disabled(branch.isCurrent)
        Button("Checkout, Discarding Local Changes…") {
            repository.confirm(PendingConfirmation(title: String(localized: "Discard local changes and switch?"), message: String(localized: "Edits that conflict with \(branch.name) are lost."),
                                                   confirmTitle: String(localized: "Discard and Switch")) {
                act(String(localized: "Switching…")) { try $0.switchBranch(branch.name, discardChanges: true) }
            })
        }
        .disabled(branch.isCurrent || branch.isRemote)
        Button("New Branch from Here…") { newBranchHere() }
        if !branch.isRemote {
            Button("Rename…") { rename() }
        }
        if !branch.isCurrent {
            Divider()
            Menu("Merge into Current Branch…") {
                ForEach(MergeMode.allCases, id: \.self) { mode in
                    Button(mode.title) { merge(mode) }
                }
            }
            Button("Rebase Current Branch onto This…") { rebase() }
            Menu("Reset Current Branch to This") {
                ForEach(ResetMode.allCases, id: \.self) { mode in
                    Button(mode.rawValue.capitalized + "…") { reset(mode) }
                }
            }
            if !branch.isRemote, branch.upstream != nil {
                Button("Fast-Forward from Upstream…") { fastForward() }
            }
            Button("Compare with Current Branch") {
                Task { await repository.branchHistory.compare(from: "HEAD", to: branch.name) }
            }
        }
        if !branch.isRemote {
            Divider()
            Button("Set Upstream…") { setUpstream() }
            Button("Unset Upstream") { act(String(localized: "Unsetting upstream…")) { try $0.unsetUpstream(of: branch.name) } }
                .disabled(branch.upstream == nil)
            Button("Delete…", role: .destructive) { delete() }
                .disabled(branch.isCurrent)
        } else if let remote = remoteName {
            Divider()
            Button("Delete Branch on \(remote)…", role: .destructive) { deleteRemote(remote) }
        }
        Divider()
        Button("Copy Name") { Clipboard.copy(branch.name) }
    }

    private func act(_ title: String, _ work: @escaping @Sendable (GitClient) throws -> Void) {
        app.run { try await repository.perform(title, cancellable: false) { client, _ in try work(client) } }
    }

    private func newBranchHere() {
        let start = branch.name
        repository.ask(PendingPrompt(title: String(localized: "New Branch"), message: String(localized: "Created from \(start) and switched to."),
                                     placeholder: String(localized: "Branch name"), confirmTitle: String(localized: "Create")) { name in
            app.run { try await repository.createBranch(name.trimmingCharacters(in: .whitespaces), from: start) }
        })
    }

    private func rename() {
        let old = branch.name
        repository.ask(PendingPrompt(title: String(localized: "Rename \(old)"), message: "", placeholder: String(localized: "New name"), initialText: old,
                                     confirmTitle: String(localized: "Rename")) { name in
            act(String(localized: "Renaming…")) { try $0.renameBranch(old, to: name.trimmingCharacters(in: .whitespaces)) }
        })
    }

    private func setUpstream() {
        let name = branch.name
        repository.ask(PendingPrompt(title: String(localized: "Set Upstream of \(name)"), message: String(localized: "A remote branch such as origin/main."),
                                     placeholder: String(localized: "origin/main"), initialText: branch.upstream ?? "", confirmTitle: String(localized: "Set")) { upstream in
            act(String(localized: "Setting upstream…")) { try $0.setUpstream(of: name, to: upstream.trimmingCharacters(in: .whitespaces)) }
        })
    }

    private var currentName: String { current?.name ?? String(localized: "the current branch") }

    /// Asks before something that changes the current branch, naming exactly what is about to happen.
    private func confirmThen(_ title: String, message: String, confirmTitle: String, destructive: Bool = false,
                             _ run: @escaping () -> Void) {
        repository.confirm(PendingConfirmation(title: title, message: message, confirmTitle: confirmTitle,
                                               isDestructive: destructive, action: run))
    }

    private func merge(_ mode: MergeMode) {
        let name = branch.name
        let detail: String = switch mode {
        case .default: String(localized: "Git fast-forwards when it can, and otherwise creates a merge commit.")
        case .noFastForward: String(localized: "A merge commit is always created.")
        case .fastForwardOnly: String(localized: "Nothing happens unless \(currentName) can simply move forward to \(name).")
        case .squash: String(localized: "The changes are staged on \(currentName) without a commit.")
        }
        let title = String(localized: "Merge ‘\(name)’ into ‘\(currentName)’?")
        let run = { act(String(localized: "Merging…")) { try $0.mergeBranch(name, mode: mode) } }
        // A fast-forward cannot conflict.
        guard mode != .fastForwardOnly else {
            return confirmThen(title, message: detail, confirmTitle: String(localized: "Merge"), run)
        }
        confirmAfterPreview(title, message: detail, confirmTitle: String(localized: "Merge"), preview: { try $0.previewMerge(of: name) }, run)
    }

    /// Does the dry run first, then asks with its result in the message.
    private func confirmAfterPreview(_ title: String, message: String, confirmTitle: String,
                                     preview: @escaping @Sendable (GitClient) throws -> MergePreview,
                                     _ run: @escaping () -> Void) {
        guard !repository.isPreviewing else { return }
        repository.isPreviewing = true
        let client = repository.client
        let head = repository.status.commitHash
        Task {
            defer { repository.isPreviewing = false }
            let summary = await MergePreviewText.describe { try preview(client) }
            // HEAD moved during the dry run: the question and its result are out of date.
            guard repository.status.commitHash == head else { return }
            confirmThen(title, message: "\(message)\n\n\(summary)", confirmTitle: confirmTitle, run)
        }
    }

    private func rebase() {
        let name = branch.name
        confirmAfterPreview(String(localized: "Rebase ‘\(currentName)’ onto ‘\(name)’?"),
                            message: String(localized: "The commits of \(currentName) are replayed on top of \(name), which rewrites them. Local edits are stashed and brought back."),
                            confirmTitle: String(localized: "Rebase"), preview: { try $0.previewRebase(onto: name) }) {
            act(String(localized: "Rebasing…")) { try $0.rebase(onto: name) }
        }
    }

    private func fastForward() {
        let name = branch.name
        confirmThen(String(localized: "Fast-forward ‘\(name)’ from \(branch.upstream ?? "its upstream")?"),
                    message: String(localized: "\(name) moves forward to the upstream tip. Nothing is merged or rewritten."), confirmTitle: String(localized: "Fast-Forward")) {
            act(String(localized: "Fast-forwarding…")) { try $0.fastForward(name) }
        }
    }

    private func reset(_ mode: ResetMode) {
        let name = branch.name
        let detail: String = switch mode {
        case .soft: String(localized: "\(currentName) moves to \(name); the changes after it stay staged.")
        case .mixed: String(localized: "\(currentName) moves to \(name); the changes after it stay in your files, unstaged.")
        case .hard: String(localized: "Uncommitted changes are lost, and \(currentName) moves to \(name).")
        }
        confirmThen(String(localized: "\(mode.rawValue.capitalized) reset ‘\(currentName)’ to ‘\(name)’?"), message: detail,
                    confirmTitle: String(localized: "\(mode.rawValue.capitalized) Reset"), destructive: mode == .hard) {
            act(String(localized: "Resetting…")) { try $0.reset(to: name, mode: mode) }
        }
    }

    private func delete() {
        let name = branch.name
        repository.confirm(PendingConfirmation(
            title: String(localized: "Delete \(name)?"), message: String(localized: "Git refuses if the branch has commits that are not merged; then you can force it."),
            confirmTitle: String(localized: "Delete")
        ) {
            app.run {
                do {
                    try await repository.deleteBranch(name)
                } catch {
                    repository.confirm(PendingConfirmation(title: String(localized: "Force delete \(name)?"), message: "\(error)", confirmTitle: String(localized: "Force Delete")) {
                        app.run { try await repository.deleteBranch(name, force: true) }
                    })
                }
            }
        })
    }

    private func deleteRemote(_ remote: String) {
        let name = branchOnRemote
        repository.confirm(PendingConfirmation(title: String(localized: "Delete \(name) on \(remote)?"), message: String(localized: "The branch is removed from the remote repository."),
                                               confirmTitle: String(localized: "Delete on Remote")) {
            app.run {
                try await repository.perform(String(localized: "Deleting on \(remote)…"), cancellable: true, serialized: false) { client, token in
                    try client.deleteRemoteBranch(name, on: remote, cancellation: token)
                }
            }
        })
    }
}

