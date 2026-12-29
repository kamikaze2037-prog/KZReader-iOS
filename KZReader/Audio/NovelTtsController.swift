import Foundation
import AVFoundation
import Combine

@MainActor
final class NovelTtsController: NSObject, ObservableObject, AVSpeechSynthesizerDelegate {
    @Published private(set) var isSpeaking: Bool = false
    @Published private(set) var isPaused: Bool = false
    @Published private(set) var isSynthesizing: Bool = false
    @Published private(set) var activeParagraphIndex: Int = -1
    @Published private(set) var runningEngine: NovelTtsEngineMode = .edgeNeural
    @Published private(set) var sleepTimerMode: TtsSleepTimerMode = .off
    @Published private(set) var sleepTimerRemainingSec: Int? = nil
    @Published private(set) var statusBanner: String? = nil
    @Published private(set) var cacheStats: TtsAudioCacheStats = .init()
    @Published private(set) var deviceVoices: [DeviceVoiceInfo] = []
    @Published private(set) var diagnostic: TtsProviderDiagnostic? = nil

    let edgeEngine = EdgeNeuralTtsEngine()
    private let synthesizer = AVSpeechSynthesizer()
    private var paragraphs: [String] = []
    private var settings: NovelReaderSettings = .init()
    private var loopTask: Task<Void, Never>?
    private var sleepTimerTask: Task<Void, Never>?
    private var speechContinuation: CheckedContinuation<Bool, Never>?
    var onChapterFinished: (() -> Void)?

    override init() {
        super.init()
        synthesizer.delegate = self
        refreshDeviceVoices()
        cacheStats = edgeEngine.cacheStats()
    }

    func refreshDeviceVoices() {
        let viVoices = AVSpeechSynthesisVoice.speechVoices().filter {
            $0.language.lowercased().hasPrefix("vi")
        }
        deviceVoices = viVoices.map { v in
            DeviceVoiceInfo(
                identifier: v.identifier,
                displayName: v.name,
                localeLabel: v.language,
                isHighQuality: v.quality == .enhanced
            )
        }
    }

    func updateSettings(_ newSettings: NovelReaderSettings) {
        settings = newSettings
        edgeEngine.updateSpeed(newSettings.ttsSpeed)
    }

    func start(paragraphs: [String], from index: Int, settings: NovelReaderSettings) {
        stop()
        self.paragraphs = paragraphs
        self.settings = settings
        guard !paragraphs.isEmpty else { return }
        let startIdx = max(0, min(paragraphs.count - 1, index))
        activeParagraphIndex = startIdx
        isSpeaking = true
        isPaused = false
        statusBanner = nil

        loopTask = Task { [weak self] in
            guard let self = self else { return }
            await self.runNarrationLoop(startIndex: startIdx)
        }
    }

