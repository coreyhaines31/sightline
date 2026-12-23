import Foundation
import SightlineCore

// `sightline`: adds scripts and reads cut lists from Terminal. It works on the same files as the app,
// so a script added here shows up in the app right away.

let usage = """
    Usage: sightline <command>

      add [FILE]        Add a script from a text or Markdown file, or from standard input
          --title NAME  what to call it (default: the file's name, or the script's first line)
      list              Your scripts, newest first
      show SCRIPT       Print a script's text
      update SCRIPT [FILE]   Replace a script's text, and its name with --title
      cuts [SCRIPT]     Where the last good read of each line is in your latest recording
          --csv         as a spreadsheet
          --chapters    as YouTube chapters, from the script's # headings

    SCRIPT is a title, the start of one, or an ID. Add --json to add, list, show, or cuts.
    In a script, "# Name" starts a section and [brackets] are notes you don't say.

    """

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data((message + "\n").utf8))
    exit(1)
}

func printJSON(_ value: some Encodable) {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
    encoder.dateEncodingStrategy = .iso8601
    guard let data = try? encoder.encode(value), let json = String(data: data, encoding: .utf8) else {
        fail("Couldn't write JSON.")
    }
    print(json)
}

struct Summary: Encodable {
    let id: UUID
    let title: String
    let words: Int
    let seconds: Int
    let created: Date
    var text: String?

    init(_ script: Script, withText: Bool = false) {
        id = script.id
        title = script.title
        words = ScriptText(script.text).words.count
        seconds = Int(Pace.seconds(forWords: words))
        created = script.created
        text = withText ? script.text : nil
    }
}

struct Cuts: Encodable {
    struct Chapter: Encodable {
        let title: String
        let start: Double
    }

    let script: String
    let recorded: Date
    let clips: [CutList.Clip]
    let missed: [String]
    let chapters: [Chapter]
}

let library = Library.standard
var arguments = Array(CommandLine.arguments.dropFirst())
var title: String?
if let index = arguments.firstIndex(of: "--title") {
    guard index + 1 < arguments.count else { fail("--title needs a name after it.") }
    title = arguments[index + 1]
    arguments.removeSubrange(index...index + 1)
}
let flags = Set(arguments.filter { $0.hasPrefix("--") })
arguments.removeAll { $0.hasPrefix("--") }
let command = arguments.first ?? (flags.contains("--help") ? "help" : "")
let operands = Array(arguments.dropFirst())
if let unknown = flags.subtracting(["--json", "--csv", "--chapters", "--help"]).first {
    fail("Unknown option \(unknown).\n\n\(usage)")
}

func script(named name: String?) -> Script {
    let scripts = library.scripts()
    guard let name else { fail("Which script? Run `sightline list` to see them.") }
    let wanted = name.lowercased()
    let exact = scripts.filter { $0.id.uuidString.lowercased() == wanted || $0.title.lowercased() == wanted }
    let matches = exact.isEmpty ? scripts.filter { $0.title.lowercased().hasPrefix(wanted) } : exact
    if matches.isEmpty { fail("No script called \"\(name)\". Run `sightline list` to see them.") }
    if matches.count > 1 {
        let choices = matches.map { "  \($0.id)  \($0.title)" }.joined(separator: "\n")
        fail("More than one script matches \"\(name)\". Use an ID:\n\(choices)")
    }
    return matches[0]
}

func readText(from path: String?) -> String {
    let data: Data
    if let path, path != "-" {
        guard let file = try? Data(contentsOf: URL(filePath: path)) else { fail("Couldn't read \(path).") }
        data = file
    } else {
        data = FileHandle.standardInput.readDataToEndOfFile()
    }
    let decoded = String(data: data, encoding: .utf8)
    guard let text = decoded?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else {
        fail("There's no text to add. Give a UTF-8 text or Markdown file.")
    }
    return text
}

func save(_ script: Script, verb: String) {
    do { try library.save(script) } catch { fail("Couldn't save the script: \(error.localizedDescription)") }
    let summary = Summary(script)
    if flags.contains("--json") { return printJSON(summary) }
    print("\(verb) \"\(script.title)\" (\(summary.words) words, about \(Pace.clock(Double(summary.seconds))))")
}

switch command {
case "add":
    let file = operands.first.flatMap { $0 == "-" ? nil : URL(filePath: $0).deletingPathExtension().lastPathComponent }
    var added = Script(text: readText(from: operands.first))
    added.rename(title ?? file ?? "")
    save(added, verb: "Added")

case "update":
    var changed = script(named: operands.first)
    changed.text = readText(from: operands.dropFirst().first)
    if let title { changed.rename(title) }
    changed.modified = .now
    changed.stoppedAt = nil
    save(changed, verb: "Updated")

case "list":
    let summaries = library.scripts().map { Summary($0) }
    if flags.contains("--json") {
        printJSON(summaries)
    } else if summaries.isEmpty {
        print("No scripts yet. Add one with `sightline add script.md`.")
    } else {
        for summary in summaries { print("\(Pace.clock(Double(summary.seconds)))\t\(summary.title)") }
    }

case "show":
    let found = script(named: operands.first)
    if flags.contains("--json") { printJSON(Summary(found, withText: true)) } else { print(found.text) }

case "cuts":
    let chosen = operands.first.map { script(named: $0) }
    guard let session = library.sessions().first(where: { chosen == nil || $0.scriptID == chosen?.id }) else {
        fail("No recordings yet. Prompt a script in Say The Lines, then press Stop.")
    }
    let cuts = CutList(session)
    let owner = library.scripts().first { $0.id == session.scriptID } ?? Script(text: session.text)
    if flags.contains("--csv") {
        print(cuts.csv, terminator: "")
    } else if flags.contains("--chapters") {
        if cuts.chapters.isEmpty { fail("This script has no sections. Add lines like \"# Intro\" to get chapters.") }
        print(cuts.youTubeChapters)
    } else if flags.contains("--json") {
        printJSON(Cuts(
            script: owner.title, recorded: session.date, clips: cuts.clips, missed: cuts.missed,
            chapters: cuts.chapters.map { .init(title: $0.title, start: $0.start) }
        ))
    } else {
        for clip in cuts.clips {
            print("\(CutList.timecode(clip.start)) - \(CutList.timecode(clip.end))  take \(clip.take)  \(clip.text)")
        }
        for text in cuts.missed { print("Not read: \(text)") }
    }

case "help":
    print(usage, terminator: "")

default:
    fail(command.isEmpty ? usage : "Unknown command \"\(command)\".\n\n\(usage)")
}
