import LFKit
import SwiftUI

/// The controls of the Git server accounts card (token, password or LDAP logins). The card supplies the title.
struct GitAccountsSection: View {
    @State private var model = GitAccountsModel()
    @State private var removing: GitAccount?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(model.accounts) { account in
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Image(systemName: "person.badge.key")
                        Text(account.id)
                        Spacer()
                        Button("Remove", role: .destructive) { removing = account }
                            .accessibilityIdentifier("account-remove-\(account.id)")
                    }
                    Toggle("Allow untrusted certificate", isOn: Binding(
                        get: { account.allowsUntrustedCertificate },
                        set: { model.setAllowsUntrustedCertificate($0, for: account) }))
                        .accessibilityIdentifier("account-untrusted-\(account.id)")
                    if account.allowsUntrustedCertificate {
                        Text("The certificate of \(account.host) is no longer checked, so anyone on the network could read the token. Use it only for a private server you trust.")
                            .font(.caption)
                            .foregroundStyle(.orange)
                    }
                }
            }
            TextField("Server", text: $model.host, prompt: Text("gitlab.company.com"))
                .textFieldStyle(.roundedBorder)
                .accessibilityIdentifier("account-host")
            TextField("Username", text: $model.username, prompt: Text("Username (for a token: your user name or any name)"))
                .textFieldStyle(.roundedBorder)
                .accessibilityIdentifier("account-username")
            SecureField("Password or access token", text: $model.password)
                .textFieldStyle(.roundedBorder)
                .accessibilityIdentifier("account-password")
            HStack {
                if let message = model.message {
                    Text(message).foregroundStyle(model.isError ? .red : .secondary)
                }
                Spacer()
                Button("Add Account") { model.add() }
                    .disabled(!model.canAdd)
                    .accessibilityIdentifier("account-add")
            }
        }
        // The login is in git's credential helper (the keychain), which the terminal and other git tools share.
        .confirmationDialog("Remove this login?", isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }),
                            presenting: removing) { account in
            Button("Remove", role: .destructive) { model.remove(account) }
        } message: { account in
            Text("This deletes the saved password for \(account.id) from your keychain, so the terminal and other git tools lose it too.")
        }
    }
}

#Preview("Git server accounts") {
    SettingsPage { GitAccountsSection() }
        .frame(width: 580, height: 420)
}
