import Foundation
import LFKit
import LFTestSupport
import Testing

@Suite("Git client: recorded resolutions")
struct GitRerereTests {
    @Test("recording is off until it is switched on for the repository")
    func toggle() throws {
        let fixture = try GitFixture()
        try fixture.commit("a.txt", "1\n")
        let client = GitClient(directory: fixture.directory)
        #expect(try client.recordsResolutions() == false)

        try client.setRecordsResolutions(true)
        #expect(try client.recordsResolutions())

        try client.setRecordsResolutions(false)
        #expect(try client.recordsResolutions() == false)
    }

    @Test("a resolved conflict is listed and can be forgotten")
    func listAndForget() throws {
        let fixture = try GitFixture()
        try fixture.git.run(["config", "rerere.enabled", "true"])
        try fixture.makeConflicts([.text("c.txt")])
        let client = GitClient(directory: fixture.directory)

        let pending = try client.recordedResolutions()
        #expect(pending.map(\.isResolved) == [false])

        fixture.sandbox.write("c.txt", "a\nboth\nc\n")
        try fixture.commitAll("merged")

        let recorded = try client.recordedResolutions()
        #expect(recorded.map(\.isResolved) == [true])
        #expect(recorded.first?.excerpt.contains("b-ours") == true)

        try client.forgetResolution(try #require(recorded.first?.id))
        #expect(try client.recordedResolutions().isEmpty)
    }

    @Test("an entry that only has numbered variants is listed")
    func numberedVariant() throws {
        let fixture = try GitFixture()
        try fixture.commit("a.txt", "1\n")
        fixture.sandbox.write(".git/rr-cache/abc123/preimage.1", "<<<<<<<\none\n=======\ntwo\n>>>>>>>\n")
        fixture.sandbox.write(".git/rr-cache/abc123/postimage.1", "both\n")

        let recorded = try GitClient(directory: fixture.directory).recordedResolutions()

        #expect(recorded.map(\.id) == ["abc123"])
        #expect(recorded.map(\.isResolved) == [true])
    }

    @Test("an id that is not a hash is refused")
    func badID() throws {
        let fixture = try GitFixture()
        try fixture.commit("a.txt", "1\n")
        let client = GitClient(directory: fixture.directory)

        #expect(throws: GitClientError.self) { try client.forgetResolution("../..") }
        #expect(throws: GitClientError.self) { try client.forgetResolution("") }
        #expect(try client.log().count == 1)
    }
}
