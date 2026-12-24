import PanelKit
import SightlineCore
import SwiftUI

/// The desk while prompting: what the glass shows, the script's sections, and the controls.
struct PromptingView: View {
    @Bindable var model: AppModel
    @Environment(\.panelTheme) private var theme

    private var script: ScriptText { model.follower.script }

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .top, spacing: 14) {
                ChromeBezel(aspectRatio: model.canvasSize.width / model.canvasSize.height) {
                    PrompterCanvas(
                        follower: model.follower, settings: model.settings, canvasSize: model.canvasSize, cue: model.cue,
                        onClickCharacter: { model.jump(toCharacter: $0) }
                    )
                }
                .help("Click a word to continue from there")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                if !script.sections.isEmpty {
                    SectionList(script: script, position: model.follower.position) { model.jump(to: $0) }
                        .frame(width: 200)
                }
            }
            .padding(14)
            deck
        }
        .background(theme.background)
        .background(KeyCatcher(perform: model.perform, stop: model.stopPrompting))
    }

    private var deck: some View {
        Fascia(nameplate: plate, isLit: !model.status.isStopped) {
            Tape(Double(model.follower.position) / Double(max(1, script.words.count)))
            if let problem {
                // A row of its own: squeezed beside the keys, it would wrap until the deck outgrew the window.
                Text(problem)
                    .foregroundStyle(theme.stop)
                    .lineLimit(2)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            HStack(spacing: 18) {
                TimelineView(.periodic(from: model.startedAt, by: 1)) { context in
                    Counter(
                        Pace.clock(context.date.timeIntervalSince(model.startedAt)), title: "Elapsed",
                        message: "\(Pace.clock(remaining)) to go"
                    )
                }
                .fixedSize()
                voice
                keys
            }
            HStack(spacing: 14) {
                DisplayStatus(model: model)
                Spacer()
                if model.settings.scrollMode == .steady {
                    Slider(value: $model.settings.steadySpeed, in: 80...240) {
                        Text("\(Int(model.settings.steadySpeed)) words a minute").monospacedDigit()
                    }
                    .frame(width: 300)
                }
                ScrollModePicker(model: model).labelsHidden().fixedSize()
                Image(systemName: "textformat.size.smaller").accessibilityHidden(true)
                Slider(value: $model.settings.fontSize, in: 32...160) { Text("Text size") }
                    .labelsHidden()
                    .frame(width: 120)
                Image(systemName: "textformat.size.larger").accessibilityHidden(true)
            }
            .controlSize(.small)
            .font(.callout)
            .foregroundStyle(theme.ink2)
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private var problem: String? {
        if case .voiceOff(let problem) = model.status { return problem }
        guard model.hearsNothing else { return nil }
        return """
            No sound from \(model.microphoneName). Check that it’s on, or choose another in \
            System Settings › Sound › Input.
            """
    }

    private var remaining: Double {
        let speed = model.settings.scrollMode == .steady ? model.settings.steadySpeed : Pace.defaultWordsPerMinute
        return Pace.seconds(forWords: script.words.count - model.follower.position, at: speed)
    }

    private var plate: String {
        switch model.status {
        case .listening: "Listening"
        case .scrolling: "Scrolling"
        case .countdown: "Get ready"
        case .starting, .downloading: "Starting"
        case .paused, .held: "Paused"
        case .voiceOff: "Voice off"
        }
    }

    private var voice: some View {
        VStack(alignment: .leading, spacing: 5) {
            if model.status == .listening || model.status == .held {
                LevelMeter(level: model.level, segments: 24, cautionFrom: 19, stopFrom: 23)
            }
            Text(message)
                .foregroundStyle(model.lastAction == nil ? theme.ink2 : theme.ink)
                .fontWeight(model.lastAction == nil ? .regular : .semibold)
                .lineLimit(1)
                .truncationMode(.head)
        }
        .font(.system(size: 12.5))
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var message: String {
        if let action = model.lastAction { return action }
        switch model.status {
        case .downloading: return "Downloading Apple’s speech model. This happens once."
        case .listening: return model.transcript.isEmpty ? "Say “prompter back” or “prompter top”" : model.transcript
        case .starting: return "Starting the microphone…"
        case .held: return "Say “prompter resume”"
        case .paused:
            let isAtEnd = model.follower.position == script.words.count
            return isAtEnd ? "That’s the end. Press Top to go again." : "Press Space to continue"
        case .countdown, .scrolling, .voiceOff: return ""
        }
    }

    private var keys: some View {
        HStack(spacing: 6) {
            key("Rolling", "record.circle", .rolling,
                help: "Press when your camera starts recording, so cut times match your footage (R)")
            key("Top", "arrow.up.to.line", .top, help: "Back to the top (Home)")
            key("Back", "backward.fill", .back, help: "Back a sentence (←)")
            if model.status.isStopped {
                key(continueTitle, "play.fill", .pause, help: "Continue (Space)")
            } else {
                key("Pause", "pause.fill", .pause, help: "Pause (Space)")
            }
            key("Skip", "forward.fill", .next, help: "Skip a sentence (→)")
        }
        .fixedSize()
    }

    private var continueTitle: String {
        if model.status == .held { return "Resume" }
        return model.settings.scrollMode == .voice ? "Listen" : "Scroll"
    }

    private func key(_ title: String, _ symbol: String, _ action: PedalAction, help: String) -> some View {
        Button { model.perform(action) } label: { Label(title, systemImage: symbol) }
            .buttonStyle(.panelSecondary)
            .focusable(false)
            .help(help)
    }
}

private struct SectionList: View {
    let script: ScriptText
    let position: Int
    let jump: (Int) -> Void
    @Environment(\.panelTheme) private var theme

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 2) {
                SectionHeader("Sections")
                ForEach(Array(script.sections.enumerated()), id: \.offset) { index, section in
                    let end = index + 1 < script.sections.count ? script.sections[index + 1].firstWord : script.words.count
                    let isCurrent = section.firstWord <= position && position < max(end, section.firstWord + 1)
                    Button { jump(section.firstWord) } label: {
                        HStack(alignment: .firstTextBaseline) {
                            Text(section.title).fontWeight(isCurrent ? .semibold : .regular).lineLimit(2)
                            Spacer(minLength: 6)
                            Text(Pace.clock(Pace.seconds(forWords: end - section.firstWord)))
                                .monospacedDigit().foregroundStyle(theme.sub)
                        }
                        .font(.system(size: 12.5))
                        .foregroundStyle(end <= position ? theme.sub : theme.ink)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 7)
                        .background(isCurrent ? theme.field : .clear, in: RoundedRectangle(cornerRadius: 4))
                        .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(isCurrent ? theme.line : .clear))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .focusable(false)
                    .accessibilityAddTraits(isCurrent ? .isSelected : [])
                }
            }
        }
    }
}

