import LFKit
import SwiftUI

/// Tags: list, create, push and delete.
struct TagsSidebar: View {
    @Bindable var repository: RepositoryModel
    let app: AppModel

    var body: some View {
        VStack(spacing: 0) {
            ListActionBar {
                Button { newTag(annotated: false) } label: { Label("New Tag", systemImage: "plus") }
                    .accessibilityIdentifier("new-tag")
                Button { newTag(annotated: true) } label: { Label("Annotated", systemImage: "text.badge.plus") }
            }
            List(selection: $repository.tagSelection) {
                ForEach(repository.tags) { tag in
                    SimpleRow(symbol: tag.isAnnotated ? "tag.fill" : "tag", symbolLabel: tag.isAnnotated ? String(localized: "Annotated tag") : nil, title: tag.name,
                              subtitle: tag.message, trailing: String(tag.commit.prefix(7)), identifier: "tag-\(tag.name)")
                        .tag(tag.id)
                        .contextMenu { menu(for: tag) }
                }
            }
            .listStyle(.sidebar)
            .emptyOverlay(repository.tags.isEmpty, String(localized: "No tags"), symbol: "tag")
            .accessibilityIdentifier("tags-list")
        }
        .onChange(of: repository.tagSelection, initial: true) { show() }
    }

    private func show() {
        guard let tag = repository.tags.first(where: { $0.id == repository.tagSelection }) else {
            Task { await repository.commitViewer.show(.fixed([])) }
            return
        }
        Task {
            guard let commit = await repository.commit(for: tag.commit) else { return }
            await repository.commitViewer.show(.fixed([commit]))
            await repository.commitViewer.select(commit.id)
        }
    }

    @ViewBuilder
    private func menu(for tag: GitTag) -> some View {
        Button("Checkout (Detached HEAD)") { act(String(localized: "Checking out…")) { try $0.git.run(["switch", "--detach", "refs/tags/\(tag.name)"]) } }
        Button("New Branch from Tag…") { branch(from: tag) }
        Divider()
        ForEach(repository.remotes) { remote in
            Button("Push to \(remote.name)") {
                app.run {
                    try await repository.perform(String(localized: "Pushing tag…"), cancellable: true, serialized: false) { client, token in
                        try client.pushTag(tag.name, to: remote.name, cancellation: token)
                    }
                }
            }
        }
        Button("Delete…", role: .destructive) {
            repository.confirm(PendingConfirmation(title: String(localized: "Delete tag \(tag.name)?"), message: String(localized: "Only the local tag is deleted."),
                                                   confirmTitle: String(localized: "Delete Tag")) { act(String(localized: "Deleting tag…")) { try $0.deleteTag(tag.name) } })
        }
        ForEach(repository.remotes) { remote in
            Button("Delete on \(remote.name)…", role: .destructive) {
                repository.confirm(PendingConfirmation(title: String(localized: "Delete \(tag.name) on \(remote.name)?"), message: String(localized: "The tag is removed from the remote repository."),
                                                       confirmTitle: String(localized: "Delete on Remote")) {
                    app.run {
                        try await repository.perform(String(localized: "Deleting remote tag…"), cancellable: true, serialized: false) { client, token in
                            try client.deleteRemoteTag(tag.name, on: remote.name, cancellation: token)
                        }
                    }
                })
            }
        }
        Divider()
        Button("Copy Name") { Clipboard.copy(tag.name) }
    }

    private func act(_ title: String, _ work: @escaping @Sendable (GitClient) throws -> Void) {
        app.run { try await repository.perform(title) { client, _ in try work(client) } }
    }

    private func newTag(annotated: Bool) {
        repository.ask(PendingPrompt(title: annotated ? String(localized: "New Annotated Tag") : String(localized: "New Tag"), message: String(localized: "At the current commit."),
                                     placeholder: String(localized: "Tag name"), confirmTitle: annotated ? String(localized: "Next") : String(localized: "Create")) { name in
            let name = name.trimmingCharacters(in: .whitespaces)
            guard annotated else {
                act(String(localized: "Tagging…")) { try $0.createTag(name) }
                return
            }
            repository.messageEdit = PendingMessageEdit(title: String(localized: "Message for \(name)"), initialText: "", confirmTitle: String(localized: "Create Tag")) { text in
                act(String(localized: "Tagging…")) { try $0.createTag(name, message: text) }
            }
        })
    }

    private func branch(from tag: GitTag) {
        repository.ask(PendingPrompt(title: String(localized: "New Branch from \(tag.name)"), message: "", placeholder: String(localized: "Branch name"), confirmTitle: String(localized: "Create")) { name in
            app.run { try await repository.createBranch(name.trimmingCharacters(in: .whitespaces), from: "refs/tags/\(tag.name)") }
        })
    }
}

/// Where HEAD has been: the safety net behind undo.
struct ReflogSidebar: View {
    @Bindable var repository: RepositoryModel
    let app: AppModel
    @AppStorage(LayoutPreferences.timelineKey) private var showsTimeline = LayoutPreferences.timelineDefault
    /// Reflog entries by day; rebuilt only when the reflog changes. O(m) for m entries.
    @State private var timeline = ReflogTimeline<GitReflogEntry>([], id: { $0.id }, date: { $0.date })

