import PanelKit
import SightlineCore
import SwiftUI
import UniformTypeIdentifiers

struct ContentView: View {
    @Bindable var model: AppModel

    var body: some View {
        NavigationSplitView {
            Sidebar(model: model)
                .navigationSplitViewColumnWidth(min: 200, ideal: 240)
        } detail: {
            Group {
                if model.isPrompting {
                    PromptingView(model: model)
                } else if model.showsCuts, let script = model.selectedScript {
                    CutsView(library: model.library, script: script)
                        .id(script.id)
                } else {
                    EditorView(model: model)
                }
            }
            .navigationTitle(model.selectedScript?.title ?? "Say The Lines")
            .toolbar { toolbar }
        }
        .dropDestination(for: URL.self) { urls, _ in
            guard !model.isPrompting else { return false }
            model.importFiles(urls)
            return true
        }
    }

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        if !model.isPrompting {
            ToolbarItem(placement: .principal) {
                Picker("View", selection: $model.showsCuts) {
                    Text("Script").tag(false)
                    Text("Cuts").tag(true)
                }
                .pickerStyle(.segmented)
            }
        }
        ToolbarItemGroup(placement: .primaryAction) {
            SettingsLink { Label("Settings", systemImage: "slider.horizontal.3") }
            if model.isPrompting {
                Button("Stop") { model.stopPrompting() }
                    .help("Stop prompting (Esc)")
            } else {
                if let word = model.selectedScript?.stoppedAt {
                    Button("Resume") { model.startPrompting(at: word) }
                        .help("Continue from where you stopped")
                }
                Button("Start") { model.startPrompting() }
                    .buttonStyle(.borderedProminent)
                    .tint(Brand.accent)
                    .foregroundStyle(.black)
                    .disabled(!model.canStart)
                    .help("Start from the top (⌘↩)")
            }
        }
    }
}

// MARK: - Sidebar

private struct Sidebar: View {
    @Bindable var model: AppModel
    @State private var search = ""
    @State private var scriptToDelete: Script?
    @State private var scriptToRename: Script?
    @State private var newName = ""

    private var matches: [Script] {
        model.library.scripts.filter { search.isEmpty || $0.text.localizedCaseInsensitiveContains(search) }
    }

    var body: some View {
        List(selection: $model.selection) {
            ForEach(matches) { script in
                VStack(alignment: .leading, spacing: 2) {
                    Text(script.title).lineLimit(1)
                    Text(ReadingTime.text(for: script.text))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .padding(.vertical, 2)
                .tag(script.id)
                .contextMenu {
                    Button("Rename…") {
                        newName = script.title
                        scriptToRename = script
                    }
                    Button("Delete…", role: .destructive) { scriptToDelete = script }
                }
            }
        }
        .overlay {
            if matches.isEmpty { ContentUnavailableView.search(text: search) }
        }
        .searchable(text: $search, placement: .sidebar, prompt: "Search scripts")
        .onDeleteCommand { scriptToDelete = model.selectedScript }
        .disabled(model.isPrompting)
        .toolbar {
            Button("New Script", systemImage: "square.and.pencil") { model.addScript() }
                .disabled(model.isPrompting)
        }
        .confirmationDialog("Delete “\(scriptToDelete?.title ?? "")”?", isPresented: Binding(
            get: { scriptToDelete != nil }, set: { if !$0 { scriptToDelete = nil } }
        ), presenting: scriptToDelete) { script in
            Button("Delete", role: .destructive) { model.delete(script) }
        } message: { _ in
            Text("Its cut lists are deleted too. You can’t undo this.")
        }
        .alert("Rename script", isPresented: Binding(
            get: { scriptToRename != nil }, set: { if !$0 { scriptToRename = nil } }
        ), presenting: scriptToRename) { script in
            TextField("Name", text: $newName)
            Button("Rename") { model.library.update(script.id) { $0.rename(newName) } }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("Leave it empty to use the script’s first line.")
        }
    }
}

enum ReadingTime {
    /// "214 words · 1:25"
    static func text(for script: String) -> String {
        let count = ScriptText(script).words.count
        if count == 0 { return "Empty" }
        return "\(count) \(count == 1 ? "word" : "words") · \(Pace.clock(Pace.seconds(forWords: count)))"
    }
}

@MainActor
enum ScriptImporter {
    static func choose(for model: AppModel) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.plainText, .rtf] + ["md", "docx"].compactMap { UTType(filenameExtension: $0) }
        panel.allowsMultipleSelection = true
        panel.prompt = "Import"
        if panel.runModal() == .OK { model.importFiles(panel.urls) }
    }
}

// MARK: - Editor

private struct EditorView: View {
    @Bindable var model: AppModel
    @FocusState private var isFocused: Bool

    private var text: Binding<String> {
        Binding {
            model.selectedScript?.text ?? ""
        } set: { newValue in
            guard let id = model.selection else { return }
            model.library.update(id) { script in
                guard script.text != newValue else { return }
                script.text = newValue
                script.stoppedAt = nil
            }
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
                        Text("""
                            Paste your script, or drop in a file.

                            # Starts a section
                            [Notes in brackets] stay on screen, but you don’t say them.
                            """)
                            .font(.system(size: 18))
                            .lineSpacing(6)
                            .foregroundStyle(.tertiary)
                            .padding(.leading, 25)
                            .padding(.top, 16)
                            .allowsHitTesting(false)
                    }
                }
                .frame(maxWidth: 860)
                .frame(maxWidth: .infinity)
            Divider()
            HStack(spacing: 16) {
                DisplayStatus(model: model)
                Spacer()
                if let problem = model.library.problem {
                    Label(problem, systemImage: "exclamationmark.triangle").foregroundStyle(.red).lineLimit(2)
                }
                Text(ReadingTime.text(for: text.wrappedValue)).foregroundStyle(.secondary).monospacedDigit()
                ScrollModePicker(model: model).fixedSize()
            }
            .font(.callout)
            .padding(12)
        }
        .onAppear { isFocused = true }
        .onChange(of: model.selection) { isFocused = true }
    }
}

struct ScrollModePicker: View {
    @Bindable var model: AppModel

    var body: some View {
        Picker("Scroll", selection: $model.settings.scrollMode) {
            Text("Follow my voice").tag(ScrollMode.voice)
            Text("Scroll steadily").tag(ScrollMode.steady)
        }
    }
}

struct DisplayStatus: View {
    let model: AppModel

    var body: some View {
        HStack(spacing: 7) {
            if let display = model.display {
                StatusLED(.go)
                Text("Teleprompter: \(display.localizedName)").foregroundStyle(.secondary)
            } else {
                StatusLED(.caution)
                Text(model.settings.displayID == nil ? "No second display. You’ll see a preview only."
                     : "Your teleprompter is disconnected. You’ll see a preview only.")
            }
        }
        .lineLimit(1)
        .accessibilityElement(children: .combine)
    }
}
