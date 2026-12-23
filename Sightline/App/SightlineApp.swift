import PanelKit
import SwiftUI

enum Brand {
    /// The pilot light, the same amber as the words on the glass.
    static let accent = Color(nsColor: .sightline)
    static let repository = URL(string: "https://github.com/coreyhaines31/sightline")!
}

@main
struct SightlineApp: App {
    @State private var model = AppModel()
    private let updater = Updater()

    init() { PanelFont.register() }

    var body: some Scene {
        Window("Say The Lines", id: "main") {
            ContentView(model: model)
                .frame(minWidth: 900, minHeight: 600)
                .panelAccent(Brand.accent)
        }
        .defaultSize(width: 1120, height: 740)
        .commands {
            CommandGroup(after: .appInfo) {
                Button("Check for Updates…") { updater.checkForUpdates() }
            }
            CommandGroup(replacing: .newItem) {
                Button("New Script") { model.addScript() }
                    .keyboardShortcut("n")
                    .disabled(model.isPrompting)
                Button("Import…") { ScriptImporter.choose(for: model) }
                    .keyboardShortcut("o")
                    .disabled(model.isPrompting)
            }
            CommandMenu("Prompter") {
                Button(model.isPrompting ? "Stop" : "Start") {
                    model.isPrompting ? model.stopPrompting() : model.startPrompting()
                }
                .keyboardShortcut(.return)
                .disabled(!model.isPrompting && !model.canStart)
                Divider()
                Button("Larger Text") { model.settings.fontSize = min(160, model.settings.fontSize + 4) }
                    .keyboardShortcut("+")
                Button("Smaller Text") { model.settings.fontSize = max(32, model.settings.fontSize - 4) }
                    .keyboardShortcut("-")
            }
            CommandGroup(replacing: .help) {
                Link("Say The Lines Help", destination: Brand.repository.appending(path: "blob/main/README.md"))
                Link("Report a Bug", destination: Brand.repository.appending(path: "issues"))
            }
        }

        Settings {
            SettingsView(model: model, updater: updater)
        }
    }
}