    var body: some View {
        VStack(spacing: 0) {
            ListActionBar {
                Button { app.run { try await repository.undoHeadMove() } } label: {
                    Label("Undo Last Move", systemImage: "arrow.uturn.backward")
                }
                .help("Move HEAD back to where it was before the latest entry. Doing it again redoes it.")
                .accessibilityIdentifier("reflog-undo")
            }
            List(selection: $repository.reflogSelection) {
                if showsTimeline {
                    ForEach(timeline.groups) { group in
                        Section(group.title) {
                            ForEach(group.items) { entry in
                                TimelineRow(entry: entry, isCurrent: entry.id == timeline.currentID,
                                            isFirst: entry.id == group.items.first?.id, isLast: entry.id == group.items.last?.id)
                                    .tag(entry.id)
                                    .contextMenu { menu(for: entry) }
                            }
                        }
                    }
                } else {
                    ForEach(repository.reflog) { entry in
                        SimpleRow(symbol: "arrow.uturn.backward.circle", title: entry.message,
                                  subtitle: entry.date.formatted(.relative(presentation: .named)),
                                  trailing: entry.shortHash, identifier: "reflog-\(entry.selector)")
                            .tag(entry.id)
                            .contextMenu { menu(for: entry) }
                    }
                }
            }
            .listStyle(.sidebar)
            .emptyOverlay(repository.reflog.isEmpty, String(localized: "Nothing in the reflog"), symbol: "arrow.uturn.backward.circle")
            .accessibilityIdentifier("reflog-list")
        }
        .onChange(of: repository.reflogSelection, initial: true) { show() }
        .onChange(of: repository.reflog, initial: true) {
            timeline = ReflogTimeline(repository.reflog, id: { $0.id }, date: { $0.date })
        }
    }

    private func show() {
        guard let entry = repository.reflog.first(where: { $0.id == repository.reflogSelection }) else {
            Task { await repository.commitViewer.show(.fixed([])) }
            return
        }
        Task {
            guard let commit = await repository.commit(for: entry.hash) else { return }
            await repository.commitViewer.show(.fixed([commit]))
            await repository.commitViewer.select(commit.id)
        }
    }

    @ViewBuilder
    private func menu(for entry: GitReflogEntry) -> some View {
        Button("Checkout (Detached HEAD)") { act(String(localized: "Checking out…")) { try $0.git.run(["switch", "--detach", entry.hash]) } }
        Button("New Branch from Here…") {
            repository.ask(PendingPrompt(title: String(localized: "New Branch"), message: String(localized: "At \(entry.shortHash)."), placeholder: String(localized: "Branch name"), confirmTitle: String(localized: "Create")) { name in
                app.run { try await repository.createBranch(name.trimmingCharacters(in: .whitespaces), from: entry.hash) }
            })
        }
        Menu("Reset Current Branch to Here") {
            ForEach(ResetMode.allCases, id: \.self) { mode in
                Button(mode.rawValue.capitalized + (mode == .hard ? "…" : "")) { reset(entry, mode) }
            }
        }
        Button("Copy for Cherry-Pick") {
            Task { if let commit = await repository.commit(for: entry.hash) { repository.copyCommits([commit]) } }
        }
        Button("Copy Hash") { Clipboard.copy(entry.hash) }
    }

    private func reset(_ entry: GitReflogEntry, _ mode: ResetMode) {
        let run = { act(String(localized: "Resetting…")) { try $0.reset(to: entry.hash, mode: mode) } }
        if mode == .hard {
            repository.confirm(PendingConfirmation(title: String(localized: "Hard reset to \(entry.shortHash)?"), message: String(localized: "Uncommitted changes are lost."),
                                                   confirmTitle: String(localized: "Hard Reset"), action: run))
        } else {
            run()
        }
    }

    private func act(_ title: String, _ work: @escaping @Sendable (GitClient) throws -> Void) {
        app.run { try await repository.perform(title) { client, _ in try work(client) } }
    }
}

/// One reflog entry on the timeline: time, a connector line with a dot, then the usual text.
private struct TimelineRow: View {
    let entry: GitReflogEntry
    let isCurrent: Bool
    let isFirst: Bool
    let isLast: Bool

    private static let railWidth: CGFloat = 14

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Text(entry.date.formatted(date: .omitted, time: .shortened))
                .font(.caption.monospacedDigit())
                .foregroundStyle(.theme(.textSubtle))
                .frame(width: 56, alignment: .trailing)
            rail
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(entry.message).lineLimit(1).truncationMode(.middle)
                    if isCurrent { currentBadge }
                }
                Text(entry.shortHash).font(.caption.monospaced()).foregroundStyle(.theme(.textSubtle))
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("reflog-\(entry.selector)")
    }

    /// The connector: a hairline through the row, cut at the day's first and last entries, and the dot.
    private var rail: some View {
        ZStack(alignment: .top) {
            Rectangle().fill(.theme(.border)).frame(width: 1)
                .padding(.top, isFirst ? 8 : -4)
                .padding(.bottom, isLast ? 0 : -4)
                .opacity(isFirst && isLast ? 0 : 1)
            Circle().fill(.theme(isCurrent ? .accent : .borderStrong)).frame(width: 8, height: 8).padding(.top, 4)
        }
        .frame(width: Self.railWidth)
    }

    private var currentBadge: some View {
        Text("Current")
            .font(.caption2.weight(.semibold))
            .padding(.horizontal, 6)
            .padding(.vertical, 1)
            .background(Capsule().fill(.theme(.accentSubtle)))
            .foregroundStyle(.theme(.accentText))
            .accessibilityIdentifier("reflog-current")
    }
}

#if DEBUG
#Preview("Tags sidebar") {
    PreviewRepository(width: 340, height: 500) { repository, app in
        TagsSidebar(repository: repository, app: app)
    }
}
#endif

#if DEBUG
#Preview("Reflog sidebar") {
    PreviewRepository(width: 340, height: 500) { repository, app in
        ReflogSidebar(repository: repository, app: app)
    }
}
#endif
