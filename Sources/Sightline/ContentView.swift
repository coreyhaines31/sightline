import SwiftUI

struct ContentView: View {
    @Bindable var model: AppModel
    @State private var scriptToDelete: Script?

    var body: some View {
        NavigationSplitView {
            List(selection: $model.selection) {
                ForEach(model.scripts) { script in
                    Text(script.title)
                        .lineLimit(1)
                        .tag(script.id)
                        .contextMenu { Button("Delete…", role: .destructive) { scriptToDelete = script } }
                }
            }
            .onDeleteCommand { scriptToDelete = model.selectedScript }
            .disabled(model.isPrompting)
            .navigationSplitViewColumnWidth(min: 180, ideal: 220)
            .toolbar {
                Button("New Script", systemImage: "square.and.pencil") { model.addScript() }
                    .disabled(model.isPrompting)
            }
        } detail: {
            Group {
                if model.isPrompting {
                    PromptingView(model: model)
                } else {
                    EditorView(model: model)
                }
            }
            .navigationTitle(model.selectedScript?.title ?? "Sightline")
            .toolbar {
                ToolbarItemGroup(placement: .primaryAction) {
                    SettingsLink { Label("Settings", systemImage: "slider.horizontal.3") }
                    if model.isPrompting {
                        Button("Stop") { model.stopPrompting() }
                    } else {
                        Button("Start prompting") { model.startPrompting() }
                            .buttonStyle(.borderedProminent)
                            .foregroundStyle(.black)
                            .disabled(model.selectedScript?.text.contains { $0.isLetter || $0.isNumber } != true)
                    }
                }
            }
        }
        .confirmationDialog("Delete “\(scriptToDelete?.title ?? "")”?", isPresented: Binding(
            get: { scriptToDelete != nil }, set: { if !$0 { scriptToDelete = nil } }
        ), presenting: scriptToDelete) { script in
            Button("Delete", role: .destructive) { model.delete(script) }
        } message: { _ in
            Text("You can’t undo this.")
        }
    }
}

private struct EditorView: View {
    @Bindable var model: AppModel
    @FocusState private var isFocused: Bool

    private var text: Binding<String> {
        Binding {
            model.selectedScript?.text ?? ""
        } set: { newValue in
            guard let index = model.scripts.firstIndex(where: { $0.id == model.selection }),
                  model.scripts[index].text != newValue else { return }
            model.scripts[index].text = newValue
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            TextEditor(text: text)
                .id(model.selection)
                .focused($isFocused)
                .font(.system(size: 18))
                .lineSpacing(6)
                .scrollContentBackground(.hidden)
                .padding(.horizontal, 20)
                .padding(.top, 16)
                .overlay(alignment: .topLeading) {
                    if text.wrappedValue.isEmpty {
                        Text("Paste your script here.\n[Notes in brackets] stay on screen, but you don’t say them.")
                            .font(.system(size: 18))
                            .lineSpacing(6)
                            .foregroundStyle(.tertiary)
                            .padding(.leading, 25)
                            .padding(.top, 16)
                            .allowsHitTesting(false)
                    }
                }
            Divider()
            HStack {
                DisplayStatus(model: model)
                Spacer()
                if let error = model.saveError {
                    Label(error, systemImage: "exclamationmark.triangle").foregroundStyle(.red)
                }
            }
            .font(.callout)
            .padding(12)
        }
        .onAppear { isFocused = true }
        .onChange(of: model.selection) { isFocused = true }
    }
}

private struct DisplayStatus: View {
    let model: AppModel

    var body: some View {
        if let display = model.display {
            Label("Teleprompter: \(display.localizedName)", systemImage: "display")
                .foregroundStyle(.secondary)
        } else {
            Label(model.settings.displayID == nil ? "No teleprompter display connected. You’ll see a preview only."
                  : "Your teleprompter display is disconnected. You’ll see a preview only.", systemImage: "display.trianglebadge.exclamationmark")
                .foregroundStyle(Color(nsColor: .sightline))
        }
    }
}

private struct PromptingView: View {
    @Bindable var model: AppModel

    var body: some View {
        VStack(spacing: 16) {
            PrompterCanvas(follower: model.follower, settings: model.settings, canvasSize: model.canvasSize,
                           onClickCharacter: { model.jump(toCharacter: $0) })
                .aspectRatio(model.canvasSize.width / model.canvasSize.height, contentMode: .fit)
                .clipShape(.rect(cornerRadius: 10))
                .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(.white.opacity(0.12)))
                .help("Click a word to continue from there")
                .frame(maxWidth: .infinity, maxHeight: .infinity)

            ProgressView(value: Double(model.follower.position), total: Double(model.follower.script.words.count))

            HStack(spacing: 20) {
                VoiceStatus(model: model)
                Spacer(minLength: 0)
                transport
            }
            .frame(height: 56)

            HStack {
                DisplayStatus(model: model)
                Spacer()
                Image(systemName: "textformat.size.smaller")
                Slider(value: $model.settings.fontSize, in: 32...160) { Text("Text size") }
                    .labelsHidden()
                    .frame(width: 160)
                Image(systemName: "textformat.size.larger")
            }
            .font(.callout)
            .foregroundStyle(.secondary)
        }
        .padding(20)
        .background(KeyCatcher(perform: model.perform, stop: model.stopPrompting))
    }

    private var transport: some View {
        HStack(spacing: 8) {
            button("Top", "arrow.up.to.line", .top)
            button("Back", "backward.fill", .back)
            switch model.status {
            case .paused, .voiceOff: button("Listen", "mic.fill", .pause)
            case .starting, .downloading, .listening: button("Pause", "pause.fill", .pause)
            }
            button("Skip", "forward.fill", .next)
        }
        .controlSize(.large)
    }

    private func button(_ title: String, _ symbol: String, _ action: PedalAction) -> some View {
        Button { model.perform(action) } label: {
            Label(title, systemImage: symbol)
        }
        .focusable(false)
    }
}

private struct VoiceStatus: View {
    let model: AppModel

    var body: some View {
        switch model.status {
        case .voiceOff(let message):
            Label(message, systemImage: "mic.slash.fill")
                .foregroundStyle(.red)
                .fixedSize(horizontal: false, vertical: true)
        case .starting:
            Text("Starting the microphone…").foregroundStyle(.secondary)
        case .downloading:
            Label("Downloading Apple’s speech model. This happens once.", systemImage: "arrow.down.circle")
        case .paused:
            Label("Paused", systemImage: "pause.circle").foregroundStyle(.secondary)
        case .listening:
            HStack(spacing: 14) {
                HStack(alignment: .center, spacing: 2) {
                    ForEach(model.levels.indices, id: \.self) { index in
                        Capsule().frame(width: 2, height: 3 + 33 * CGFloat(model.levels[index]))
                    }
                }
                .foregroundStyle(.tint)
                .frame(height: 36)
                .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(model.lastAction ?? "Listening").fontWeight(.medium)
                    Text(model.transcript.isEmpty ? "Say “prompter back” or “prompter top”" : model.transcript)
                        .lineLimit(1)
                        .truncationMode(.head)
                        .foregroundStyle(.secondary)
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
    ]

    var body: some View {
        WindowReader { window = $0 }
            .onAppear {
                monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
                    guard event.window === window,
                          event.modifierFlags.isDisjoint(with: [.command, .option, .control]) else { return event }
                    if event.keyCode == 53 { stop(); return nil }  // Esc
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
