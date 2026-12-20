import Foundation
import LFKit
import LFTestSupport
import Testing

@Suite("Git client: signed commits")
struct GitSignedRepositoryTests {
    /// A repository that signs with a throwaway SSH key and shows signatures in `git log`.
    func signedRepository() throws -> (GitFixture, GitClient) {
        let fixture = try GitFixture()
        let key = fixture.directory.appendingPathComponent(".git/test-key").path
        let keygen = Process()
        keygen.executableURL = URL(fileURLWithPath: "/usr/bin/ssh-keygen")
        keygen.arguments = ["-q", "-t", "ed25519", "-N", "", "-f", key]
        try keygen.run()
        keygen.waitUntilExit()
        for (name, value) in [("gpg.format", "ssh"), ("user.signingkey", "\(key).pub"), ("commit.gpgsign", "true"),
                              ("log.showSignature", "true")] {
            try fixture.git.run(["config", name, value])
        }
        try fixture.commit("a.txt", "1\n", message: "one")
        try fixture.commit("a.txt", "2\n", message: "two")
        return (fixture, GitClient(directory: fixture.directory))
    }

    @Test("history, reflog, stashes and messages read the same with log.showSignature on")
    func showSignature() throws {
        let (fixture, client) = try signedRepository()
        fixture.sandbox.write("a.txt", "3\n")
        try fixture.git.run(["stash", "push", "-q"])

        let commits = try client.log()

        #expect(commits.map(\.subject) == ["two", "one"])
        #expect(commits.allSatisfy { $0.hash.count == 40 && $0.hash.allSatisfy(\.isHexDigit) })
        #expect(try client.commit(for: "HEAD")?.hash == commits[0].hash)
        #expect(try client.message(of: commits[0]).trimmingCharacters(in: .whitespacesAndNewlines) == "two")
        #expect(try client.lastCommitMessage()?.trimmingCharacters(in: .whitespacesAndNewlines) == "two")
        #expect(try client.reflog(maxCount: 1).first?.hash == commits[0].hash)
        #expect(try client.stashes().first?.hash.allSatisfy(\.isHexDigit) == true)
    }

    @Test("a reworded commit stays signed")
    func rewordKeepsSignature() throws {
        let (fixture, client) = try signedRepository()

        try client.rewordCommit(try #require(try client.log().last), message: "first")

        #expect(try client.log().map(\.subject) == ["two", "first"])
        for revision in ["HEAD", "HEAD~1"] {
            #expect(try fixture.git.run(["cat-file", "commit", revision]).text.contains("BEGIN SSH SIGNATURE"))
        }
    }
}

extension GitSignedRepositoryTests {
    @Test("a signature is verified only when git trusts the key")
    func status() throws {
        let (fixture, client) = try signedRepository()
        #expect(try client.signature(of: "HEAD")?.status == .unverified)

        let publicKey = try String(contentsOfFile: fixture.directory.appendingPathComponent(".git/test-key.pub").path, encoding: .utf8)
        let signers = fixture.sandbox.write(".git/allowed-signers", "test@example.com \(publicKey)")
        try fixture.git.run(["config", "gpg.ssh.allowedSignersFile", signers])

        #expect(try client.signature(of: "HEAD") == GitSignature(status: .verified, signer: "test@example.com"))
        try fixture.git.run(["config", "commit.gpgsign", "false"])
        try fixture.commit("a.txt", "4\n")
        #expect(try client.signature(of: "HEAD") == nil)
    }
}
