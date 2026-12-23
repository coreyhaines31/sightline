import AppKit
import SwiftUI

@main
struct SightlineApp: App {
    @State private var model = AppModel()

    var body: some Scene {
        Window("Sightline", id: "main") {
            ContentView(model: model)
                .frame(minWidth: 820, minHeight: 560)
                .preferredColorScheme(.dark)
                .tint(Color(nsColor: .sightline))
        }
        .defaultSize(width: 1080, height: 720)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("New Script") { model.addScript() }
                    .keyboardShortcut("n")
                    .disabled(model.isPrompting)
            }
            CommandMenu("Prompter") {
                Button(model.isPrompting ? "Stop" : "Start") {
                    model.isPrompting ? model.stopPrompting() : model.startPrompting()
                }
                .keyboardShortcut(.return)
                Divider()
                Button("Larger Text") { model.settings.fontSize = min(160, model.settings.fontSize + 4) }
                    .keyboardShortcut("+")
                Button("Smaller Text") { model.settings.fontSize = max(32, model.settings.fontSize - 4) }
                    .keyboardShortcut("-")
            }
        }

        Settings {
            SettingsView(model: model)
                .preferredColorScheme(.dark)
                .tint(Color(nsColor: .sightline))
        }
    }
}
