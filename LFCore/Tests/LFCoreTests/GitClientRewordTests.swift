import Foundation
import LFKit
import LFTestSupport
import Testing

@Suite("Git client: reword")
struct GitClientRewordTests {
    /// base - target - (main, side) - a merge whose conflict was resolved by hand - top
    private func mergedHistory() throws -> (GitFixture, GitClient) {
        let fixture = try GitFixture()
        try fixture.commit("f.txt", "base\n", message: "base")
        try fixture.commit("t.txt", "t\n", message: "target")
        try fixture.git.run(["checkout", "-q", "-b", "side"])
        try fixture.commit("f.txt", "side\n", message: "side")
        try fixture.git.run(["checkout", "-q", "main"])
        try fixture.commit("f.txt", "main\n", message: "main")
        try fixture.git.run(["merge", "side"], allowedStatuses: [1])
        try fixture.commit("f.txt", "resolved\n", message: "merge side")
        try fixture.commit("top.txt", "top\n", message: "top")
        return (fixture, GitClient(directory: fixture.directory))
    }

    private func commit(_ subject: String, _ client: GitClient) throws -> GitCommit {
        try #require(try client.log(allBranches: true).first { $0.subject == subject })
    }

    private func text(_ fixture: GitFixture, _ arguments: [String]) throws -> String {
        try fixture.git.run(arguments).text
    }

    @Test("a commit below a resolved merge can be reworded without a conflict")
    func belowMerge() throws {
        let (fixture, client) = try mergedHistory()
        defer { withExtendedLifetime(fixture) {} }
        let trees = try text(fixture, ["log", "--topo-order", "--format=%T %an <%ae> %ad"])

        try client.rewordCommit(try commit("target", client), message: "TARGET\n\nwith a body")

        #expect(try text(fixture, ["log", "--topo-order", "--format=%T %an <%ae> %ad"]) == trees)
        let merge = try commit("merge side", client)
        #expect(merge.parents == [try commit("main", client).hash, try commit("side", client).hash])
        #expect(try commit("main", client).parents == [try commit("TARGET", client).hash])
        #expect(try commit("side", client).parents == [try commit("TARGET", client).hash])
        #expect(try text(fixture, ["log", "-1", "--format=%b", try commit("TARGET", client).hash]) == "with a body")
        #expect(try client.operation() == nil)
        #expect(try client.status().isClean)
        #expect(try client.status().branch == "main")
    }

    @Test("commits that do not descend from the reworded one keep their hashes")
    func untouchedSide() throws {
        let (fixture, client) = try mergedHistory()
        defer { withExtendedLifetime(fixture) {} }
        let side = try commit("side", client).hash

        try client.rewordCommit(try commit("main", client), message: "MAIN")

        #expect(try commit("merge side", client).parents == [try commit("MAIN", client).hash, side])
    }

    @Test("staged, unstaged and untracked changes are left as they are")
    func keepsChanges() throws {
        let (fixture, client) = try mergedHistory()
        defer { withExtendedLifetime(fixture) {} }
        fixture.sandbox.write("t.txt", "staged\n")
        try client.stage(["t.txt"])
        fixture.sandbox.write("top.txt", "unstaged\n")
        fixture.sandbox.write("new.txt", "untracked\n")
        let before = try text(fixture, ["status", "--porcelain"])

        try client.rewordCommit(try commit("target", client), message: "TARGET")

        #expect(try text(fixture, ["status", "--porcelain"]) == before)
    }

    @Test("a commit that is not on the current branch is refused and nothing moves")
    func notOnBranch() throws {
        let (fixture, client) = try mergedHistory()
        defer { withExtendedLifetime(fixture) {} }
        try fixture.git.run(["checkout", "-q", "-b", "other", try commit("target", client).hash])
        let head = try text(fixture, ["rev-parse", "HEAD"])
        let top = try commit("top", client)

        #expect(throws: GitClientError.self) { try client.rewordCommit(top, message: "TOP") }

        #expect(try text(fixture, ["rev-parse", "HEAD"]) == head)
    }

    @Test("non-UTF-8 encoding settings do not mangle names or messages")
    func encodingSettings() throws {
        let (fixture, client) = try mergedHistory()
        defer { withExtendedLifetime(fixture) {} }
        let target = try commit("target", client)
        try fixture.git.run(["config", "i18n.logOutputEncoding", "ISO-8859-1"])
        try fixture.git.run(["config", "i18n.commitEncoding", "ISO-8859-1"])

        try client.rewordCommit(target, message: "caf\u{e9}")

        let raw = try text(fixture, ["cat-file", "commit", "HEAD~2^"])
        #expect(raw.hasSuffix("caf\u{e9}"))
        #expect(!raw.contains("\nencoding "))
    }

    @Test("rewritten commits are signed when commit.gpgsign is on")
    func signs() throws {
        let (fixture, client) = try mergedHistory()
        defer { withExtendedLifetime(fixture) {} }
        let target = try commit("target", client)
        let signer = fixture.sandbox.path(".git/fake-gpg")
        fixture.sandbox.write(".git/fake-gpg", """
        #!/bin/sh
        cat >/dev/null
        echo '[GNUPG:] SIG_CREATED ' >&2
        printf '%s\\n' '-----BEGIN PGP SIGNATURE-----' 'fake' '-----END PGP SIGNATURE-----'

        """)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: signer)
        try fixture.git.run(["config", "gpg.program", signer])
        try fixture.git.run(["config", "commit.gpgsign", "true"])

        try client.rewordCommit(target, message: "TARGET")

        #expect(try text(fixture, ["cat-file", "commit", "HEAD"]).contains("\ngpgsig "))
    }

    @Test("the oldest commit of a shallow clone is refused")
    func shallow() throws {
        let (origin, _) = try mergedHistory()
        let clone = Sandbox()
        defer { withExtendedLifetime((origin, clone)) {} }
        try origin.git.run(["clone", "-q", "--depth", "1", "file://\(origin.path)", clone.root.path])
        let client = GitClient(directory: clone.root)
        let top = try #require(try client.log().first)

        #expect(throws: GitClientError.self) { try client.rewordCommit(top, message: "TOP") }

        #expect(try client.log().first?.hash == top.hash)
    }
}
