import Foundation
@testable import LFGitCLI
import LFKit
import LFTestSupport
import Testing

/// Talks to the server the way a client does: JSON lines in, JSON lines out.
private struct Client {
    let server: MCPServer

    init(_ fixture: GitFixture) throws {
        server = MCPServer(tools: try MCPTools(directory: fixture.directory))
    }

    func send(_ method: String, _ parameters: [String: Any] = [:]) throws -> [String: Any] {
        let line = String(decoding: try JSONSerialization.data(withJSONObject: ["jsonrpc": "2.0", "id": 1, "method": method, "params": parameters]), as: UTF8.self)
        let reply = try #require(server.handle(line))
        #expect(!reply.contains("\n"))
        return try #require(try JSONSerialization.jsonObject(with: Data(reply.utf8)) as? [String: Any])
    }

    /// The tool's JSON answer, or its error text.
    func call(_ name: String, _ arguments: [String: Any] = [:]) throws -> (value: [String: Any], error: String?) {
        let result = try #require(try send("tools/call", ["name": name, "arguments": arguments])["result"] as? [String: Any])
        let text = try #require((result["content"] as? [[String: Any]])?.first?["text"] as? String)
        if result["isError"] as? Bool == true { return ([:], text) }
        return (try #require(try JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any]), nil)
    }

    func file(_ path: String) throws -> [String: Any] {
        let files = try #require(try call("list_conflicts").value["files"] as? [[String: Any]])
        return try #require(files.first { $0["path"] as? String == path })
    }

    func fileHash(_ path: String) throws -> String {
        try #require(try file(path)["file_hash"] as? String)
    }
}

@Suite("lfgit mcp")
struct MCPTests {
    @Test("the handshake and the tool list; a newer client's probe is refused so it falls back")
    func handshake() throws {
        let fixture = try GitFixture()
        try fixture.commit("a.txt", "1\n")
        let client = try Client(fixture)

        let initialized = try client.send("initialize", ["protocolVersion": "2025-06-18"])["result"] as? [String: Any]
        #expect(initialized?["protocolVersion"] as? String == "2025-06-18")
        let tools = (try client.send("tools/list")["result"] as? [String: Any])?["tools"] as? [[String: Any]]
        #expect(tools?.compactMap { $0["name"] as? String }
            == ["list_conflicts", "get_conflict", "resolve_conflict", "remerge_project", "stage"])
        #expect((try client.send("server/discover")["error"] as? [String: Any])?["code"] as? Int == -32601)
        #expect(client.server.handle(#"{"jsonrpc":"2.0","method":"notifications/initialized"}"#) == nil)
        #expect(client.server.handle("not json")?.contains("-32700") == true)
    }

    @Test("a conflicted repository is resolved end to end: text, CRLF, binary, then staged")
    func endToEnd() throws {
        let fixture = try GitFixture()
        try fixture.makeConflicts([
            ConflictSpec(path: "two.txt", base: "a\nb\nc\nd\ne\nf\ng\n", ours: "A1\nb\nc\nd\ne\nf\nG1\n",
                         theirs: "A2\nb\nc\nd\ne\nf\nG2\n"),
            ConflictSpec(path: "crlf.txt", base: "a\r\nb\r\n", ours: "a\r\nours\r\n", theirs: "a\r\ntheirs\r\n"),
            ConflictSpec(path: "logo.png", base: [0, 1], ours: [0, 2], theirs: [0, 3]),
        ])
        let client = try Client(fixture)

        let first = try client.call("get_conflict", ["path": "two.txt", "index": 0]).value
        #expect(first["current"] as? String == "A1\n")
        #expect(first["incoming"] as? String == "A2\n")
        let oldHash = try #require(first["file_hash"] as? String)

        _ = try client.call("resolve_conflict", ["path": "two.txt", "index": 0, "file_hash": oldHash, "choice": "incoming"])
        // The old hash, and with it the old indexes, are no longer accepted.
        #expect(try client.call("resolve_conflict", ["path": "two.txt", "index": 0, "file_hash": oldHash, "choice": "current"])
            .error?.hasPrefix("stale:") == true)
        #expect(try client.call("stage", ["paths": ["two.txt"]]).error?.hasPrefix("has_markers:") == true)
        _ = try client.call("resolve_conflict", ["path": "two.txt", "index": 0, "file_hash": client.fileHash("two.txt"),
                                                 "choice": "custom", "text": "G1+G2"])
        _ = try client.call("resolve_conflict", ["path": "crlf.txt", "index": 0, "file_hash": client.fileHash("crlf.txt"),
                                                 "choice": "custom", "text": "one\ntwo"])
        _ = try client.call("resolve_conflict", ["path": "logo.png", "file_hash": client.fileHash("logo.png"), "choice": "incoming"])
        let staged = try client.call("stage", ["paths": ["two.txt", "crlf.txt", "logo.png"]]).value

