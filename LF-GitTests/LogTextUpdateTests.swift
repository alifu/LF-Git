import Testing
@testable import LF_Git

@Suite("Log text updates")
struct LogTextUpdateTests {
    private func update(_ shown: String, _ new: String, sameSource: Bool = true) -> LogTextUpdate {
        LogTextUpdate.from(shownBytes: shown.utf8.count, shownSource: "1", to: new, source: sameSource ? "1" : "2")
    }

    @Test("more output from the same source is appended, not redrawn")
    func appends() {
        #expect(update("one\n", "one\ntwo\n") == .append("two\n"))
    }

    @Test("text made of several bytes per character is cut in the right place")
    func unicode() {
        #expect(update("✔︎ lint — ok\n", "✔︎ lint — ok\n✔︎ tests\n") == .append("✔︎ tests\n"))
    }

    @Test("unchanged text does nothing")
    func unchanged() {
        #expect(update("one\n", "one\n") == .none)
    }

    @Test("another source, or shorter text, replaces everything")
    func replaces() {
        #expect(update("one\n", "other run, much longer\n", sameSource: false) == .replace("other run, much longer\n"))
        #expect(update("one\ntwo\n", "one\n") == .replace("one\n"))
    }
}
