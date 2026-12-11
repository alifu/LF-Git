import Testing
@testable import LF_Git

@Suite("Error text")
struct ErrorTextTests {
    private static let limit = ErrorText.headLimit + ErrorText.tailLimit

    @Test("short text, and text exactly at the limit, is left alone")
    func short() {
        #expect(ErrorText.shortened("git push failed") == "git push failed")
        let full = String(repeating: "a", count: Self.limit)
        #expect(ErrorText.shortened(full) == full)
    }

    @Test("huge text keeps its start and its end, and says how much is left out")
    func huge() {
        let text = "START" + String(repeating: "x", count: Self.limit * 3) + "THE ACTUAL ERROR"

        let shown = ErrorText.shortened(text)

        #expect(shown.hasPrefix("START"))
        #expect(shown.hasSuffix("THE ACTUAL ERROR"))
        #expect(shown.contains("\(text.count - Self.limit) characters left out"))
        #expect(shown.count < Self.limit + 200)
    }
}