/// Keyboard control while the main window is in front.
private struct KeyCatcher: View {
    let perform: (PedalAction) -> Void
    let stop: () -> Void
    @State private var monitor: Any?
    @State private var window: NSWindow?

    private static let actions: [UInt16: PedalAction] = [
        123: .back, 126: .back, 116: .back,  // ←, ↑, Page Up
        124: .next, 125: .next, 121: .next,  // →, ↓, Page Down
        115: .top,  // Home
        49: .pause,  // Space
        15: .rolling  // R
    ]

    var body: some View {
        WindowReader { window = $0 }
            .onAppear {
                monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
                    guard event.window === window,
                          event.modifierFlags.isDisjoint(with: [.command, .option, .control]) else { return event }
                    if event.keyCode == 53 {  // Esc
                        stop()
                        return nil
                    }
                    guard let action = Self.actions[event.keyCode] else { return event }
                    perform(action)
                    return nil
                }
            }
            .onDisappear {
                if let monitor { NSEvent.removeMonitor(monitor) }
                monitor = nil
            }
    }
}

private struct WindowReader: NSViewRepresentable {
    let onWindow: (NSWindow?) -> Void

    final class Reader: NSView {
        var onWindow: (NSWindow?) -> Void = { _ in }
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            let window = window
            DispatchQueue.main.async { [onWindow] in onWindow(window) }
        }
    }

    func makeNSView(context: Context) -> Reader {
        let view = Reader()
        view.onWindow = onWindow
        return view
    }

    func updateNSView(_ view: Reader, context: Context) {}
}
