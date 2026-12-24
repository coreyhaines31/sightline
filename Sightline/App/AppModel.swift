import AppKit
import AVFoundation
import Observation
import SightlineCore

@MainActor @Observable
final class AppModel {
    enum Status: Equatable {
        case starting, downloading, listening
        case countdown(Int), scrolling
        case paused, voiceOff(String)
        /// Paused by voice. The microphone stays on to hear "prompter resume".
        case held

        var isStopped: Bool {
            switch self {
            case .paused, .voiceOff, .held: true
            default: false
            }
        }
    }

    let library = ScriptLibrary()
    var selection: Script.ID?
    var showsCuts = false
    var settings: PrompterSettings {
        didSet {
            UserDefaults.standard.set(try? JSONEncoder().encode(settings), forKey: "settings")
            if isPrompting, settings.pedal != oldValue.pedal { claimPedal() }
            if settings.displayID != oldValue.displayID { refreshDisplays() }
            if isPrompting, settings.scrollMode != oldValue.scrollMode {
                if status == .held { pause() } else if !status.isStopped { run() }
            }
            updateWindow()
        }
    }

    private(set) var displays: [NSScreen] = []
    private(set) var isPrompting = false
    private(set) var follower = ScriptFollower(script: ScriptText("")) { didSet { updateWindow() } }
    private(set) var status = Status.paused { didSet { updateWindow() } }
    private(set) var transcript = ""
    private(set) var lastAction: String?
    private(set) var level = 0.0
    /// Listening, but the microphone has been silent for a while.
    private(set) var hearsNothing = false { didSet { if hearsNothing != oldValue { updateWindow() } } }
    private(set) var unavailablePedals: [PedalAction] = []
    private(set) var session: Session?
    private(set) var startedAt = Date.now

    private let listener = SpeechListener()
    private let pedalKeys = PedalKeys()
    private let window = PrompterWindow()
    private var awake: NSObjectProtocol?
    private var actionReset: Task<Void, Never>?
    private var steadyScroll: Task<Void, Never>?
    private var silence = SilenceDetector(since: 0)
    private var silenceWatch: Task<Void, Never>?

