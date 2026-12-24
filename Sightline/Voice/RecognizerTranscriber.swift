import AVFoundation
import Speech

/// macOS 14 to 15: `SFSpeechRecognizer`, only where it can work on this Mac. It doesn't say when each word
/// was spoken, so forgetting means starting a new recognition task.
final class RecognizerTranscriber: Transcriber {
    var onTranscript: (String, Double) -> Void = { _, _ in }
    var onFailure: (String) -> Void = { _ in }

    private let recognizer = SFSpeechRecognizer()
    private let feed = Feed()
    private var task: SFSpeechRecognitionTask?
    private var hints: [String] = []
    private var isRunning = false
    /// Identifies the current task, so results from a replaced one are dropped.
    private var generation = 0
    private var startedAt = Date.now
    private var quickFailures = 0

    func start(hints: [String], onDownload: () -> Void) async throws -> any AudioSink {
        guard await Self.requestAccess() else {
            throw SpeechError("""
                Allow Say The Lines in System Settings › Privacy & Security › Speech Recognition to follow your voice.
                """)
        }
        guard let recognizer, recognizer.supportsOnDeviceRecognition else {
            throw SpeechError("""
                This Mac can’t recognize speech without sending it to Apple yet. Turn on Dictation in \
                System Settings › Keyboard, then press Listen. You can also scroll steadily.
                """)
        }
        guard recognizer.isAvailable else {
            throw SpeechError("Speech recognition isn’t available right now. Press Listen to try again.")
        }
        self.hints = hints
        isRunning = true
        quickFailures = 0
        listen()
        return feed
    }

    func forgetTranscript() { listen() }
    func forgetAudio() { listen() }

    func stop() {
        isRunning = false
        generation += 1
        feed.replace(with: nil)
        task?.cancel()
        task = nil
    }

    private func listen() {
        guard isRunning, let recognizer else { return }
        generation += 1
        startedAt = .now
        let current = generation
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        request.requiresOnDeviceRecognition = true
        request.contextualStrings = hints
        feed.replace(with: request)
        task?.cancel()
        task = Self.recognize(request, with: recognizer) { [weak self] transcript, error, ended in
            Task { @MainActor in self?.receive(transcript, error: error, ended: ended, generation: current) }
        }
    }

    private func receive(_ transcript: String?, error: (any Error)?, ended: Bool, generation current: Int) {
        guard current == generation else { return }
        if let transcript, !transcript.isEmpty {
            quickFailures = 0
            // Word times start over with each task, so use when it was reported.
            onTranscript(transcript, ProcessInfo.processInfo.systemUptime)
        }
        // onTranscript may have started a new task.
        guard ended, current == generation else { return }
        if let error {
            // Silence ends a task with an error too, but only after a while.
            quickFailures = Date.now.timeIntervalSince(startedAt) < 1 ? quickFailures + 1 : 0
            if Self.needsDictation(error) {
                return onFailure("Turn on Dictation in System Settings › Keyboard to follow your voice, then press Listen.")
            }
            if quickFailures == 5 {
                return onFailure("Speech recognition stopped: \(error.localizedDescription). Press Listen to try again.")
            }
        }
        // The delay keeps a failing recognizer from spinning.
        Task {
            if error != nil { try? await Task.sleep(for: .milliseconds(300)) }
            if current == generation { listen() }
        }
    }

    /// macOS reports on-device recognition as available even when this makes every request fail.
    private static func needsDictation(_ error: any Error) -> Bool {
        let error = error as NSError
        return error.domain == "kLSRErrorDomain" && error.code == 201
    }

    // The system calls these handlers on background queues, so they must not inherit the main actor.

    private nonisolated static func requestAccess() async -> Bool {
        await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { continuation.resume(returning: $0 == .authorized) }
        }
    }

    private nonisolated static func recognize(
        _ request: SFSpeechRecognitionRequest, with recognizer: SFSpeechRecognizer,
        handler: @escaping @Sendable (_ transcript: String?, _ error: (any Error)?, _ ended: Bool) -> Void
    ) -> SFSpeechRecognitionTask {
        recognizer.recognitionTask(with: request) { result, error in
            handler(result?.bestTranscription.formattedString, error, error != nil || result?.isFinal == true)
        }
    }

    /// Hands audio to whichever request is current.
    private final class Feed: AudioSink, @unchecked Sendable {
        private let lock = NSLock()
        private var request: SFSpeechAudioBufferRecognitionRequest?

        func replace(with next: SFSpeechAudioBufferRecognitionRequest?) {
            lock.withLock {
                request?.endAudio()
                request = next
            }
        }

        func append(_ buffer: AVAudioPCMBuffer) {
            lock.withLock { request?.append(buffer) }
        }
    }
}
