import PanelKit
import SightlineCore
import SwiftUI
import UniformTypeIdentifiers

/// Where the last good read of every line is, for each time the script was read.
struct CutsView: View {
    let library: ScriptLibrary
    let script: Script
    @State private var selection: Session.ID?
    @State private var isCopied = false
    @Environment(\.panelTheme) private var theme

    private var sessions: [Session] { library.sessions(for: script.id) }
    private var session: Session? { sessions.first { $0.id == selection } ?? sessions.first }

    var body: some View {
        if let session {
            content(session, cuts: CutList(session))
        } else {
            ContentUnavailableView(
                "No recordings yet", systemImage: "scissors",
                description: Text("""
                    Press Start and read the script. When you stop, this shows where the last good read \
                    of every line is in your footage.
                    """)
            )
        }
    }

    private func content(_ session: Session, cuts: CutList) -> some View {
        VStack(spacing: 0) {
            Fascia(nameplate: "Cut list") {
                HStack(spacing: 20) {
                    Counter(
                        Pace.clock(cuts.duration), title: "Edited length",
                        message: "from \(Pace.clock(session.length)) of prompting"
                    )
                    Spacer()
                    if sessions.count > 1 {
                        Picker("Recording", selection: Binding(get: { session.id }, set: { selection = $0 })) {
                            ForEach(sessions) { Text($0.date.formatted(date: .abbreviated, time: .shortened)).tag($0.id) }
                        }
                        .fixedSize()
                    } else {
                        Text(session.date.formatted(date: .abbreviated, time: .shortened)).foregroundStyle(theme.ink2)
                    }
                    if !cuts.chapters.isEmpty {
                        Button(isCopied ? "Copied" : "Copy Chapters") { copy(cuts.youTubeChapters) }
                            .buttonStyle(.panelSecondary)
                            .help("Chapter times for your YouTube description, after the cuts")
                    }
                    Button("Export CSV…") { export(cuts, session) }
                        .buttonStyle(.panelPrimary)
                        .disabled(cuts.clips.isEmpty)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            List {
                // Identified by its words, because the missed lines below already use the offsets.
                ForEach(Array(cuts.clips.enumerated()), id: \.element.words) { index, clip in
                    ClipRow(number: index + 1, clip: clip)
                }
                ForEach(Array(cuts.missed.enumerated()), id: \.offset) { _, text in
                    HStack(alignment: .firstTextBaseline, spacing: 14) {
                        StatusLight(.caution, "Not read").frame(width: 190, alignment: .leading)
                        Text(text).foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 5)
                }
            }
            .textSelection(.enabled)
            Divider()
            footer(session)
        }
    }

    private func footer(_ session: Session) -> some View {
        HStack(spacing: 8) {
            Text("Camera started")
            TextField("Seconds", value: Binding(get: { session.rolledAt }, set: { seconds in
                var changed = session
                changed.rolledAt = seconds
                library.save(changed)
            }), format: .number.precision(.fractionLength(0...1)))
            .textFieldStyle(.roundedBorder)
            .multilineTextAlignment(.trailing)
            .frame(width: 64)
            Text("seconds after Say The Lines. Press Rolling, or say “prompter rolling”, and this fills itself in.")
                .foregroundStyle(.secondary)
            Spacer()
            Button("Delete Recording", role: .destructive) {
                selection = nil
                library.delete(session)
            }
            .help("Deletes this cut list. Your footage isn’t touched.")
        }
        .font(.callout)
        .padding(12)
    }

    private func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        isCopied = true
        Task {
            try? await Task.sleep(for: .seconds(2))
            isCopied = false
        }
    }

    private func export(_ cuts: CutList, _ session: Session) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.commaSeparatedText]
        panel.nameFieldStringValue = "\(script.title.replacingOccurrences(of: "/", with: "-").prefix(60)) cuts.csv"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            // The byte order mark makes Excel read it as UTF-8.
            try Data(("\u{FEFF}" + cuts.csv).utf8).write(to: url, options: .atomic)
        } catch {
            NSAlert(error: error).runModal()
        }
    }
}

private struct ClipRow: View {
    let number: Int
    let clip: CutList.Clip

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 14) {
            Text("\(number)").foregroundStyle(.tertiary).frame(width: 22, alignment: .trailing)
            VStack(alignment: .leading, spacing: 2) {
                Text("\(Pace.clock(clip.start)) – \(Pace.clock(clip.end))").fontWeight(.semibold)
                Text(clip.take > 1 ? "Take \(clip.take)" : "First take").font(.caption).foregroundStyle(.secondary)
            }
            .frame(width: 154, alignment: .leading)
            VStack(alignment: .leading, spacing: 2) {
                if let section = clip.section { Text(section).font(.caption).foregroundStyle(.secondary) }
                Text(clip.text).fixedSize(horizontal: false, vertical: true)
            }
        }
        .monospacedDigit()
        .padding(.vertical, 5)
    }
}
