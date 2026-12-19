import Foundation
import LFKit
import Testing
@testable import LF_Git

@Suite("Merge preview text")
struct MergePreviewTextTests {
    @Test("a clean preview says so")
    func clean() {
        #expect(MergePreviewText.summary(of: MergePreview(files: [])) == "Dry run: no conflicts expected.")
    }

    @Test("files are listed with their conflict counts")
    func conflicts() {
        let preview = MergePreview(files: [
            MergePreview.File(path: "a.txt", kind: .text, conflictCount: 2),
            MergePreview.File(path: "i.png", kind: .binary, conflictCount: 0),
        ])

        #expect(MergePreviewText.summary(of: preview) == "Dry run: 2 files would conflict.\n• a.txt: 2 conflicts\n• i.png (binary)")
    }

    @Test("a long list is cut, and a rebase names the commit it stops at")
    func longRebase() {
        let files = (1...10).map { MergePreview.File(path: "f\($0)", kind: .text, conflictCount: 1) }

        let text = MergePreviewText.summary(of: MergePreview(files: files, stoppedAt: "abc1234 change"))

        #expect(text.hasPrefix("Dry run: stops at abc1234 change with conflicts in 10 files"))
        #expect(text.hasSuffix("… and 2 more"))
    }

    @Test("a preview that fails explains why instead of throwing")
    func failure() async {
        let text = await MergePreviewText.describe { throw GitClientError.unsupported("too old") }

        #expect(text == "Conflicts could not be checked: too old")
    }
}

@MainActor
@Suite("Merge preview translation")
struct MergePreviewTranslationTests {
    @Test("every fragment of the preview has Indonesian text",
          arguments: [" (binary)", ": %lld conflict", ": %lld conflicts", "… and %lld more"])
    func fragment(key: String) throws {
        let path = try #require(Bundle.main.path(forResource: "id", ofType: "lproj"))
        let indonesian = try #require(Bundle(path: path))

        #expect(indonesian.localizedString(forKey: key, value: "missing", table: nil) != "missing")
    }
}

@Suite("History search fields")
struct HistoryFilterFieldTests {
    @Test("each field fills its own part of the log filter")
    func filters() {
        typealias Field = HistorySidebar.FilterField
        #expect(Field.message.filter(for: "x") == GitLogFilter(message: "x"))
        #expect(Field.author.filter(for: "x") == GitLogFilter(author: "x"))
        #expect(Field.path.filter(for: "x") == GitLogFilter(path: "x", followRenames: true))
        #expect(Field.changedText.filter(for: "x") == GitLogFilter(changedText: "x"))
        #expect(Field.changedPattern.filter(for: "x") == GitLogFilter(changedPattern: "x"))
        #expect(Field.changedText.filter(for: "  ").isEmpty)
    }
}
