import LFKit
import SwiftUI

/// Git's `rerere` for this repository: the switch, and the resolutions it has recorded.
struct RecordedResolutionsView: View {
    let repository: RepositoryModel
    let app: AppModel
    @State private var isRecording = false
    @State private var resolutions: [RecordedResolution] = []
    @State private var forgetting: RecordedResolution?
    @State private var isChanging = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Recorded Resolutions").font(.headline)
            Toggle("Record and reuse conflict resolutions in this repository", isOn: Binding(
                get: { isRecording },
                set: { enabled in change { try $0.setRecordsResolutions(enabled) } }
            ))
            .accessibilityIdentifier("rerere-enabled")
            .disabled(isChanging)
            Text("Git (rerere) remembers how you resolve a conflict and applies the same answer when it appears again. A file resolved this way still has to be marked resolved.")
                .font(.caption).foregroundStyle(.theme(.textSubtle))
                .fixedSize(horizontal: false, vertical: true)
            List(resolutions) { row($0) }
                .overlay { if resolutions.isEmpty { Text("Nothing recorded yet").foregroundStyle(.theme(.textSubtle)) } }
                .frame(minHeight: 220)
                .accessibilityIdentifier("rerere-list")
            HStack {
                Spacer()
                Button("Done") { repository.showsResolutions = false }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(16)
        .frame(width: 560)
        .task { await load() }
        .confirmationDialog("Forget this resolution?", isPresented: Binding(
            get: { forgetting != nil }, set: { if !$0 { forgetting = nil } }), presenting: forgetting) { entry in
            Button("Forget") { change { try $0.forgetResolution(entry.id) } }
        } message: { _ in
            Text("The next time this conflict appears you resolve it by hand. This cannot be undone.")
        }
    }

    private func row(_ entry: RecordedResolution) -> some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 2) {
                Text("\(entry.date.formatted(date: .abbreviated, time: .shortened)) · \(entry.isResolved ? "resolved" : "waiting for a resolution")")
                    .font(.caption).foregroundStyle(.theme(.textSubtle))
                Text(entry.excerpt).font(.system(size: 11, design: .monospaced)).lineLimit(6)
            }
            Spacer()
            // Git still needs the entry of a conflict that is being resolved.
            Button("Forget…") { forgetting = entry }
                .disabled(isChanging || !entry.isResolved)
                .accessibilityLabel(String(localized: "Forget the resolution of \(entry.date.formatted(date: .abbreviated, time: .shortened))"))
        }
    }

    private func change(_ work: @escaping @Sendable (GitClient) throws -> Void) {
        let client = repository.client
        isChanging = true
        Task {
            do { try await Self.run(client, work) } catch { app.report(error) }
            await load()
            isChanging = false
        }
    }

    private func load() async {
        do {
            (isRecording, resolutions) = try await Self.read(repository.client)
        } catch {
            app.report(error)
        }
    }

    @concurrent
    nonisolated private static func run(_ client: GitClient, _ work: @Sendable (GitClient) throws -> Void) async throws {
        try work(client)
    }

    @concurrent
    nonisolated private static func read(_ client: GitClient) async throws -> (Bool, [RecordedResolution]) {
        (try client.recordsResolutions(), try client.recordedResolutions())
    }
}
