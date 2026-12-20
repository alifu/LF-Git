import Foundation
import LFKit
import LFTestSupport
import Testing

@Suite("Git client: merge preview")
struct GitMergePreviewTests {
    /// `main` and `feature` change line 2 of `c.txt` differently; nothing is merged yet.
    private func diverged() throws -> (GitFixture, GitClient) {
        let fixture = try GitFixture()
        try fixture.makeConflicts([.text("c.txt")])
        try fixture.git.run(["merge", "--abort"])
        return (fixture, GitClient(directory: fixture.directory))
    }

    @Test("a merge that would conflict lists the files and counts, and changes nothing")
    func conflicting() throws {
        let (fixture, client) = try diverged()
        let head = try fixture.git.run(["rev-parse", "HEAD"]).text

        let preview = try client.previewMerge(of: "feature")

        #expect(preview.files == [MergePreview.File(path: "c.txt", kind: .text, conflictCount: 1)])
        #expect(preview.stoppedAt == nil)
        #expect(try fixture.git.run(["rev-parse", "HEAD"]).text == head)
        #expect(try client.status().isClean)
        #expect(try client.operation() == nil)
    }

    @Test("a clean merge has no files")
    func clean() throws {
        let fixture = try GitFixture()
        try fixture.commit("a.txt", "1\n")
        let client = GitClient(directory: fixture.directory)
        try client.createBranch("topic")
        try fixture.commit("b.txt", "topic\n")

        #expect(try client.previewMerge(of: "main").isClean)
    }

    @Test("a binary conflict and a modify/delete conflict have no conflict count")
    func binaryAndDelete() throws {
        let fixture = try GitFixture()
        var deleted = ConflictSpec.text("gone.txt")
        deleted.theirsDeletes = true
        try fixture.makeConflicts([ConflictSpec(path: "bin.dat", base: [0, 1], ours: [0, 2], theirs: [0, 3]), deleted])
        try fixture.git.run(["merge", "--abort"])

        let preview = try GitClient(directory: fixture.directory).previewMerge(of: "feature")

        #expect(preview.files == [
            MergePreview.File(path: "bin.dat", kind: .binary, conflictCount: 0),
            MergePreview.File(path: "gone.txt", kind: .text, conflictCount: 0),
        ])
    }

    @Test("conflicts are counted with the marker size .gitattributes sets")
    func markerSize() throws {
        let fixture = try GitFixture()
        try fixture.commit(".gitattributes", "c.txt conflict-marker-size=20\n")
        try fixture.makeConflicts([.text("c.txt")])
        try fixture.git.run(["merge", "--abort"])

        let preview = try GitClient(directory: fixture.directory).previewMerge(of: "feature")

        #expect(preview.files == [MergePreview.File(path: "c.txt", kind: .text, conflictCount: 1)])
    }

    @Test("a rebase preview stops at the first commit that would conflict")
    func rebase() throws {
        let fixture = try GitFixture()
        try fixture.commit("c.txt", "a\nb\nc\n", message: "base")
        let client = GitClient(directory: fixture.directory)
        try client.createBranch("topic")
        try fixture.commit("new.txt", "1\n", message: "clean one")
        try fixture.commit("c.txt", "a\ntopic\nc\n", message: "clashing one")
        try client.switchBranch("main")
        try fixture.commit("c.txt", "a\nmain\nc\n", message: "main work")
        try client.switchBranch("topic")
        let head = try fixture.git.run(["rev-parse", "HEAD"]).text

        let preview = try client.previewRebase(onto: "main")

        #expect(preview.files == [MergePreview.File(path: "c.txt", kind: .text, conflictCount: 1)])
        #expect(preview.stoppedAt?.hasSuffix("clashing one") == true)
        #expect(try fixture.git.run(["rev-parse", "HEAD"]).text == head)
        #expect(try client.status().isClean)
    }

    @Test("a rebase that replays cleanly has no files")
    func cleanRebase() throws {
        let fixture = try GitFixture()
        try fixture.commit("a.txt", "1\n")
        let client = GitClient(directory: fixture.directory)
        try client.createBranch("topic")
        try fixture.commit("b.txt", "2\n")
        try fixture.commit("b.txt", "3\n")
        try client.switchBranch("main")
        try fixture.commit("d.txt", "4\n")
        try client.switchBranch("topic")

        #expect(try client.previewRebase(onto: "main").isClean)
    }

    @Test("a rebase longer than the limit is not previewed")
    func longRebase() throws {
        let fixture = try GitFixture()
        try fixture.commit("a.txt", "0\n")
        let client = GitClient(directory: fixture.directory)
        try client.createBranch("topic")
        for number in 0...GitClient.previewCommitLimit {
            try fixture.git.run(["commit", "-q", "--allow-empty", "-m", "c\(number)"])
        }
        try client.switchBranch("main")
        try fixture.commit("b.txt", "1\n")
        try client.switchBranch("topic")

        #expect(throws: GitClientError.self) { try client.previewRebase(onto: "main") }
    }

    @Test("a revision that looks like an option is refused")
    func optionLikeName() throws {
        let (_, client) = try diverged()
        #expect(throws: GitClientError.self) { try client.previewMerge(of: "--output=x") }
        #expect(throws: GitClientError.self) { try client.previewRebase(onto: "-x") }
    }
}
