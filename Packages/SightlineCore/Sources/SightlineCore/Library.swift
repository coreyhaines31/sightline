import Foundation

public struct Script: Codable, Identifiable, Hashable, Sendable {
    public let id: UUID
    /// What the speaker calls it. Nil uses the first line.
    public var name: String?
    public var text: String
    public let created: Date
    public var modified: Date
    /// Where the speaker last stopped, so they can pick up from there.
    public var stoppedAt: Int?

    public init(id: UUID = UUID(), name: String? = nil, text: String = "", created: Date = .now, stoppedAt: Int? = nil) {
        self.id = id
        self.name = name
        self.text = text
        self.created = created
        modified = created
        self.stoppedAt = stoppedAt
    }

    public var title: String {
        if let name { return name }
        let line = text.split(whereSeparator: \.isNewline)
            .map { $0.drop { $0 == "#" }.trimmingCharacters(in: .whitespaces) }
            .first { !$0.isEmpty }
        return line ?? "Untitled script"
    }

    /// An empty name goes back to using the first line.
    public mutating func rename(_ newName: String) {
        let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        name = trimmed.isEmpty ? nil : trimmed
    }
}

/// Scripts and sessions on disk, one file each, so the app and the `sightline` command can both write.
public struct Library: Sendable {
    public let directory: URL

    public static var standard: Library {
        let override = ProcessInfo.processInfo.environment["SIGHTLINE_SUPPORT_DIR"].map { URL(filePath: $0) }
        return Library(directory: override ?? .applicationSupportDirectory.appending(path: "Sightline"))
    }

    public init(directory: URL) {
        self.directory = directory
    }

    public var scriptsDirectory: URL { directory.appending(path: "Scripts") }
    public var sessionsDirectory: URL { directory.appending(path: "Sessions") }

    /// Newest first. Files that can't be read are left alone and skipped.
    public func scripts() -> [Script] {
        load(Script.self, from: scriptsDirectory).sorted { ($0.created, $0.id.uuidString) > ($1.created, $1.id.uuidString) }
    }

    public func sessions() -> [Session] {
        load(Session.self, from: sessionsDirectory).sorted { $0.date > $1.date }
    }

    public func save(_ script: Script) throws { try write(script, id: script.id, to: scriptsDirectory) }
    public func save(_ session: Session) throws { try write(session, id: session.id, to: sessionsDirectory) }
    public func delete(_ script: Script) throws { try remove(script.id, from: scriptsDirectory) }
    public func delete(_ session: Session) throws { try remove(session.id, from: sessionsDirectory) }

    /// Version 0.1 kept every script in one file.
    public func importOldScripts() throws {
        struct Old: Decodable {
            let id: UUID
            let text: String
        }
        let file = directory.appending(path: "scripts.json")
        guard let data = try? Data(contentsOf: file),
              let old = try? JSONDecoder().decode([Old].self, from: data) else { return }
        for (index, script) in old.enumerated() where !script.text.isEmpty {
            try save(Script(id: script.id, text: script.text, created: .now.addingTimeInterval(-Double(index))))
        }
        try FileManager.default.moveItem(at: file, to: directory.appending(path: "scripts-0.1.json"))
    }

    private func load<Value: Decodable>(_ type: Value.Type, from folder: URL) -> [Value] {
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        return files.filter { $0.pathExtension == "json" }.compactMap { file in
            (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode(type, from: $0) }
        }
    }

    private func write(_ value: some Encodable, id: UUID, to folder: URL) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try JSONEncoder().encode(value).write(to: folder.appending(path: "\(id.uuidString).json"), options: .atomic)
    }

    private func remove(_ id: UUID, from folder: URL) throws {
        let file = folder.appending(path: "\(id.uuidString).json")
        guard FileManager.default.fileExists(atPath: file.path) else { return }
        try FileManager.default.removeItem(at: file)
    }
}
