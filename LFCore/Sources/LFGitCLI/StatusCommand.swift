import ArgumentParser
import Foundation
import LFKit

func plural(_ count: Int, _ noun: String) -> String {
    "\(count) \(noun)\(count == 1 ? "" : "s")"
}

func finish(_ code: Int32) throws {
    if code != 0 {
        throw ExitCode(code)
    }
}

public struct StatusCommand: ParsableCommand {
    public static let configuration = CommandConfiguration(
        commandName: "status",
        abstract: "List conflicted files with their type and number of conflicts."
    )

    @OptionGroup public var global: GlobalOptions

    @Flag(help: "Print the conflicted files as JSON, for scripts and agents.")
    var json = false

    public init() {}

    enum Kind {
        case project(conflicts: Int)
        case text(conflicts: Int)
        case binary
        case unreadable(String)
    }

    public func run() throws {
        try finish(execute(console: StandardConsole()))
    }

    public func execute(console: Console) throws -> Int32 {
        let git = global.git
        let root = try git.repositoryRoot()
        let paths = try Git(directory: root).conflictedPaths()
        if json {
            console.line(try Self.json(Self.entries(paths, root: root, git: git)))
            return 0
        }
        guard !paths.isEmpty else {
            console.line("No conflicted files.")
            return 0
        }
        console.line(plural(paths.count, "conflicted file"))
        let rows = paths.map { (path: $0, kind: Self.describe(root.appendingPathComponent($0).path, git: git)) }
        let width = rows.map(\.path.count).max() ?? 0
        for row in rows {
            console.line(format(row.path, kind: row.kind, width: width, palette: console.palette,
                                size: fileSize(root.appendingPathComponent(row.path).path)))
        }
        if rows.contains(where: { if case .project = $0.kind { true } else { false } }) {
            console.line("\nRun `lfgit remerge` to merge Xcode project files object by object.")
        }
        return 0
    }

    /// One conflicted file as scripts see it.
    struct Entry: Encodable {
        let path: String
        /// `text`, `pbxproj`, `binary` or `unreadable`.
        let type: String
        /// Absent for binary and unreadable files.
        let conflicts: Int?
    }

    static func entries(_ paths: [String], root: URL, git: Git) -> [Entry] {
        paths.map { path in
            switch describe(root.appendingPathComponent(path).path, git: git) {
            case .project(let count): Entry(path: path, type: "pbxproj", conflicts: count)
            case .text(let count): Entry(path: path, type: "text", conflicts: count)
            case .binary: Entry(path: path, type: "binary", conflicts: nil)
            case .unreadable: Entry(path: path, type: "unreadable", conflicts: nil)
            }
        }
    }

    static func json(_ entries: [Entry]) throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return String(decoding: try encoder.encode(["files": entries]), as: UTF8.self)
    }

    static func describe(_ absolutePath: String, git: Git) -> Kind {
        do {
            if try LFFileProbe(path: absolutePath).kind == .binary {
                return .binary
            }
            let document = try LFDocument(path: absolutePath, markerSize: git.markerSize(forPath: absolutePath))
            let conflicts = document.info.conflictCount
            return MergeStrategy.forPath(absolutePath) == .pbxproj ? .project(conflicts: conflicts) : .text(conflicts: conflicts)
        } catch {
            return .unreadable("\(error)")
        }
    }

    private func fileSize(_ path: String) -> String {
        let bytes = (try? FileManager.default.attributesOfItem(atPath: path)[.size] as? Int64) ?? nil
        return bytes.map { ByteCountFormatter.string(fromByteCount: $0, countStyle: .file) } ?? "-"
    }

    private func format(_ path: String, kind: Kind, width: Int, palette: TerminalPalette?, size: String) -> String {
        let padded = path.padding(toLength: width, withPad: " ", startingAt: 0)
        func tint(_ text: String, _ color: TerminalPalette.RGB?) -> String {
            guard let palette, let color else { return text }
            return palette.paint(text, color)
        }
        switch kind {
        case .project(let conflicts), .text(let conflicts):
            let type = if case .project = kind { "pbxproj" } else { "text   " }
            let note = conflicts == 0 ? "no markers" : plural(conflicts, "conflict")
            return "  U  \(padded)  \(type) \(tint(note, conflicts == 0 ? palette?.muted : palette?.danger))  \(size)"
        case .binary:
            return "  U  \(padded)  \(tint("binary", palette?.muted))  \(size)"
        case .unreadable(let reason):
            return "  U  \(padded)  \(tint("unreadable: \(reason)", palette?.danger))"
        }
    }
}
