import Foundation

/// One conflict git's `rerere` remembers: the next time the same conflict appears, it is resolved the same way.
public struct RecordedResolution: Sendable, Equatable, Identifiable {
    /// Name of the entry under `rr-cache`.
    public let id: String
    public let date: Date
    /// False while the conflict that created the entry is still unresolved.
    public let isResolved: Bool
    /// The start of the first conflict, to recognise it by (rerere does not record the file name).
    public let excerpt: String
}

extension GitClient {
    private static let excerptLines = 12
    private static let excerptColumns = 200
    private static let rerereKey = "rerere.enabled"

    /// Whether git records resolutions here. Unset means "yes if it has recorded before", as git does.
    public func recordsResolutions() throws -> Bool {
        let result = try git.run(["config", "--type=bool", "--get", Self.rerereKey], allowedStatuses: [0, 1])
        if result.status == 0 { return result.text == "true" }
        return FileManager.default.fileExists(atPath: try resolutionCache().path)
    }

    /// Set for this repository only.
    public func setRecordsResolutions(_ enabled: Bool) throws {
        try git.run(["config", "--local", Self.rerereKey, enabled ? "true" : "false"])
    }

    /// Newest first.
    public func recordedResolutions() throws -> [RecordedResolution] {
        let cache = try resolutionCache()
        let files = FileManager.default
        guard files.fileExists(atPath: cache.path) else { return [] }
        return try files.contentsOfDirectory(atPath: cache.path).compactMap { name -> RecordedResolution? in
            let entry = cache.appendingPathComponent(name)
            // A second conflict with the same id is stored as `preimage.1`, `postimage.1` and so on.
            let parts = (try? files.contentsOfDirectory(atPath: entry.path))?.sorted() ?? []
            guard let first = parts.first(where: { $0.hasPrefix("preimage") }) else { return nil }
            let preimage = entry.appendingPathComponent(first)
            guard let attributes = try? files.attributesOfItem(atPath: preimage.path),
                  let date = attributes[.modificationDate] as? Date else { return nil }
            return RecordedResolution(
                id: name, date: date,
                isResolved: parts.contains { $0.hasPrefix("postimage") },
                excerpt: Self.excerpt(of: preimage))
        }
        .sorted { ($0.date, $1.id) > ($1.date, $0.id) }
    }

    /// Deletes one entry, so the conflict has to be resolved by hand next time.
    public func forgetResolution(_ id: String) throws {
        // The id becomes part of a path that is deleted: only a hash name is accepted.
        guard !id.isEmpty, id.allSatisfy(\.isHexDigit) else {
            throw GitClientError.unsupported("'\(id)' is not a recorded resolution.")
        }
        try FileManager.default.removeItem(at: try resolutionCache().appendingPathComponent(id))
    }

    private func resolutionCache() throws -> URL {
        let path = try git.run(["rev-parse", "--git-path", "rr-cache"]).text
        return URL(fileURLWithPath: path, relativeTo: git.directory).standardizedFileURL
    }

    private static func excerpt(of file: URL) -> String {
        guard let data = try? Data(contentsOf: file, options: .mappedIfSafe),
              let start = data.range(of: Data("<<<<<<<".utf8))?.lowerBound else { return "" }
        let head = data[start...].prefix(excerptLines * excerptColumns)
        return String(decoding: head, as: UTF8.self)
            .split(separator: "\n", omittingEmptySubsequences: false)
            .prefix(excerptLines)
            .map { String($0.prefix(excerptColumns)) }
            .joined(separator: "\n")
    }
}
