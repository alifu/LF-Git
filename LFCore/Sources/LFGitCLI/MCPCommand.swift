import ArgumentParser
import Foundation
import LFKit

public struct MCPCommand: ParsableCommand {
    public static let configuration = CommandConfiguration(
        commandName: "mcp",
        abstract: "Serve this repository's conflicts to an AI agent over the Model Context Protocol (stdio).",
        discussion: "Tools: list_conflicts, get_conflict, resolve_conflict, remerge_project, stage. "
            + "There is no tool to push, reset, rebase or commit."
    )

    @OptionGroup public var global: GlobalOptions

    public init() {}

    public func run() throws {
        let server = MCPServer(tools: try MCPTools(directory: global.workingDirectory))
        while let line = Swift.readLine() {
            guard let reply = server.handle(line) else { continue }
            FileHandle.standardOutput.write(Data((reply + "\n").utf8))
        }
    }
}

/// JSON-RPC 2.0, one message per line, for the handshake revisions of the protocol. Newer clients probe
/// with `server/discover`, get "method not found" and fall back to `initialize`.
struct MCPServer {
    static let protocolVersions = ["2025-11-25", "2025-06-18", "2025-03-26", "2024-11-05"]
    static let maxLineBytes = 2 * 1024 * 1024

    let tools: MCPTools

    /// The reply to one line, or nil for a notification.
    func handle(_ line: String) -> String? {
        guard line.utf8.count <= Self.maxLineBytes else { return error(NSNull(), -32600, "Request is too large.") }
        guard let message = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any] else {
            return error(NSNull(), -32700, "Parse error.")
        }
        guard let method = message["method"] as? String else {
            // A response to us needs no answer; anything else without a method is a broken request.
            guard message["result"] == nil, message["error"] == nil, let id = message["id"] else { return nil }
            return error(id, -32600, "Invalid request.")
        }
        guard let id = message["id"] else { return nil }
        let parameters = message["params"] as? [String: Any] ?? [:]
        switch method {
        case "initialize":
            let asked = parameters["protocolVersion"] as? String ?? ""
            return reply(id, [
                "protocolVersion": Self.protocolVersions.contains(asked) ? asked : Self.protocolVersions[0],
                "capabilities": ["tools": [String: Any]()],
                "serverInfo": ["name": "lfgit", "version": LFKitInfo.version],
            ])
        case "ping": return reply(id, [:])
        case "tools/list": return reply(id, ["tools": MCPTools.definitions])
        case "tools/call": return call(id, parameters)
        default: return error(id, -32601, "Method not found.")
        }
    }

    private func call(_ id: Any, _ parameters: [String: Any]) -> String {
        let name = parameters["name"] as? String ?? ""
        func result(_ text: String, isError: Bool) -> String {
            reply(id, ["content": [["type": "text", "text": text]], "isError": isError])
        }
        do {
            guard let value = try tools.call(name, parameters["arguments"] as? [String: Any] ?? [:]) else {
                return error(id, -32602, "Unknown tool.")
            }
            return result(Self.encode(value), isError: false)
        } catch let failure as MCPToolError {
            return result("\(failure.code): \(failure.message)", isError: true)
        } catch {
            return result("failed: \(error)", isError: true)
        }
    }

    private func reply(_ id: Any, _ result: [String: Any]) -> String {
        Self.encode(["jsonrpc": "2.0", "id": id, "result": result])
    }

    private func error(_ id: Any, _ code: Int, _ message: String) -> String {
        Self.encode(["jsonrpc": "2.0", "id": id, "error": ["code": code, "message": message]])
    }

    /// One line: the encoder escapes every line break inside strings.
    private static func encode(_ value: [String: Any]) -> String {
        let data = (try? JSONSerialization.data(withJSONObject: value, options: [.sortedKeys, .withoutEscapingSlashes]))
        return data.map { String(decoding: $0, as: UTF8.self) } ?? #"{"jsonrpc":"2.0","id":null,"error":{"code":-32603,"message":"Internal error."}}"#
    }
}
