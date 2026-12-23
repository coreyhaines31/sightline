import AppKit
import Observation
import SightlineCore

/// The scripts and sessions the app shows, kept in step with the files the `sightline` command also writes.
@MainActor @Observable
final class ScriptLibrary {
    private(set) var scripts: [Script] = []
    private(set) var sessions: [Session] = []
    private(set) var problem: String?

    private let files: Library
    private var watcher: (any DispatchSourceFileSystemObject)?

    init(files: Library = .standard) {
        self.files = files
        attempt("Your earlier scripts couldn’t be brought over") { try files.importOldScripts() }
        attempt("Your scripts can’t be saved") {
            try FileManager.default.createDirectory(at: files.scriptsDirectory, withIntermediateDirectories: true)
        }
        sessions = files.sessions()
        reload()
        if scripts.isEmpty { add(text: Self.sample) }
        watch()
    }

    @discardableResult
    func add(name: String? = nil, text: String = "") -> Script {
        let script = Script(name: name, text: text)
        scripts.insert(script, at: 0)
        if !text.isEmpty { save(script) }
        return script
    }

    func update(_ id: Script.ID, _ change: (inout Script) -> Void) {
        guard let index = scripts.firstIndex(where: { $0.id == id }) else { return }
        var script = scripts[index]
        change(&script)
        guard script != scripts[index] else { return }
        if script.text != scripts[index].text { script.modified = .now }
        scripts[index] = script
        save(script)
    }

    func delete(_ script: Script) {
        scripts.removeAll { $0.id == script.id }
        attempt("The script couldn’t be deleted") { try files.delete(script) }
        for session in sessions where session.scriptID == script.id { delete(session) }
        if scripts.isEmpty { add() }
    }

    func sessions(for script: Script.ID) -> [Session] { sessions.filter { $0.scriptID == script } }

    func save(_ session: Session) {
        if let index = sessions.firstIndex(where: { $0.id == session.id }) {
            sessions[index] = session
        } else {
            sessions.insert(session, at: 0)
        }
        attempt("The cut list couldn’t be saved") { try files.save(session) }
    }

    func delete(_ session: Session) {
        sessions.removeAll { $0.id == session.id }
        attempt("The session couldn’t be deleted") { try files.delete(session) }
    }

    /// Adds text, Markdown, Word and rich text files. Returns the last one added.
    @discardableResult
    func importFiles(_ urls: [URL]) -> Script? {
        var opened: [(name: String, text: String)] = []
        problem = nil
        for url in urls {
            attempt("“\(url.lastPathComponent)” couldn’t be opened") {
                let isPlain = ["txt", "md", "markdown", "text"].contains(url.pathExtension.lowercased())
                let text = try isPlain
                    ? String(contentsOf: url, encoding: .utf8)
                    : NSAttributedString(url: url, options: [:], documentAttributes: nil).string
                opened.append((
                    url.deletingPathExtension().lastPathComponent, text.trimmingCharacters(in: .whitespacesAndNewlines)
                ))
            }
        }
        let unopened = problem
        let added = opened.map { add(name: $0.name, text: $0.text) }
        problem = problem ?? unopened
        return added.last
    }

    private func save(_ script: Script) {
        problem = nil
        attempt("Your script couldn’t be saved") { try files.save(script) }
    }

    private func attempt(_ message: String, _ work: () throws -> Void) {
        do {
            try work()
        } catch {
            problem = "\(message): \(error.localizedDescription)"
        }
    }

    private func reload() {
        let saved = files.scripts()
        // New scripts aren't written until they have text.
        let blank = scripts.filter { script in script.text.isEmpty && !saved.contains { $0.id == script.id } }
        let next = (blank + saved).sorted { $0.created > $1.created }
        if next != scripts { scripts = next }
    }

    private func watch() {
        let descriptor = open(files.scriptsDirectory.path, O_EVTONLY)
        guard descriptor >= 0 else { return }
        let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: descriptor, eventMask: .write, queue: .main)
        source.setEventHandler { [weak self] in
            MainActor.assumeIsolated { self?.reload() }
        }
        source.setCancelHandler { close(descriptor) }
        source.resume()
        watcher = source
    }

    /// The first script teaches the app by being read aloud.
    private static let sample = """
        # Start here
        Press Start, then read this out loud. The words light up as you say them, so you can slow down, \
        speed up, or stop to think. It waits for you.

        # When you flub a line
        Just say prompter back, and read the line again. [Try it now.] You can also go back with your \
        foot pedal, or click any word on this screen.

        # When you're done
        Press Stop, then open Cuts. You'll see where the last good read of every line is in your \
        recording, so you can skip straight past the flubs.
        """
}