    init() {
        settings = UserDefaults.standard.data(forKey: "settings")
            .flatMap { try? JSONDecoder().decode(PrompterSettings.self, from: $0) } ?? PrompterSettings()
        selection = library.scripts.first?.id

        listener.onTranscript = { [weak self] in self?.hear($0, spokenAt: $1) }
        listener.onLevel = { [weak self] in self?.receive(decibels: $0) }
        listener.onReady = { [weak self] in
            self?.status = .listening
            self?.watchForSilence()
        }
        listener.onDownload = { [weak self] in self?.status = .downloading }
        listener.onFailure = { [weak self] in
            self?.stopWatchingForSilence()
            self?.status = .voiceOff($0)
        }
        pedalKeys.onPress = { [weak self] in self?.perform($0) }
        NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.refreshDisplays() }
        }
        refreshDisplays()
    }

    // MARK: - Teleprompter display

    /// The chosen display. Nil when it is unplugged or this Mac has only one display.
    var display: NSScreen? {
        guard let id = settings.displayID else { return displays.dropFirst().first }
        return displays.first { $0.uuid == id }
    }

    var canvasSize: CGSize { display?.frame.size ?? CGSize(width: 1280, height: 720) }

    var cue: PrompterCue {
        switch status {
        case .countdown(let count): .countdown(count)
        case .paused, .voiceOff, .held: .paused
        case .listening where hearsNothing: .noSound
        case .starting, .downloading, .listening, .scrolling: .live
        }
    }

    private func refreshDisplays() {
        displays = NSScreen.screens
        guard isPrompting else { return }
        window.show(on: display)
        updateWindow()
    }

    private func updateWindow() {
        guard isPrompting else { return }
        window.update(follower: follower, settings: settings, canvasSize: canvasSize, cue: cue)
    }

    // MARK: - Prompting

    var canStart: Bool { selectedScript?.text.contains { $0.isLetter || $0.isNumber } == true }

    /// Starts from the top, or from a word.
    func startPrompting(at word: Int = 0) {
        guard let script = selectedScript, !isPrompting else { return }
        var next = ScriptFollower(script: ScriptText(script.text))
        guard !next.script.words.isEmpty else { return }
        next.jump(to: word)
        isPrompting = true
        follower = next
        startedAt = .now
        session = Session(scriptID: script.id, text: script.text, date: startedAt)
        session?.jump(to: next.position, at: 0)
        window.show(on: display)
        claimPedal()
        awake = ProcessInfo.processInfo.beginActivity(
            options: [.userInitiated, .idleDisplaySleepDisabled], reason: "Prompting"
        )
        run()
    }

    func stopPrompting() {
        guard isPrompting else { return }
        isPrompting = false
        halt()
        pedalKeys.unregister()
        window.hide()
        if let awake { ProcessInfo.processInfo.endActivity(awake) }
        awake = nil
        transcript = ""
        lastAction = nil

        let position = follower.position
        if let id = session?.scriptID {
            library.update(id) { $0.stoppedAt = position > 0 && position < follower.script.words.count ? position : nil }
        }
        if var session, session.reads.contains(where: { !$0.arrivals.isEmpty }) {
            session.length = clock
            library.save(session)
        }
        session = nil
    }

    func perform(_ action: PedalAction) {
        guard isPrompting else { return }
        switch action {
        case .back: move(.back)
        case .next: move(.next)
        case .top: move(.top)
        case .rolling: move(.rolling)
        case .pause:
            if status == .held {
                move(.resume)
            } else if status.isStopped {
                run()
            } else {
                pause()
            }
        }
    }

    func jump(toCharacter character: Int) { jump(to: follower.script.wordIndex(at: character)) }

    func jump(to word: Int) {
        follower.jump(to: word)
        didPerform(nil)
        listener.forgetAudio()
    }

    /// Seconds since prompting started.
    private var clock: Double { Date.now.timeIntervalSince(startedAt) }

    private func move(_ command: PrompterCommand) {
        follower.perform(command)
        didPerform(command)
        listener.forgetAudio()
    }

    private func hear(_ text: String, spokenAt time: Double) {
        transcript = text
        guard let command = follower.hear(text, at: time) else {
            session?.follow(to: follower.position, in: follower.script, at: clock)
            return
        }
        didPerform(command)
        // Keep any words already spoken after the command.
        listener.forgetTranscript()
    }

    private func didPerform(_ command: PrompterCommand?) {
        switch command {
        case .rolling: session?.rolledAt = clock
        case .pause:
            status = .held
            stopWatchingForSilence()  // People go quiet on purpose here.
        default:
            if command == .resume {
                status = .listening
                watchForSilence()
            }
            session?.jump(to: follower.position, at: clock)
        }
        transcript = ""
        lastAction = command.flatMap(Self.confirmation)
        actionReset?.cancel()
        actionReset = Task {
            try? await Task.sleep(for: .seconds(2))
            if !Task.isCancelled { lastAction = nil }
        }
    }

    private static func confirmation(of command: PrompterCommand) -> String? {
        switch command {
        case .top: "Back to top"
        case .back: "Back"
        case .next: "Skipped"
        case .rolling: "Camera rolling"
        case .resume: "Resumed"
        case .pause: nil  // The status says so for as long as it lasts.
        }
    }

    private func run() {
        halt()
        transcript = ""
        if follower.isPaused {
            // Voice stopped working, or steady scrolling was chosen, during a voice pause.
            follower.perform(.resume)
            session?.jump(to: follower.position, at: clock)
        }
        switch settings.scrollMode {
        case .voice: listen()
        case .steady: scrollSteadily()
        }
    }

    private func pause() {
        halt()
        status = .paused
    }

    private func halt() {
        listener.stop()
        stopWatchingForSilence()
        steadyScroll?.cancel()
        steadyScroll = nil
    }

    private func listen() {
        status = .starting
        follower.beginListening()
        // Bias recognition toward the script's names and jargon. Apple recommends at most 100 phrases.
        var seen = Set<String>()
        let vocabulary = follower.script.words.map(\.key).filter { $0.count > 5 && seen.insert($0).inserted }
        let commands = ["prompter"] + PrompterCommand.allCases.map { "prompter \($0.rawValue)" }
        let hints = commands + vocabulary.prefix(100 - commands.count)
        Task { await listener.start(hints: hints) }
    }

    private func scrollSteadily() {
        status = .countdown(3)
        steadyScroll = Task {
            for count in [2, 1, 0] {
                try? await Task.sleep(for: .seconds(1))
                if Task.isCancelled { return }
                status = count > 0 ? .countdown(count) : .scrolling
            }
            while follower.position < follower.script.words.count {
                try? await Task.sleep(for: .seconds(60 / settings.steadySpeed))
                if Task.isCancelled { return }
                follower.jump(to: follower.position + 1)
                session?.follow(to: follower.position, in: follower.script, at: clock)
            }
            status = .paused
        }
    }

    private func claimPedal() {
        unavailablePedals = pedalKeys.register(settings.pedal)
    }
}

// MARK: - Microphone level

extension AppModel {
    /// The microphone macOS is using.
    var microphoneName: String { AVCaptureDevice.default(for: .audio)?.localizedName ?? "your microphone" }

    private func receive(decibels: Double) {
        // Map -50 dB...0 dB to 0...1.
        level = max(0, min(1, (decibels + 50) / 50))
        silence.receive(decibels: decibels, at: clock)
        if hearsNothing, !silence.isSilent(at: clock) { hearsNothing = false }
    }

    private func watchForSilence() {
        stopWatchingForSilence()
        silence = SilenceDetector(since: clock)
        silenceWatch = Task {
            while true {
                try? await Task.sleep(for: .seconds(0.25))
                if Task.isCancelled { return }
                hearsNothing = silence.isSilent(at: clock)
            }
        }
    }

    private func stopWatchingForSilence() {
        silenceWatch?.cancel()
        silenceWatch = nil
        hearsNothing = false
    }
}

// MARK: - Scripts

extension AppModel {
    var selectedScript: Script? { library.scripts.first { $0.id == selection } }

    func addScript() {
        let blank = library.scripts.first { $0.text.isEmpty && $0.name == nil }
        selection = (blank ?? library.add()).id
        showsCuts = false
    }

    func importFiles(_ urls: [URL]) {
        if let script = library.importFiles(urls) {
            selection = script.id
            showsCuts = false
        }
    }

    func delete(_ script: Script) {
        let index = library.scripts.firstIndex(of: script) ?? 0
        library.delete(script)
        if selection == script.id { selection = library.scripts[min(index, library.scripts.count - 1)].id }
    }
}

extension NSScreen {
    var uuid: String? {
        guard let number = deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID,
              let uuid = CGDisplayCreateUUIDFromDisplayID(number)?.takeRetainedValue() else { return nil }
        return CFUUIDCreateString(nil, uuid) as String
    }
}
