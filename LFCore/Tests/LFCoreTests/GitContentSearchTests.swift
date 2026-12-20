import Foundation
import LFKit
import LFTestSupport
import Testing

@Suite("Git client: search commits by content")
struct GitContentSearchTests {
    /// The fixture is returned too: its folder is deleted when it goes away.
    private func history() throws -> (GitFixture, GitClient) {
        let fixture = try GitFixture()
        try fixture.commit("a.txt", "let answer = 1\n", message: "add")
        try fixture.commit("a.txt", "let answer = 2\n", message: "change value")
        try fixture.commit("b.txt", "other\n", message: "unrelated")
        return (fixture, GitClient(directory: fixture.directory))
    }

    @Test("-S finds the commits where the number of occurrences changed")
    func pickaxe() throws {
        let (fixture, client) = try history()
        defer { withExtendedLifetime(fixture) {} }
        let found = try client.log(filter: GitLogFilter(changedText: "answer"))
        #expect(found.map(\.subject) == ["add"])
    }

    @Test("-G finds the commits whose changed lines match a pattern")
    func pattern() throws {
        let (fixture, client) = try history()
        defer { withExtendedLifetime(fixture) {} }
        let found = try client.log(filter: GitLogFilter(changedPattern: "ans.er = [0-9]"))
        #expect(found.map(\.subject) == ["change value", "add"])
    }

    @Test("text that looks like an option is only text")
    func optionLike() throws {
        let (fixture, client) = try history()
        defer { withExtendedLifetime(fixture) {} }
        #expect(try client.log(filter: GitLogFilter(changedText: "--all")).isEmpty)
    }
}
