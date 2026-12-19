import Foundation
import LFKit
import LFTestSupport
import Testing

/// git-lfs itself is not needed: a stand-in script records what it was asked and answers with canned JSON.
@Suite("Git LFS")
struct GitLFSTests {
    private func lfs(_ script: String) throws -> (GitFixture, GitLFS) {
        let fixture = try GitFixture()
        let tool = fixture.sandbox.write(".git/fake/git-lfs", "#!/bin/sh\necho \"$@\" >> \"$(dirname \"$0\")/calls\"\n\(script)\n")
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: tool)
        let path = fixture.directory.appendingPathComponent(".git/fake").path + ":/usr/bin:/bin:/opt/homebrew/bin"
        return (fixture, GitLFS(directory: fixture.directory, environment: ["PATH": path]))
    }

    @Test("locks are split by the server, cleaned, and unsafe paths dropped")
    func locks() throws {
        let (fixture, lfs) = try lfs(#"""
        cat <<'JSON'
        {"ours":[{"id":"1","path":"a.psd","owner":{"name":"me"}}],
         "theirs":[{"id":"2","path":"art/b.psd","owner":{"name":"bo\u202e"}},
                   {"id":"3","path":"../../x","owner":{"name":"evil"}},{"id":"4","path":"/etc/x","owner":{"name":"evil"}}]}
        JSON
        """#)
        defer { withExtendedLifetime(fixture) {} }

        #expect(try lfs.locks() == [
            LFSLock(id: "1", path: "a.psd", owner: "me", isMine: true),
            LFSLock(id: "2", path: "art/b.psd", owner: "bo", isMine: false),
        ])
    }

    @Test("files report whether their content is downloaded")
    func files() throws {
        let (fixture, lfs) = try lfs(#"echo '{"files":[{"name":"a.psd","size":12,"checkout":true},{"name":"b.psd","size":3}]}'"#)
        defer { withExtendedLifetime(fixture) {} }

        #expect(try lfs.files() == [LFSFile(path: "a.psd", size: 12, isDownloaded: true),
                                    LFSFile(path: "b.psd", size: 3, isDownloaded: false)])
    }

    @Test("paths are passed after --, force only when asked, and option-like input is refused")
    func commands() throws {
        let (fixture, lfs) = try lfs("")
        defer { withExtendedLifetime(fixture) {} }

        try lfs.track("*.psd")
        try lfs.lock("-odd name.psd")
        try lfs.unlock("a.psd")
        try lfs.unlock("a.psd", force: true)

        #expect(fixture.read(".git/fake/calls") == "track -- *.psd\nlock -- -odd name.psd\nunlock -- a.psd\nunlock --force -- a.psd\n")
        #expect(throws: GitClientError.self) { try lfs.track("--lockable") }
        #expect(throws: GitClientError.self) { try lfs.track("a\nb") }
        #expect(throws: GitClientError.self) { try lfs.unlock("../a") }
    }

    @Test("a tool that fails or is missing is reported as not installed")
    func missing() throws {
        let (fixture, lfs) = try lfs("exit 1")
        defer { withExtendedLifetime(fixture) {} }

        #expect(!lfs.isInstalled())
        #expect(!lfs.isUsed())
        // In a subfolder and not committed yet, as right after "Track".
        fixture.sandbox.write("art/.gitattributes", "*.psd filter=lfs diff=lfs merge=lfs -text\n")
        #expect(lfs.isUsed())
    }
}