    private func runNarrationLoop(startIndex: Int) async {
        var cursor = startIndex
        while !Task.isCancelled && cursor < paragraphs.count {
            if isPaused {
                try? await Task.sleep(nanoseconds: 150_000_000)
                continue
            }

            if settings.ttsEngineMode == .edgeNeural {
                guard let batch = NovelNarrationPreprocessor.buildBatch(
                    paragraphs: paragraphs,
                    startIndex: cursor,
                    maxChars: 850,
                    cleanAndDialoguePacing: settings.ttsCleanAndDialoguePacing
                ) else { break }

                runningEngine = .edgeNeural
                isSynthesizing = true
                activeParagraphIndex = batch.startIndex
                let res = await edgeEngine.synthesize(
                    batchText: batch.combinedText,
                    voice: settings.ttsEdgeVoice,
                    style: settings.ttsStorytellingStyle,
                    cleanPacing: settings.ttsCleanAndDialoguePacing
                )
                isSynthesizing = false
                if Task.isCancelled { break }

                switch res {
                case .success(let clip):
                    cacheStats = edgeEngine.cacheStats()
                    // Prefetch next batch in background
                    if let nextBatch = NovelNarrationPreprocessor.buildBatch(
                        paragraphs: paragraphs,
                        startIndex: batch.endIndex + 1,
                        maxChars: 850,
                        cleanAndDialoguePacing: settings.ttsCleanAndDialoguePacing
                    ) {
                        let voice = settings.ttsEdgeVoice
                        let style = settings.ttsStorytellingStyle
                        let clean = settings.ttsCleanAndDialoguePacing
                        let engine = edgeEngine
                        Task.detached(priority: .utility) {
                            _ = await engine.synthesize(batchText: nextBatch.combinedText, voice: voice, style: style, cleanPacing: clean)
                        }
                    }

                    let completed = await edgeEngine.play(clip: clip, speed: settings.ttsSpeed) { [weak self] frac in
                        Task { @MainActor in
                            guard let self = self else { return }
                            self.activeParagraphIndex = batch.resolveParagraphIndex(progressFraction: frac)
                        }
                    }
                    if !completed && !Task.isCancelled {
                        if isPaused { continue } else { break }
                    }
                    cursor = batch.endIndex + 1

                case .failure(let msg, _):
                    if settings.ttsAutoFallbackOffline {
                        statusBanner = "Edge AI bận — tự chuyển sang giọng Offline máy"
                        runningEngine = .offlineDevice
                        let ok = await speakOfflineParagraph(paragraphs[cursor])
                        if !ok || Task.isCancelled { break }
                        cursor += 1
                    } else {
                        statusBanner = msg
                        stop()
                        return
                    }
                }
            } else {
                runningEngine = .offlineDevice
                activeParagraphIndex = cursor
                let ok = await speakOfflineParagraph(paragraphs[cursor])
                if !ok || Task.isCancelled {
                    if isPaused { continue } else { break }
                }
                cursor += 1
            }

            if settings.ttsParagraphPauseMs > 0 && cursor < paragraphs.count {
                try? await Task.sleep(nanoseconds: UInt64(settings.ttsParagraphPauseMs) * 1_000_000)
            }
        }

        if !Task.isCancelled && cursor >= paragraphs.count {
            let shouldAutoNext = settings.ttsAutoNextChapter && sleepTimerMode != .endOfChapter
            if sleepTimerMode == .endOfChapter {
                cycleSleepTimerTo(.off)
            }
            stop()
            if shouldAutoNext {
                onChapterFinished?()
            }
        }
    }

