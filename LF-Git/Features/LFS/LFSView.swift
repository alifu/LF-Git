import LFKit
import SwiftUI

/// Git LFS: tracked files and whether they are downloaded, patterns, and file locks with their owner.
struct LFSView: View {
    let repository: RepositoryModel
    let app: AppModel
    @State private var isInstalled = true
    @State private var files: [LFSFile] = []
    @State private var locks: [LFSLock] = []
    @State private var lockProblem: String?
    @State private var pattern = ""
    @State private var forcing: LFSLock?
    @State private var isWorking = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Git LFS").font(.headline)
            if isInstalled {
                content
            } else {
                Text("git-lfs is not installed. In Terminal: brew install git-lfs && git lfs install")
                    .textSelection(.enabled)
                    .accessibilityIdentifier("lfs-missing")
            }
            HStack {
                if isWorking { ProgressView().controlSize(.small) }
                Spacer()
                Button("Done") { repository.showsLFS = false }.keyboardShortcut(.cancelAction)
            }
        }
        .padding(16)
        .frame(width: 600)
        .task { await load() }
        .confirmationDialog("Force unlock \(forcing?.path ?? "")?", isPresented: Binding(
            get: { forcing != nil }, set: { if !$0 { forcing = nil } }), presenting: forcing) { lock in
            Button("Force Unlock", role: .destructive) { change { try $0.unlock(lock.path, force: true) } }
        } message: { lock in
            Text("\(lock.owner) holds this lock and may have unpushed changes to the file, which cannot be merged.")
        }
    }

    @ViewBuilder
    private var content: some View {
        HStack {
            TextField("Track pattern, such as *.psd", text: $pattern).textFieldStyle(.roundedBorder)
            Button("Track") {
                let added = pattern
                change { try $0.track(added) }
                pattern = ""
            }
            .disabled(pattern.isEmpty || isWorking)
        }
        if let lockProblem {
            Text("Locks could not be read: \(lockProblem)").font(.caption).foregroundStyle(.theme(.textSubtle))
        }
        List {
            Section("Locks") {
                ForEach(locks) { lockRow($0) }
                if locks.isEmpty { Text("None").foregroundStyle(.theme(.textSubtle)) }
            }
            Section("Files") {
                ForEach(files) { fileRow($0) }
                if files.isEmpty { Text("No LFS files").foregroundStyle(.theme(.textSubtle)) }
            }
        }
        .frame(minHeight: 280)
    }

    private func lockRow(_ lock: LFSLock) -> some View {
        HStack {
            Text(verbatim: lock.path).lineLimit(1).truncationMode(.head)
            Spacer()
            Text(verbatim: lock.isMine ? "locked by you" : "locked by \(lock.owner)")
                .font(.caption).foregroundStyle(.theme(lock.isMine ? .textSubtle : .warning))
            if lock.isMine {
                Button("Unlock") { change { try $0.unlock(lock.path) } }.disabled(isWorking)
                    .accessibilityLabel(String(localized: "Unlock \(lock.path)"))
            } else {
                // Reachable without a right click, but still out of the way and confirmed.
                Menu {
                    Button("Force Unlock…", role: .destructive) { forcing = lock }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .accessibilityLabel(String(localized: "More actions for \(lock.path)"))
            }
        }
        // Releasing somebody else's lock is deliberately out of the way.
        .contextMenu { if !lock.isMine { Button("Force Unlock…", role: .destructive) { forcing = lock } } }
    }

    private func fileRow(_ file: LFSFile) -> some View {
        HStack {
            Text(verbatim: file.path).lineLimit(1).truncationMode(.head)
            Spacer()
            Text(ByteCountFormatter.string(fromByteCount: Int64(file.size), countStyle: .file) + (file.isDownloaded ? "" : " · pointer only"))
                .font(.caption).foregroundStyle(.theme(.textSubtle))
            if !locks.contains(where: { $0.path == file.path }) {
                Button("Lock") { change { try $0.lock(file.path) } }.disabled(isWorking)
                    .accessibilityLabel(String(localized: "Lock \(file.path)"))
            }
        }
    }

    private func change(_ work: @escaping @Sendable (GitLFS) throws -> Void) {
        let lfs = GitLFS(directory: repository.root)
        isWorking = true
        Task {
            do { try await Self.run(lfs, work) } catch { app.report(error) }
            await load()
            await repository.refresh()
        }
    }

    private func load() async {
        isWorking = true
        defer { isWorking = false }
        let lfs = GitLFS(directory: repository.root)
        isInstalled = await Self.installed(lfs)
        guard isInstalled else { return }
        do { files = try await Self.files(lfs) } catch { app.report(error) }
        do {
            locks = try await Self.locks(lfs)
            lockProblem = nil
        } catch {
            locks = []
            lockProblem = error.localizedDescription
        }
    }

    @concurrent
    nonisolated private static func run(_ lfs: GitLFS, _ work: @Sendable (GitLFS) throws -> Void) async throws { try work(lfs) }
    @concurrent
    nonisolated private static func installed(_ lfs: GitLFS) async -> Bool { lfs.isInstalled() }
    @concurrent
    nonisolated private static func files(_ lfs: GitLFS) async throws -> [LFSFile] { try lfs.files() }
    @concurrent
    nonisolated private static func locks(_ lfs: GitLFS) async throws -> [LFSLock] { try lfs.locks() }
}