        #expect((staged["files"] as? [Any])?.isEmpty == true)
        #expect(fixture.read("two.txt") == "A2\nb\nc\nd\ne\nf\nG1+G2\n")
        #expect(fixture.read("crlf.txt") == "a\r\none\r\ntwo\r\n")
        #expect(fixture.sandbox.read(fixture.sandbox.path("logo.png")) == [0, 3])
    }

    @Test("paths outside the conflicted files, symlinks and unresolved files are refused")
    func confinement() throws {
        let fixture = try GitFixture()
        var deleted = ConflictSpec.text("gone.txt")
        deleted.theirsDeletes = true
        try fixture.makeConflicts([.text("a.txt"), deleted])
        let client = try Client(fixture)
        for path in ["../a.txt", "/etc/hosts", ".git/config", "nope.txt"] {
            #expect(try client.call("get_conflict", ["path": path, "index": 0]).error?.hasPrefix("not_conflicted:") == true, "\(path)")
        }
        #expect(try client.call("stage", ["paths": ["gone.txt"]]).error?.hasPrefix("not_resolved:") == true)
        #expect(try client.file("gone.txt")["type"] as? String == "modify_delete")
        #expect(try client.call("resolve_conflict", ["path": "gone.txt", "file_hash": "x", "choice": "current"])
            .error?.hasPrefix("unsupported:") == true)

        let outside = Sandbox()
        let target = outside.write("secret.txt", "<<<<<<< a\nx\n=======\ny\n>>>>>>> b\n")
        try FileManager.default.removeItem(atPath: fixture.sandbox.path("a.txt"))
        try FileManager.default.createSymbolicLink(atPath: fixture.sandbox.path("a.txt"), withDestinationPath: target)
        #expect(try client.call("get_conflict", ["path": "a.txt", "index": 0]).error?.hasPrefix("unsupported:") == true)
        withExtendedLifetime(outside) {}
    }

    @Test("after the merge is redone, an earlier resolution does not let a file be staged")
    func redoneMerge() throws {
        let fixture = try GitFixture()
        try fixture.makeConflicts([.text("a.txt")])
        let client = try Client(fixture)
        _ = try client.call("resolve_conflict", ["path": "a.txt", "index": 0, "file_hash": client.fileHash("a.txt"),
                                                 "choice": "incoming"])
        try fixture.git.run(["merge", "--abort"])
        try fixture.git.run(["merge", "feature"], allowedStatuses: [1])

        #expect(try client.call("stage", ["paths": ["a.txt"]]).error?.hasPrefix("not_resolved:") == true)
    }

    @Test("booleans and numbers are not mixed up, and a request without a method is refused")
    func strictArguments() throws {
        let fixture = try GitFixture()
        try fixture.makeConflicts([.text("a.txt")])
        let client = try Client(fixture)

        #expect(try client.call("get_conflict", ["path": "a.txt", "index": true]).error?.hasPrefix("invalid_argument:") == true)
        #expect(client.server.handle(#"{"jsonrpc":"2.0","id":4}"#)?.contains("-32600") == true)
        #expect(client.server.handle(#"{"jsonrpc":"2.0","id":4,"result":{}}"#) == nil)
    }

    @Test("custom text may not bring conflict markers back")
    func markers() throws {
        let fixture = try GitFixture()
        try fixture.makeConflicts([.text("a.txt")])
        let client = try Client(fixture)

        let error = try client.call("resolve_conflict", ["path": "a.txt", "index": 0, "file_hash": client.fileHash("a.txt"),
                                                         "choice": "custom", "text": "<<<<<<< HEAD"]).error

        #expect(error?.hasPrefix("invalid_text:") == true)
    }
}
