import AVFoundation
import PrompterCore
import Speech

/// Streams the microphone into Apple's on-device transcriber and reports what was said as it grows.
@MainActor
final class SpeechListener {
    /// What was said since the last command or jump. Words drop off the front as they become final.
    var onTranscript: (String) -> Void = { _ in }
    var onLevel: (Float) -> Void = { _ in }
    var onReady: () -> Void = {}
    var onDownload: () -> Void = {}
    var onFailure: (String) -> Void = { _ in }

    private let engine = AVAudioEngine()
    private var feed: AudioFeed?
    private var analyzer: SpeechAnalyzer?
    private var results: Task<Void, Never>?
    private var configurationObserver: NSObjectProtocol?
    /// Identifies the current run, so a run stopped while it was still starting goes no further.
    private var run = 0
    private var memory = TranscriptMemory()

    func start(hints: [String]) async {
        stop()
        let current = run
        guard await AVCaptureDevice.requestAccess(for: .audio) else {
            fail("Allow Sightline in System Settings › Privacy & Security › Microphone to follow your voice.", run: current)
            return
        }
        guard let locale = await DictationTranscriber.supportedLocale(equivalentTo: .current) else {
            fail("Following your voice isn’t available in this Mac’s language.", run: current)
            return
        }
        let transcriber = DictationTranscriber(
            locale: locale, contentHints: [], transcriptionOptions: [],
            reportingOptions: [.volatileResults, .frequentFinalization], attributeOptions: []
        )
        do {
            if let download = try await AssetInventory.assetInstallationRequest(supporting: [transcriber]) {
                if current == run { onDownload() }
                try await download.downloadAndInstall()
            }
        } catch {
            fail("The speech model couldn’t download. Check your internet connection, then press Listen.", run: current)
            return
        }
        do {
            guard let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [transcriber]) else {
                fail("The speech model isn’t ready. Press Listen to try again.", run: current)
                return
            }
            let analyzer = SpeechAnalyzer(modules: [transcriber])
            let context = AnalysisContext()
            context.contextualStrings[.general] = hints
            try await analyzer.setContext(context)
            let (input, continuation) = AsyncStream.makeStream(of: AnalyzerInput.self)
            try await analyzer.start(inputSequence: input)
            guard current == run else {
                await analyzer.cancelAndFinishNow()
                return
            }
            self.analyzer = analyzer
            feed = AudioFeed(format: format, continuation: continuation)
        } catch {
            fail("Speech recognition couldn’t start: \(error.localizedDescription)", run: current)
            return
        }

        results = Task { [weak self] in
            do {
                for try await result in transcriber.results {
                    guard let self, current == self.run else { return }
                    if let heard = self.memory.receive(
                        String(result.text.characters), end: result.range.end.seconds, isFinal: result.isFinal
                    ) { self.onTranscript(heard) }
                }
            } catch {
                self?.fail("Speech recognition stopped: \(error.localizedDescription) Press Listen to resume.", run: current)
            }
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
        if let feed {
            engine.stop()
            engine.inputNode.removeTap(onBus: 0)
            feed.finish()
        }
        feed = nil
        results?.cancel()
        results = nil
        if let analyzer { Task { await analyzer.cancelAndFinishNow() } }
        analyzer = nil
        memory = TranscriptMemory()
        onLevel(0)
    }

    /// Forgets the transcript reported so far. Speech after it still counts.
    func forgetTranscript() { memory.forgetReported() }

    /// Forgets everything spoken up to this moment, including words still being transcribed.
    func forgetAudio() { memory.forget(until: feed?.seconds ?? 0) }

    private func startEngine(run current: Int) {
        guard current == run, let feed else { return }
        let input = engine.inputNode
        input.removeTap(onBus: 0)
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else {
            fail("No microphone found. Choose one in System Settings › Sound › Input, then press Listen.", run: current)
            return
        }
        feed.install(on: input, format: format) { [weak self] level in
            Task { @MainActor in
                if let self, current == self.run { self.onLevel(level) }
            }
        }
        do {
            engine.prepare()
            try engine.start()
        } catch {
            fail("The microphone couldn’t start: \(error.localizedDescription)", run: current)
        }
    }

    private func fail(_ message: String, run failed: Int) {
        guard failed == run else { return }
        stop()
        onFailure(message)
    }
}

/// Converts microphone audio to the transcriber's format on the audio thread.
private final class AudioFeed: @unchecked Sendable {
    private let format: AVAudioFormat
    private let continuation: AsyncStream<AnalyzerInput>.Continuation
    private let lock = NSLock()
    private var frames: Int64 = 0

    init(format: AVAudioFormat, continuation: AsyncStream<AnalyzerInput>.Continuation) {
        self.format = format
        self.continuation = continuation
    }

    /// Length of the audio sent so far, on the same clock as the transcriber's results.
    var seconds: Double { lock.withLock { Double(frames) / format.sampleRate } }

    func finish() { continuation.finish() }

    func install(on node: AVAudioNode, format source: AVAudioFormat, onLevel: @escaping @Sendable (Float) -> Void) {
        let converter = AVAudioConverter(from: source, to: format)
        node.installTap(onBus: 0, bufferSize: 1024, format: source) { [self] buffer, _ in
            if let converter { send(buffer, through: converter) }
            guard let samples = buffer.floatChannelData?[0], buffer.frameLength > 0 else { return }
            let count = Int(buffer.frameLength)
            let power = (0..<count).reduce(Float(0)) { $0 + samples[$1] * samples[$1] } / Float(count)
            // Map -50 dB...0 dB to 0...1.
            onLevel(max(0, min(1, (10 * log10(max(power, 1e-9)) + 50) / 50)))
        }
    }

    private func send(_ buffer: AVAudioPCMBuffer, through converter: AVAudioConverter) {
        let capacity = AVAudioFrameCount(Double(buffer.frameLength) * format.sampleRate / buffer.format.sampleRate) + 64
        guard let output = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: capacity) else { return }
        var isConsumed = false
        converter.convert(to: output, error: nil) { _, status in
            // "No data now" rather than "end of stream" keeps the resampler going across buffers.
            status.pointee = isConsumed ? .noDataNow : .haveData
            defer { isConsumed = true }
            return isConsumed ? nil : buffer
        }
        guard output.frameLength > 0 else { return }
        lock.withLock { frames += Int64(output.frameLength) }
        continuation.yield(AnalyzerInput(buffer: output))
    }
}
