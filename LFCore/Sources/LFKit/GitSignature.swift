/// What git can tell about the signature of one commit.
public struct GitSignature: Sendable, Equatable {
    public enum Status: Sendable, Equatable {
        /// The signature matches and the key is trusted.
        case verified
        /// Signed, but git cannot vouch for it: unknown or expired key, or no allowed-signers file.
        case unverified
        /// The commit does not match its signature, or the key was revoked.
        case bad
    }

    public let status: Status
    /// Who signed, as far as git knows; empty when unknown.
    public let signer: String

    public init(status: Status, signer: String) {
        self.status = status
        self.signer = signer
    }
}

extension GitClient {
    /// The signature of one commit, or nil when it is not signed.
    public func signature(of commit: String) throws -> GitSignature? {
        try requireName(commit, what: "revision")
        // Read from the object itself: git reports "no signature" for one it cannot check.
        let raw = try git.run(["cat-file", "commit", commit]).stdout
        let header = String(decoding: raw, as: UTF8.self).components(separatedBy: "\n\n").first ?? ""
        guard header.split(separator: "\n").contains(where: { $0.hasPrefix("gpgsig") }) else { return nil }
        let text = try git.run(["log", "-1", "--format=%G?%x1f%GS", commit, "--"]).text
        let fields = text.split(separator: "\u{1F}", maxSplits: 1, omittingEmptySubsequences: false).map(String.init)
        let status: GitSignature.Status = switch fields.first {
        case "G": .verified
        case "B", "R": .bad
        default: .unverified
        }
        return GitSignature(status: status, signer: fields.count > 1 ? ServerText.clean(fields[1]) : "")
    }
}
