import AppKit
import LFKit
import SwiftUI

/// Pull (merge) requests: list, open in the browser, check out, and create one from the current branch.
struct PullRequestsView: View {
    let repository: RepositoryModel
    let app: AppModel
    @State private var model: PullRequestsModel
    @State private var isCreating = false
    @State private var title = ""
    @State private var description = ""
    @State private var base = ""
    @State private var checkingOut: PullRequest?

    init(repository: RepositoryModel, app: AppModel) {
        self.repository = repository
        self.app = app
        _model = State(initialValue: PullRequestsModel(repository: repository))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(model.target?.kind == .gitlab ? "Merge Requests" : "Pull Requests").font(.headline)
                Spacer()
                if model.targets.count > 1 {
                    Picker("Remote", selection: $model.selectedRemote) {
                        ForEach(model.targets) { Text($0.remote).tag($0.remote) }
                    }
                    .fixedSize()
                    .onChange(of: model.selectedRemote) { Task { await model.load() } }
                }
                Button { Task { await model.load() } } label: { Image(systemName: "arrow.clockwise") }
                    .help("Ask the server again")
                    .accessibilityLabel("Reload")
                    .disabled(model.isLoading)
            }
            if let message = model.message {
                Text(message).font(.callout).foregroundStyle(.theme(.textSubtle))
                    .textSelection(.enabled)
                    .accessibilityIdentifier("pull-requests-message")
            }
            if isCreating {
                createForm
            } else {
                List(model.requests) { row($0) }
                    .overlay { if model.isLoading { ProgressView() } }
                    .frame(minHeight: 260)
                    .accessibilityIdentifier("pull-requests-list")
            }
            HStack {
                Button(isCreating ? "Back to the List" : "New from Current Branch…") {
                    base = model.defaultBranch
                    isCreating.toggle()
                }
                .disabled(model.target == nil || repository.status.branch == nil)
                Spacer()
                Button("Done") { repository.showsPullRequests = false }.keyboardShortcut(.cancelAction)
            }
        }
        .padding(16)
        .frame(width: 600)
        .task { await model.load() }
        .confirmationDialog("Check out #\(String(checkingOut?.number ?? 0))?", isPresented: Binding(
            get: { checkingOut != nil }, set: { if !$0 { checkingOut = nil } }), presenting: checkingOut) { request in
            Button("Check Out") { checkout(request) }
        } message: { request in
            Text(request.isFork
                 ? "This comes from a fork by \(request.author). Treat its code as untrusted: read it before you build or run it."
                 : "Fetched into the local branch pr/\(request.number).")
        }
    }

    private func row(_ request: PullRequest) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: "#\(request.number)  \(request.title)").lineLimit(2)
                Text(verbatim: "\(request.author) · \(request.branch)\(request.isFork ? " · fork" : "")")
                    .font(.caption).foregroundStyle(.theme(.textSubtle))
            }
            Spacer()
            Button("Open") { if let url = model.webURL(of: request) { NSWorkspace.shared.open(url) } }
                .help("Open in the browser")
                .accessibilityLabel(String(localized: "Open #\(String(request.number)) in the browser"))
            Button("Check Out…") { checkingOut = request }.disabled(repository.isBusy)
                .accessibilityLabel(String(localized: "Check out #\(String(request.number))"))
        }
    }

    private var createForm: some View {
        VStack(alignment: .leading, spacing: 8) {
            TextField("Title", text: $title).textFieldStyle(.roundedBorder)
            TextField("Into branch", text: $base).textFieldStyle(.roundedBorder)
            TextEditor(text: $description).frame(minHeight: 140)
                .accessibilityLabel("Description")
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(.theme(.border)))
            Text(verbatim: String(localized: "Pushes \(repository.status.branch ?? "the branch") first."))
                .font(.caption).foregroundStyle(.theme(.textSubtle))
            Button("Push and Create") {
                Task {
                    if await model.create(title: title, body: description, base: base) {
                        isCreating = false
                        title = ""
                        description = ""
                    }
                }
            }
            .disabled(title.trimmingCharacters(in: .whitespaces).isEmpty || base.isEmpty || model.isLoading || repository.isBusy)
        }
        .frame(minHeight: 260, alignment: .top)
    }

    private func checkout(_ request: PullRequest) {
        Task {
            do {
                try await model.checkout(request)
                repository.showsPullRequests = false
            } catch {
                app.report(error)
            }
        }
    }
}
