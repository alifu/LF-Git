import LFKit
import SwiftUI

/// Whether commits are signed, and with which key. Saved with the rest of the git settings.
struct SigningSettingsSection: View {
    @Bindable var git: GitSettingsModel
    private let keys = SSHKeys()

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Toggle("Sign my commits", isOn: $git.signsCommits)
                .accessibilityIdentifier("settings-sign")
            Picker("Sign with", selection: $git.signingFormat) {
                Text("GPG").tag("")
                Text("SSH key").tag("ssh")
                if git.signingFormat == "x509" { Text("X.509").tag("x509") }
            }
            .fixedSize()
            HStack {
                TextField(git.signingFormat == "ssh" ? "Path of the public key" : "Key ID (empty: your email's key)", text: $git.signingKey)
                    .textFieldStyle(.roundedBorder)
                    .accessibilityIdentifier("settings-signing-key")
                if git.signingFormat == "ssh" {
                    Menu("Choose") {
                        ForEach(keys.list()) { key in
                            Button(key.name) { git.signingKey = keys.directory.appendingPathComponent(key.name + ".pub").path }
                        }
                    }
                    .fixedSize()
                }
            }
        }
    }
}

/// Make an SSH key, copy its public half to the server, and load it into the agent.
struct SSHKeysSection: View {
    @State private var keys: [SSHKey] = []
    @State private var name = "id_ed25519"
    @State private var comment = ""
    @State private var passphrase = ""
    @State private var message: String?
    @State private var isWorking = false
    private let store = SSHKeys()

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(keys) { key in
                HStack {
                    Image(systemName: "key")
                    Text(key.name)
                    Spacer()
                    Button("Copy Public Key") {
                        Clipboard.copy(key.publicKey)
                        message = String(localized: "Copied. Paste it in your server's SSH key settings.")
                    }
                    Button("Add to Agent") { addToAgent(key) }
                        .accessibilityLabel(String(localized: "Add \(key.name) to Agent"))
                        .help("Uses the passphrase below, and keeps it in your keychain")
                        .disabled(isWorking)
                }
            }
            SecureField("Passphrase", text: $passphrase).textFieldStyle(.roundedBorder)
            HStack {
                TextField("File name", text: $name).textFieldStyle(.roundedBorder)
                TextField("Comment, such as your email", text: $comment).textFieldStyle(.roundedBorder)
                Button("Generate Key") { generate() }.disabled(name.isEmpty || isWorking)
                    .accessibilityIdentifier("ssh-generate")
            }
            if let message { Text(message).font(.callout).foregroundStyle(.theme(.textSubtle)).textSelection(.enabled) }
        }
        .task { keys = store.list() }
    }

    private func generate() {
        let name = name, comment = comment, passphrase = passphrase
        perform(String(localized: "Made \(name). Copy the public key to your server, then add it to the agent.")) { store in
            try store.generate(name: name, comment: comment, passphrase: passphrase)
        }
    }

    private func addToAgent(_ key: SSHKey) {
        let passphrase = passphrase
        perform(String(localized: "Added \(key.name) to the agent.")) { store in try store.addToAgent(key.name, passphrase: passphrase) }
    }

    private func perform(_ success: String, _ work: @escaping @Sendable (SSHKeys) throws -> Void) {
        let store = store
        isWorking = true
        Task {
            do {
                try await Self.run(store, work)
                message = success
            } catch {
                message = error.localizedDescription
            }
            keys = store.list()
            isWorking = false
        }
    }

    @concurrent
    nonisolated private static func run(_ store: SSHKeys, _ work: @Sendable (SSHKeys) throws -> Void) async throws {
        try work(store)
    }
}
