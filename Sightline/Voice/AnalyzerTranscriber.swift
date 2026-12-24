@preconcurrency import AVFoundation
import SightlineCore
import Speech

/// macOS 26 and later: Apple's `SpeechAnalyzer`, which reports words with their times.
@available(macOS 26, *)
final class AnalyzerTranscriber: Transcriber {
    var onTranscript: (String, Double) -> Void = { _, _ in }
    var onFailure: (String) -> Void = { _ in }

    private var analyzer: SpeechAnalyzer?
    private var feed: Feed?
    private var results: Task<Void, Never>?
    private var memory = TranscriptMemory()

    func start(hints: [String], onDownload: () -> Void) async throws -> any AudioSink {
        guard let locale = await DictationTranscriber.supportedLocale(equivalentTo: .current) else {
            throw SpeechError("Following your voice isn’t available in this Mac’s language. You can still scroll steadily.")
        }
        let module = DictationTranscriber(
            locale: locale, contentHints: [], transcriptionOptions: [],
            reportingOptions: [.volatileResults, .frequentFinalization], attributeOptions: [.audioTimeRange]
        )
        do {
            if let download = try await AssetInventory.assetInstallationRequest(supporting: [module]) {
                onDownload()
                try await download.downloadAndInstall()
            }
        } catch {
            throw SpeechError("""
                Apple’s speech model couldn’t download. Check your internet connection, then press Listen. \
                You can also scroll steadily.
                """)
        }
        guard let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [module]) else {
            throw SpeechError("Apple’s speech model isn’t ready. Press Listen to try again.")
        }
        let analyzer = SpeechAnalyzer(modules: [module])
        let context = AnalysisContext()
        context.contextualStrings[.general] = hints
        try await analyzer.setContext(context)
        let (input, continuation) = AsyncStream.makeStream(of: AnalyzerInput.self)
        try await analyzer.start(inputSequence: input)
        self.analyzer = analyzer
        let feed = Feed(format: format, continuation: continuation)
        self.feed = feed

        results = Task { [weak self] in
            do {
                for try await result in module.results {
                    guard let self, !Task.isCancelled else { return }
                    let end = result.range.end.seconds
                    // The result's own end can be seconds after the last word, once it is final.
                    let spokenAt = result.text.runs.compactMap(\.audioTimeRange).last?.end.seconds ?? end
                    if let heard = memory.receive(
                        String(result.text.characters), end: end, spokenAt: spokenAt, isFinal: result.isFinal
                    ) { onTranscript(heard, spokenAt) }
                }
            } catch {
                if !Task.isCancelled {
                    self?.onFailure("Speech recognition stopped: \(error.localizedDescription) Press Listen to resume.")
                }
            }
        }
        return feed
    }

    func forgetTranscript() { memory.forgetReported() }
    func forgetAudio() { memory.forget(until: feed?.seconds ?? 0) }

    func stop() {
        results?.cancel()
        results = nil
        feed?.finish()
        feed = nil
        if let analyzer { Task { await analyzer.cancelAndFinishNow() } }
        analyzer = nil
    }

    /// Converts microphone audio to the analyzer's format.
    private final class Feed: AudioSink, @unchecked Sendable {
        private let format: AVAudioFormat
        private let continuation: AsyncStream<AnalyzerInput>.Continuation
        private let lock = NSLock()
        private var converter: AVAudioConverter?
        private var frames: Int64 = 0

        init(format: AVAudioFormat, continuation: AsyncStream<AnalyzerInput>.Continuation) {
            self.format = format
            self.continuation = continuation
        }

        /// Length of the audio sent so far, on the same clock as the results.
        var seconds: Double { lock.withLock { Double(frames) / format.sampleRate } }

        func finish() { continuation.finish() }

        func append(_ buffer: AVAudioPCMBuffer) {
            lock.lock()
            defer { lock.unlock() }
            if converter?.inputFormat != buffer.format { converter = AVAudioConverter(from: buffer.format, to: format) }
            let capacity = AVAudioFrameCount(Double(buffer.frameLength) * format.sampleRate / buffer.format.sampleRate) + 64
            guard let converter, let output = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: capacity) else { return }
            nonisolated(unsafe) var isConsumed = false
            converter.convert(to: output, error: nil) { _, status in
                // "No data now" rather than "end of stream" keeps the resampler going across buffers.
                status.pointee = isConsumed ? .noDataNow : .haveData
                defer { isConsumed = true }
                return isConsumed ? nil : buffer
            }
            guard output.frameLength > 0 else { return }
            frames += Int64(output.frameLength)
            continuation.yield(AnalyzerInput(buffer: output))
        }
    }
}
