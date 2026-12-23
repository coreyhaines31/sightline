import AppKit
import Observation
import PrompterCore

enum PedalAction: String, Codable, CaseIterable, Identifiable {
    case back, next, top, pause
    var id: Self { self }

    var title: String {
        switch self {
        case .back: "Back a sentence"
        case .next: "Skip a sentence"
        case .top: "Back to top"
        case .pause: "Pause or resume"
        }
    }
}

struct Script: Codable, Identifiable, Hashable {
    var id = UUID()
    var text = ""

    var title: String {
        let line = text.split(whereSeparator: \.isNewline).first.map(String.init) ?? ""
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        return trimmed.isEmpty ? "Untitled script" : trimmed
    }
}

struct PrompterSettings: Codable, Equatable {
    /// UUID of the teleprompter's display. Nil means the first display that isn't the main one.
    var displayID: String?
    var isMirrored = true
    var fontSize = 72.0
    /// Share of the display's width the text may use. Narrower text means less visible eye movement.
    var textWidth = 0.75
    /// How far down the display the current line sits, so it can line up with the lens.
    var readingLine = 0.42
    var pedal: [PedalAction: PedalKey] = [:]
}

@MainActor @Observable
final class AppModel {
    enum Status: Equatable { case starting, downloading, listening, paused, voiceOff(String) }

    var scripts: [Script] { didSet { saveScripts() } }
    var selection: UUID?
    var settings: PrompterSettings {
        didSet {
            UserDefaults.standard.set(try? JSONEncoder().encode(settings), forKey: "settings")
            if isPrompting, settings.pedal != oldValue.pedal { claimPedal() }
            if settings.displayID != oldValue.displayID { refreshDisplays() }
            updateWindow()
        }
    }

    private(set) var displays: [NSScreen] = []
    private(set) var isPrompting = false
    private(set) var follower = ScriptFollower(script: ScriptText("")) { didSet { updateWindow() } }
    private(set) var status = Status.paused
    private(set) var transcript = ""
    private(set) var lastAction: String?
    private(set) var levels = [Float](repeating: 0, count: 40)
    private(set) var unavailablePedals: [PedalAction] = []
    private(set) var saveError: String?

    private let listener = SpeechListener()
    private let pedalKeys = PedalKeys()
    private let window = PrompterWindow()
    private var awake: NSObjectProtocol?
    private var actionReset: Task<Void, Never>?

    private static let scriptsURL = URL.applicationSupportDirectory.appending(path: "Sightline/scripts.json")