    private func speakOfflineParagraph(_ raw: String) async -> Bool {
        let text = NovelNarrationPreprocessor.cleanForNarration(raw, enabled: settings.ttsCleanAndDialoguePacing)
        guard !text.isEmpty else { return true }
        return await withCheckedContinuation { continuation in
            self.speechContinuation = continuation
            let utterance = AVSpeechUtterance(string: text)
            if !settings.ttsDeviceVoiceId.isEmpty, let chosen = AVSpeechSynthesisVoice(identifier: settings.ttsDeviceVoiceId) {
                utterance.voice = chosen
            } else {
                utterance.voice = AVSpeechSynthesisVoice(language: "vi-VN")
            }
            let baseRate = AVSpeechUtteranceDefaultSpeechRate
            utterance.rate = min(AVSpeechUtteranceMaximumSpeechRate, max(AVSpeechUtteranceMinimumSpeechRate, baseRate * settings.ttsSpeed * settings.ttsStorytellingStyle.offlineRateMultiplier))
            utterance.pitchMultiplier = min(1.5, max(0.7, settings.ttsPitch + settings.ttsStorytellingStyle.offlinePitchOffset))
            try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio, options: [.mixWithOthers])
            try? AVAudioSession.sharedInstance().setActive(true)
            self.synthesizer.speak(utterance)
        }
    }

    func togglePauseResume() {
        guard isSpeaking else { return }
        if isPaused {
            isPaused = false
            synthesizer.continueSpeaking()
        } else {
            isPaused = true
            edgeEngine.stopPlayback()
            synthesizer.pauseSpeaking(at: .word)
        }
    }

    func prevParagraph() {
        guard isSpeaking else { return }
        let target = max(0, activeParagraphIndex - 1)
        start(paragraphs: paragraphs, from: target, settings: settings)
    }

    func nextParagraph() {
        guard isSpeaking else { return }
        let target = min(max(0, paragraphs.count - 1), activeParagraphIndex + 1)
        start(paragraphs: paragraphs, from: target, settings: settings)
    }

    func stop() {
        loopTask?.cancel()
        loopTask = nil
        edgeEngine.stopPlayback()
        synthesizer.stopSpeaking(at: .immediate)
        if let cont = speechContinuation {
            speechContinuation = nil
            cont.resume(returning: false)
        }
        isSpeaking = false
        isPaused = false
        isSynthesizing = false
        activeParagraphIndex = -1
    }

    func cycleSleepTimer() {
        cycleSleepTimerTo(sleepTimerMode.next())
    }

    func cycleSleepTimerTo(_ mode: TtsSleepTimerMode) {
        sleepTimerTask?.cancel()
        sleepTimerTask = nil
        sleepTimerMode = mode
        if mode.minutes > 0 {
            sleepTimerRemainingSec = mode.minutes * 60
            sleepTimerTask = Task { [weak self] in
                while let self = self, !Task.isCancelled, let rem = self.sleepTimerRemainingSec, rem > 0 {
                    try? await Task.sleep(nanoseconds: 1_000_000_000)
                    if !Task.isCancelled {
                        self.sleepTimerRemainingSec = rem - 1
                    }
                }
                if !Task.isCancelled {
                    self?.stop()
                    self?.sleepTimerMode = .off
                    self?.sleepTimerRemainingSec = nil
                }
            }
        } else {
            sleepTimerRemainingSec = nil
        }
    }

    func clearAudioCache() {
        cacheStats = edgeEngine.clearAllCaches()
    }

    func testVoicePreview(settings: NovelReaderSettings) async {
        self.settings = settings
        diagnostic = TtsProviderDiagnostic(provider: settings.ttsEngineMode, isTesting: true, message: "Đang kiểm tra giọng đọc...")
        let sample = "Chào bạn, đây là giọng đọc thử nghiệm Tiếng Việt trên ứng dụng KZReader."
        let start = StringUtils.nowMs()
        if settings.ttsEngineMode == .edgeNeural {
            let res = await edgeEngine.synthesize(batchText: sample, voice: settings.ttsEdgeVoice, style: settings.ttsStorytellingStyle, cleanPacing: true, bypassCache: true)
            let elapsed = StringUtils.nowMs() - start
            switch res {
            case .success(let clip):
                diagnostic = TtsProviderDiagnostic(provider: .edgeNeural, isTesting: false, isSuccess: true, message: "Kết nối Edge AI thành công (\(elapsed)ms)!", latencyMs: elapsed)
                _ = await edgeEngine.play(clip: clip, speed: settings.ttsSpeed) { _ in }
            case .failure(let msg, _):
                diagnostic = TtsProviderDiagnostic(provider: .edgeNeural, isTesting: false, isSuccess: false, message: msg, latencyMs: elapsed)
            }
        } else {
            diagnostic = TtsProviderDiagnostic(provider: .offlineDevice, isTesting: false, isSuccess: true, message: "Đang phát thử giọng Offline iOS (0ms)", latencyMs: 0)
            _ = await speakOfflineParagraph(sample)
        }
    }

    // MARK: - AVSpeechSynthesizerDelegate
    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        Task { @MainActor in
            if let cont = self.speechContinuation {
                self.speechContinuation = nil
                cont.resume(returning: true)
            }
        }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        Task { @MainActor in
            if let cont = self.speechContinuation {
                self.speechContinuation = nil
                cont.resume(returning: false)
            }
        }
    }
}
