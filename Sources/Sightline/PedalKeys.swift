import AppKit
import Carbon.HIToolbox
import PrompterCore

struct PedalKey: Codable, Equatable {
    var keyCode: UInt32
    var modifiers: UInt32
    var label: String

    init(event: NSEvent) {
        keyCode = UInt32(event.keyCode)
        var carbon = 0
        var symbols = ""
        if event.modifierFlags.contains(.control) { carbon |= controlKey; symbols += "⌃" }
        if event.modifierFlags.contains(.option) { carbon |= optionKey; symbols += "⌥" }
        if event.modifierFlags.contains(.shift) { carbon |= shiftKey; symbols += "⇧" }
        if event.modifierFlags.contains(.command) { carbon |= cmdKey; symbols += "⌘" }
        modifiers = UInt32(carbon)
        label = symbols + Self.name(of: event)
    }

    private static func name(of event: NSEvent) -> String {
        let names: [Int: String] = [
            kVK_Space: "Space", kVK_Return: "Return", kVK_Tab: "Tab", kVK_Delete: "Delete", kVK_Escape: "Esc",
            kVK_LeftArrow: "←", kVK_RightArrow: "→", kVK_UpArrow: "↑", kVK_DownArrow: "↓",
            kVK_PageUp: "Page Up", kVK_PageDown: "Page Down", kVK_Home: "Home", kVK_End: "End",
        ]
        if let name = names[Int(event.keyCode)] { return name }
        guard let scalar = event.charactersIgnoringModifiers?.unicodeScalars.first else { return "Key \(event.keyCode)" }
        if (0xF704...0xF726).contains(scalar.value) { return "F\(scalar.value - 0xF703)" }
        return String(scalar).uppercased()
    }
}

/// Claims the pedal's keys system-wide, so the pedal works while a recording app is in front.
/// Uses Carbon hot keys because they need no Accessibility permission.
@MainActor
final class PedalKeys {
    var onPress: (PedalAction) -> Void = { _ in }

    private var registered: [EventHotKeyRef] = []
    private var actions: [PedalAction] = []
    private var handler: EventHandlerRef?
    private var repeatTimer: Timer?

    /// Returns the actions whose key another app already holds.
    func register(_ keys: [PedalAction: PedalKey]) -> [PedalAction] {
        unregister()
        installHandler()
        var unavailable: [PedalAction] = []
        for (action, key) in keys {
            var reference: EventHotKeyRef?
            let id = EventHotKeyID(signature: 0x5349_4748, id: UInt32(actions.count))
            let status = RegisterEventHotKey(key.keyCode, key.modifiers, id, GetEventDispatcherTarget(), 0, &reference)
            if status == noErr, let reference {
                registered.append(reference)
                actions.append(action)
            } else {
                unavailable.append(action)
            }
        }
        return unavailable
    }

    func unregister() {
        registered.forEach { UnregisterEventHotKey($0) }
        registered = []
        actions = []
        repeatTimer?.invalidate()
    }

    private func installHandler() {
        guard handler == nil else { return }
        var events = [kEventHotKeyPressed, kEventHotKeyReleased].map {
            EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32($0))
        }
        InstallEventHandler(GetEventDispatcherTarget(), { _, event, context in
            var id = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                              nil, MemoryLayout<EventHotKeyID>.size, nil, &id)
            let isDown = GetEventKind(event) == UInt32(kEventHotKeyPressed)
            let pedal = Unmanaged<PedalKeys>.fromOpaque(context!).takeUnretainedValue()
            MainActor.assumeIsolated { pedal.handle(Int(id.id), isDown: isDown) }
            return noErr
        }, events.count, &events, Unmanaged.passUnretained(self).toOpaque(), &handler)
    }

    private func handle(_ index: Int, isDown: Bool) {
        repeatTimer?.invalidate()
        guard isDown, actions.indices.contains(index) else { return }
        let action = actions[index]
        onPress(action)
        guard action == .back || action == .next else { return }
        // Holding the pedal keeps rewinding or skipping.
        let timer = Timer(fire: .now + 0.5, interval: 0.3, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.onPress(action) }
        }
        RunLoop.main.add(timer, forMode: .common)
        repeatTimer = timer
    }
}