    init() {
        settings = UserDefaults.standard.data(forKey: "settings")
            .flatMap { try? JSONDecoder().decode(PrompterSettings.self, from: $0) } ?? PrompterSettings()
        scripts = []
        if let data = try? Data(contentsOf: Self.scriptsURL) {
            if let saved = try? JSONDecoder().decode([Script].self, from: data) {
                scripts = saved
            } else {
                // Keep a file we can't read instead of overwriting it on the next save.
                try? FileManager.default.moveItem(at: Self.scriptsURL, to: Self.scriptsURL.appendingPathExtension("unreadable-\(Int(Date.now.timeIntervalSince1970))"))
            }
        }
        if scripts.isEmpty { scripts = [Script()] }
        selection = scripts.first?.id

        listener.onTranscript = { [weak self] in self?.hear($0) }
        listener.onLevel = { [weak self] level in
            guard let self else { return }
            levels.removeFirst()
            levels.append(level)
        }
        listener.onReady = { [weak self] in self?.status = .listening }
        listener.onDownload = { [weak self] in self?.status = .downloading }
        listener.onFailure = { [weak self] in self?.status = .voiceOff($0) }
        pedalKeys.onPress = { [weak self] in self?.perform($0) }
        NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.refreshDisplays() }
        }
        refreshDisplays()
    }

    // MARK: - Scripts

    var selectedScript: Script? { scripts.first { $0.id == selection } }

    func addScript() {
        let script = Script()
        scripts.insert(script, at: 0)
        selection = script.id
    }

    func delete(_ script: Script) {
        guard let index = scripts.firstIndex(of: script) else { return }
        scripts.remove(at: index)
        if scripts.isEmpty { scripts = [Script()] }
        if selection == script.id { selection = scripts[min(index, scripts.count - 1)].id }
    }

    private func saveScripts() {
        do {
            try FileManager.default.createDirectory(at: Self.scriptsURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(scripts).write(to: Self.scriptsURL, options: .atomic)
            saveError = nil
        } catch {
            saveError = "Your scripts couldn’t be saved: \(error.localizedDescription)"
        }
    }

    // MARK: - Teleprompter display

    /// The chosen display. Nil when it is unplugged or this Mac has only one display.
    var display: NSScreen? {
        guard let id = settings.displayID else { return displays.dropFirst().first }
        return displays.first { $0.uuid == id }
    }

    var canvasSize: CGSize { display?.frame.size ?? CGSize(width: 1280, height: 720) }

    private func refreshDisplays() {
        displays = NSScreen.screens
        guard isPrompting else { return }
        window.show(on: display)
        updateWindow()
    }

    private func updateWindow() {
        window.update(follower: follower, settings: settings, canvasSize: canvasSize)
    }

    // MARK: - Prompting

    func startPrompting() {
        guard let script = selectedScript, !isPrompting else { return }
        follower = ScriptFollower(script: ScriptText(script.text))
        guard !follower.script.words.isEmpty else { return }
        isPrompting = true
        window.show(on: display)
        claimPedal()
        awake = ProcessInfo.processInfo.beginActivity(options: [.userInitiated, .idleDisplaySleepDisabled], reason: "Prompting")
        listen()
    }

    func stopPrompting() {
        isPrompting = false
        listener.stop()
        pedalKeys.unregister()
        window.hide()
        if let awake { ProcessInfo.processInfo.endActivity(awake) }
        awake = nil
        transcript = ""
        lastAction = nil
    }

    func perform(_ action: PedalAction) {
        guard isPrompting else { return }
        switch action {
        case .back: move(.back)
        case .next: move(.next)
        case .top: move(.top)
        case .pause:
            switch status {
            case .paused, .voiceOff: listen()
            case .starting, .downloading, .listening:
                listener.stop()
                status = .paused
            }
        }
    }

    func jump(toCharacter character: Int) {
        follower.jump(to: follower.script.wordIndex(at: character))
        didJump()
        listener.forgetAudio()
    }

    private func move(_ command: PrompterCommand) {
        follower.perform(command)
        didJump(command)
        listener.forgetAudio()
    }

    private func hear(_ text: String) {
        transcript = text
        guard let command = follower.hear(text) else { return }
        didJump(command)
        // Keep any words already spoken after the command.
        listener.forgetTranscript()
    }

    private func didJump(_ command: PrompterCommand? = nil) {
        transcript = ""
        lastAction = switch command {
        case .top: "Back to top"
        case .back: "Back"
        case .next: "Skipped"
        case nil: nil
        }
        actionReset?.cancel()
        actionReset = Task {
            try? await Task.sleep(for: .seconds(2))
            if !Task.isCancelled { lastAction = nil }
        }
    }

    private func listen() {
        status = .starting
        transcript = ""
        // Bias recognition toward the script's names and jargon. Apple recommends at most 100 phrases.
        var seen = Set<String>()
        let vocabulary = follower.script.words.map(\.key).filter { $0.count > 5 && seen.insert($0).inserted }
        let hints = ["prompter", "prompter top", "prompter back", "prompter next"] + vocabulary.prefix(96)
        Task { await listener.start(hints: hints) }
    }

    private func claimPedal() {
        unavailablePedals = pedalKeys.register(settings.pedal)
    }
}

extension NSScreen {
    var uuid: String? {
        guard let number = deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID,
              let uuid = CGDisplayCreateUUIDFromDisplayID(number)?.takeRetainedValue() else { return nil }
        return CFUUIDCreateString(nil, uuid) as String
    }
}
