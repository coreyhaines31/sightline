import AVFoundation

/// Turns speech into text on this Mac, never on a server.
@MainActor
protocol Transcriber: AnyObject {
    /// What was said since the last command or jump, and when its last word was spoken, in seconds on a
    /// clock that is steady until the next `start`. Words may drop off the front as time passes.
    var onTranscript: (String, Double) -> Void { get set }
    var onFailure: (String) -> Void { get set }

    /// Gets ready to listen and returns where the microphone's audio goes.
    func start(hints: [String], onDownload: () -> Void) async throws -> any AudioSink
    /// Forgets the transcript reported so far. Speech after it still counts.
    func forgetTranscript()
    /// Forgets everything spoken up to this moment, including words still being transcribed.
    func forgetAudio()
    func stop()
}

/// Takes microphone buffers on the audio thread.
protocol AudioSink: Sendable {
    func append(_ buffer: AVAudioPCMBuffer)
}

struct SpeechError: LocalizedError {
    let errorDescription: String?
    init(_ message: String) { errorDescription = message }
}

/// Runs the microphone and hands it to the best transcriber this Mac has.
@MainActor
final class SpeechListener {
    var onTranscript: (String, Double) -> Void = { _, _ in }
    var onLevel: (Double) -> Void = { _ in }
    var onReady: () -> Void = {}
    var onDownload: () -> Void = {}
    var onFailure: (String) -> Void = { _ in }

    private let engine = AVAudioEngine()
    private var transcriber: (any Transcriber)?
    private var sink: (any AudioSink)?
    private var configurationObserver: NSObjectProtocol?
    /// Identifies the current run, so a run stopped while it was still starting goes no further.
    private var run = 0

    func start(hints: [String]) async {
        stop()
        let current = run
        guard await AVCaptureDevice.requestAccess(for: .audio) else {
            fail(
                "Allow Say The Lines in System Settings › Privacy & Security › Microphone to follow your voice.",
                run: current
            )
            return
        }
        guard current == run else { return }
        do {
            let sink = try await startTranscriber(hints: hints, run: current)
            guard current == run else { return }
            self.sink = sink
        } catch {
            fail(error.localizedDescription, run: current)
            return
        }
        // Connecting or unplugging a microphone stops the engine.
        configurationObserver = NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.startEngine(run: current) }
        }
        startEngine(run: current)
        if current == run { onReady() }
    }

    func stop() {
        run += 1
        if let configurationObserver { NotificationCenter.default.removeObserver(configurationObserver) }
        configurationObserver = nil
        if sink != nil {
            engine.stop()
            engine.inputNode.removeTap(onBus: 0)
        }
        sink = nil
        transcriber?.stop()
        transcriber = nil
        onLevel(0)
    }

    func forgetTranscript() { transcriber?.forgetTranscript() }
    func forgetAudio() { transcriber?.forgetAudio() }

    private func startTranscriber(hints: [String], run current: Int) async throws -> any AudioSink {
        guard #available(macOS 26, *) else { return try await start(RecognizerTranscriber(), hints: hints, run: current) }
        do {
            return try await start(AnalyzerTranscriber(), hints: hints, run: current)
        } catch {
            // The newer model may not download, or not know the language. The older recognizer often still works.
            guard current == run, let sink = try? await start(RecognizerTranscriber(), hints: hints, run: current) else {
                throw error
            }
            return sink
        }
    }

    private func start(
        _ transcriber: any Transcriber, hints: [String], run current: Int
    ) async throws -> any AudioSink {
        self.transcriber = transcriber
        transcriber.onTranscript = { [weak self] text, time in
            if let self, current == self.run { self.onTranscript(text, time) }
        }
        transcriber.onFailure = { [weak self] in self?.fail($0, run: current) }
        let sink = try await transcriber.start(hints: hints, onDownload: { if current == run { onDownload() } })
        // Stopped while it was starting, before there was anything to stop.
        if current != run { transcriber.stop() }
        return sink
    }

    private func startEngine(run current: Int) {
        guard current == run, let sink else { return }
        let input = engine.inputNode
        input.removeTap(onBus: 0)
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else {
            fail("No microphone found. Choose one in System Settings › Sound › Input, then press Listen.", run: current)
            return
        }
        input.installTap(onBus: 0, bufferSize: 1024, format: format, block: Self.tap(into: sink) { [weak self] level in
            Task { @MainActor in
                if let self, current == self.run { self.onLevel(level) }
            }
        })
        do {
            engine.prepare()
            try engine.start()
        } catch {
            fail("The microphone couldn’t start: \(error.localizedDescription)", run: current)
        }
    }

    /// Built outside the main actor because it runs on the audio thread.
    private nonisolated static func tap(
        into sink: any AudioSink, onLevel: @escaping @Sendable (Double) -> Void
    ) -> AVAudioNodeTapBlock {
        { buffer, _ in
            sink.append(buffer)
            guard let samples = buffer.floatChannelData?[0], buffer.frameLength > 0 else { return }
            let count = Int(buffer.frameLength)
            let power = (0..<count).reduce(Float(0)) { $0 + samples[$1] * samples[$1] } / Float(count)
            // Map -50 dB...0 dB to 0...1.
            onLevel(Double(max(0, min(1, (10 * log10(max(power, 1e-9)) + 50) / 50))))
        }
    }

    private func fail(_ message: String, run failed: Int) {
        guard failed == run else { return }
        stop()
        onFailure(message)
    }
}
