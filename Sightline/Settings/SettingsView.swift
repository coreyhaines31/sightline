import SwiftUI

struct SettingsView: View {
    @Bindable var model: AppModel
    let updater: Updater
    @State private var learning: PedalAction?
    @State private var monitor: Any?

    var body: some View {
        Form {
            Section("Teleprompter") {
                Picker("Display", selection: $model.settings.displayID) {
                    Text("Automatic").tag(String?.none)
                    ForEach(model.displays, id: \.self) { display in
                        Text(display.localizedName).tag(display.uuid)
                    }
                    if let id = model.settings.displayID, model.display == nil {
                        Text("Disconnected display").tag(String?.some(id))
                    }
                }
                Toggle("Mirror text", isOn: $model.settings.isMirrored)
                Text("Turn this off if the text looks backwards in the glass.")
                    .font(.callout).foregroundStyle(.secondary)
                Slider(value: $model.settings.fontSize, in: 32...160) { Text("Text size") }
                Slider(value: $model.settings.textWidth, in: 0.35...0.88) { Text("Text width") }
                Slider(value: $model.settings.readingLine, in: 0.2...0.7) { Text("Reading line height") }
                Text("Line the arrow up with your lens. Narrower text makes your eyes move less.")
                    .font(.callout).foregroundStyle(.secondary)
            }
            Section("Voice") {
                ScrollModePicker(model: model)
                if model.settings.scrollMode == .steady {
                    Slider(value: $model.settings.steadySpeed, in: 80...240) {
                        Text("\(Int(model.settings.steadySpeed)) words a minute")
                    }
                }
                LabeledContent("“Prompter back”", value: "Rereads the sentence")
                LabeledContent("“Prompter next”", value: "Skips the sentence")
                LabeledContent("“Prompter top”", value: "Starts over")
                LabeledContent("“Prompter pause”", value: "Waits for “prompter resume”")
                LabeledContent("“Prompter rolling”", value: "Marks when your camera started")
                Text("Your voice is recognized on this Mac. Audio is never saved or sent anywhere.")
                    .font(.callout).foregroundStyle(.secondary)
            }
            Section("Foot pedal") {
                ForEach(PedalAction.allCases) { action in
                    LabeledContent(action.title) {
                        HStack {
                            Button(learning == action ? "Press the pedal…" : model.settings.pedal[action]?.label ?? "Set…") {
                                learning == action ? stopLearning() : learn(action)
                            }
                            if model.settings.pedal[action] != nil, learning != action {
                                Button("Clear", systemImage: "xmark.circle.fill") { model.settings.pedal[action] = nil }
                                    .labelStyle(.iconOnly)
                                    .buttonStyle(.plain)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                    if model.isPrompting, model.unavailablePedals.contains(action) {
                        Text("Another app is using this key. Choose a different one.").foregroundStyle(.red)
                    }
                }
                Text("""
                    While you’re prompting, these keys control Say The Lines even when another app is in front. \
                    For a Stream Deck Pedal, first give each pedal a hotkey such as F13 in the Stream Deck app.
                    """)
                    .font(.callout).foregroundStyle(.secondary)
            }
            Section("Updates") {
                Toggle("Check for updates automatically", isOn: Binding(
                    get: { updater.checksAutomatically }, set: { updater.checksAutomatically = $0 }
                ))
                LabeledContent("Version \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "")") {
                    Button("Check Now") { updater.checkForUpdates() }
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 480, height: 620)
        .onDisappear(perform: stopLearning)
    }

    private func learn(_ action: PedalAction) {
        stopLearning()
        learning = action
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            let key = PedalKey(event: event)
            // One key does one thing.
            var pedal = model.settings.pedal.filter {
                $0.value.keyCode != key.keyCode || $0.value.modifiers != key.modifiers
            }
            pedal[action] = key
            model.settings.pedal = pedal
            stopLearning()
            return nil
        }
    }

    private func stopLearning() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        learning = nil
    }
}
