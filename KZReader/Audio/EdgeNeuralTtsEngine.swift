import Foundation
import AVFoundation
import CryptoKit

struct EdgeSynthClip {
    let data: Data
    let fromCache: Bool
}

enum EdgeSynthResult {
    case success(EdgeSynthClip)
    case failure(message: String, httpCode: Int?)
}

final class EdgeNeuralTtsEngine: NSObject, AVAudioPlayerDelegate {
    private static let trustedClientToken = "6A5AA1D4EAFF4E9FB37E23D68491D6F4"
    private static let chromiumFullVersion = "143.0.3650.75"
    private static let chromiumMajor = "143"
    private static let secMsGecVersion = "1-\(chromiumFullVersion)"
    private static let edgeOrigin = "chrome-extension://jdiccldimpdaibmpdkjnbmckianbfold"
    private static let edgeUA = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/\(chromiumMajor).0.0.0 Safari/537.36 Edg/\(chromiumMajor).0.0.0"
    private static let winEpochSeconds: Int64 = 11_644_473_600
    private static let outputFormat = "audio-24khz-48kbitrate-mono-mp3"

    private let endpoints: [(baseUrl: String, tokenParam: String)] = [
        ("wss://speech.platform.bing.com/consumer/speech/synthesize/readaloud/edge/v1", "TrustedClientToken"),
        ("wss://api.msedgeservices.com/tts/cognitiveservices/websocket/v1", "Ocp-Apim-Subscription-Key")
    ]

    let diskCache = NovelTtsAudioCache()
    private var ramCache: [String: Data] = [:]
    private var ramOrder: [String] = []
    private let cacheLock = NSLock()
    private var clockSkewSeconds: Int64 = 0

    private var activePlayer: AVAudioPlayer?
    private var progressTimer: Timer?
    private var playbackCompletion: ((Bool) -> Void)?
    private var currentProgressCallback: ((Double) -> Void)?
    private var stopFlag = false

    func cacheStats() -> TtsAudioCacheStats { diskCache.stats() }

    func clearAllCaches() -> TtsAudioCacheStats {
        cacheLock.lock(); ramCache.removeAll(); ramOrder.removeAll(); cacheLock.unlock()
        return diskCache.clearAll()
    }

    func synthesize(
        batchText: String,
        voice: EdgeVietnameseVoicePreset,
        style: NovelStorytellingStyle,
        cleanPacing: Bool,
        bypassCache: Bool = false
    ) async -> EdgeSynthResult {
        let paragraphs = batchText
            .components(separatedBy: "\n\n")
            .map { NovelNarrationPreprocessor.cleanForNarration($0, enabled: cleanPacing) }
            .filter { !$0.isEmpty }
        guard !paragraphs.isEmpty else {
            return .failure(message: "Đoạn văn trống.", httpCode: nil)
        }
        let normalized = paragraphs.joined(separator: "\n\n")
        let key = diskCache.buildKey(voiceShortName: voice.shortName, styleName: style.rawValue, cleanPacing: cleanPacing, text: normalized)

        if !bypassCache {
            cacheLock.lock()
            let ramHit = ramCache[key]
            cacheLock.unlock()
            if let hit = ramHit {
                return .success(EdgeSynthClip(data: hit, fromCache: true))
            }
            if let diskHit = diskCache.get(key: key) {
                storeRam(key: key, data: diskHit)
                return .success(EdgeSynthClip(data: diskHit, fromCache: true))
            }
        }

        let ssml = buildSsml(paragraphs: paragraphs, voice: voice, style: style)
        var lastError: EdgeSynthResult = .failure(message: "Không kết nối được Edge Neural.", httpCode: nil)

        for ep in endpoints {
            let res = await runWebSocket(endpoint: ep, ssml: ssml)
            if case .success(let clip) = res {
                storeRam(key: key, data: clip.data)
                diskCache.put(key: key, data: clip.data)
                return res
            }
            lastError = res
            if case .failure(_, let code) = res, code == 403 {
                let retry = await runWebSocket(endpoint: ep, ssml: ssml)
                if case .success(let clip) = retry {
                    storeRam(key: key, data: clip.data)
                    diskCache.put(key: key, data: clip.data)
                    return retry
                }
                lastError = retry
            }
        }
        return lastError
    }

    private func runWebSocket(endpoint: (baseUrl: String, tokenParam: String), ssml: String) async -> EdgeSynthResult {
        let connId = UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
        let reqId = UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
        let muid = UUID().uuidString.replacingOccurrences(of: "-", with: "").uppercased()
        let gec = generateSecMsGec()

        let urlStr = "\(endpoint.baseUrl)?\(endpoint.tokenParam)=\(Self.trustedClientToken)&Sec-MS-GEC=\(gec)&Sec-MS-GEC-Version=\(Self.secMsGecVersion)&ConnectionId=\(connId)"
        guard let url = URL(string: urlStr) else {
            return .failure(message: "URL WebSocket không hợp lệ.", httpCode: nil)
        }

        var req = URLRequest(url: url, timeoutInterval: 24)
        req.setValue(Self.edgeUA, forHTTPHeaderField: "User-Agent")
        req.setValue(Self.edgeOrigin, forHTTPHeaderField: "Origin")
        req.setValue("no-cache", forHTTPHeaderField: "Pragma")
        req.setValue("no-cache", forHTTPHeaderField: "Cache-Control")
        req.setValue("vi-VN,vi;q=0.9,en-US;q=0.8,en;q=0.7", forHTTPHeaderField: "Accept-Language")
        req.setValue("muid=\(muid);", forHTTPHeaderField: "Cookie")

        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 24
        let session = URLSession(configuration: config)
        let ws = session.webSocketTask(with: req)
        ws.resume()
        defer {
            ws.cancel(with: .normalClosure, reason: nil)
            session.invalidateAndCancel()
        }

        let ts = formatJsDateUtc()
        let configMsg = "X-Timestamp:\(ts)\r\nContent-Type:application/json; charset=utf-8\r\nPath:speech.config\r\n\r\n" +
            "{\"context\":{\"synthesis\":{\"audio\":{\"metadataoptions\":{\"sentenceBoundaryEnabled\":\"false\",\"wordBoundaryEnabled\":\"false\"},\"outputFormat\":\"\(Self.outputFormat)\"}}}}"
        let ssmlMsg = "X-RequestId:\(reqId)\r\nContent-Type:application/ssml+xml\r\nX-Timestamp:\(ts)Z\r\nPath:ssml\r\n\r\n\(ssml)"

        do {
            try await ws.send(.string(configMsg))
            try await ws.send(.string(ssmlMsg))

            var audioData = Data()
            while true {
                let msg = try await ws.receive()
                switch msg {
                case .string(let txt):
                    if txt.lowercased().contains("path:turn.end") {
                        if !audioData.isEmpty {
                            return .success(EdgeSynthClip(data: audioData, fromCache: false))
                        }
                        return .failure(message: "Edge Neural không trả về âm thanh.", httpCode: nil)
                    }
                case .data(let raw):
                    if let payload = extractAudioPayload(from: raw), !payload.isEmpty {
                        audioData.append(payload)
                    }
                @unknown default:
                    break
                }
            }
        } catch {
            if let httpResp = ws.response as? HTTPURLResponse {
                if httpResp.statusCode == 403 {
                    adjustClockSkew(from: httpResp)
                }
                return .failure(message: "Máy chủ Edge Neural trả về HTTP \(httpResp.statusCode).", httpCode: httpResp.statusCode)
            }
            return .failure(message: "Lỗi kết nối Edge Neural: \(error.localizedDescription)", httpCode: nil)
        }
    }

    func play(clip: EdgeSynthClip, speed: Float, onProgress: @escaping (Double) -> Void) async -> Bool {
        await MainActor.run {
            self.stopPlayback()
            self.stopFlag = false
            self.currentProgressCallback = onProgress
        }

        return await withCheckedContinuation { continuation in
            DispatchQueue.main.async {
                do {
                    try AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio, options: [.mixWithOthers])
                    try AVAudioSession.sharedInstance().setActive(true)
                    let player = try AVAudioPlayer(data: clip.data)
                    player.delegate = self
                    player.enableRate = true
                    player.rate = min(2.0, max(0.6, speed))
                    player.prepareToPlay()
                    self.activePlayer = player
                    self.playbackCompletion = { finished in
                        continuation.resume(returning: finished)
                    }
                    player.play()
                    onProgress(0)
                    self.progressTimer = Timer.scheduledTimer(withTimeInterval: 0.08, repeats: true) { [weak self] _ in
                        guard let self = self, let p = self.activePlayer, p.duration > 0 else { return }
                        let frac = min(1.0, max(0.0, p.currentTime / p.duration))
                        self.currentProgressCallback?(frac)
                    }
                } catch {
                    continuation.resume(returning: false)
                }
            }
        }
    }

    func updateSpeed(_ speed: Float) {
        DispatchQueue.main.async {
            self.activePlayer?.rate = min(2.0, max(0.6, speed))
        }
    }

    func stopPlayback() {
        stopFlag = true
        progressTimer?.invalidate()
        progressTimer = nil
        if let p = activePlayer {
            p.delegate = nil
            p.stop()
            activePlayer = nil
        }
        if let cb = playbackCompletion {
            playbackCompletion = nil
            cb(false)
        }
    }

    func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        progressTimer?.invalidate()
        progressTimer = nil
        activePlayer = nil
        currentProgressCallback?(1.0)
        if let cb = playbackCompletion {
            playbackCompletion = nil
            cb(flag && !stopFlag)
        }
    }

    private func storeRam(key: String, data: Data) {
        cacheLock.lock()
        defer { cacheLock.unlock() }
        ramCache[key] = data
        ramOrder.removeAll { $0 == key }
        ramOrder.append(key)
        while ramOrder.count > 12 {
            let old = ramOrder.removeFirst()
            ramCache.removeValue(forKey: old)
        }
    }

    private func generateSecMsGec() -> String {
        let unix = Int64(Date().timeIntervalSince1970) + clockSkewSeconds
        var ticks = unix + Self.winEpochSeconds
        ticks -= ticks % 300
        let fileTime = ticks * 10_000_000
        let payload = "\(fileTime)\(Self.trustedClientToken)"
        let digest = SHA256.hash(data: Data(payload.utf8))
        return digest.map { String(format: "%02X", $0) }.joined()
    }

    private func adjustClockSkew(from response: HTTPURLResponse) {
        guard let dateStr = response.value(forHTTPHeaderField: "Date") else { return }
        let fmt = DateFormatter()
        fmt.locale = Locale(identifier: "en_US_POSIX")
        fmt.timeZone = TimeZone(abbreviation: "GMT")
        fmt.dateFormat = "EEE, dd MMM yyyy HH:mm:ss zzz"
        if let serverDate = fmt.date(from: dateStr) {
            clockSkewSeconds = Int64(serverDate.timeIntervalSince1970) - Int64(Date().timeIntervalSince1970)
        }
    }

    private func extractAudioPayload(from raw: Data) -> Data? {
        guard raw.count >= 4 else { return nil }
        let headerLen = (Int(raw[0]) << 8) | Int(raw[1])
        let start = 2 + headerLen
        if headerLen > 0 && start <= raw.count {
            let headerData = raw.subdata(in: 2..<start)
            if let headerStr = String(data: headerData, encoding: .utf8),
               headerStr.lowercased().contains("path:audio") {
                return raw.subdata(in: start..<raw.count)
            }
            return nil
        }
        return nil
    }

    private func buildSsml(paragraphs: [String], voice: EdgeVietnameseVoicePreset, style: NovelStorytellingStyle) -> String {
        let ratePct = max(-30, min(30, style.edgeRateDeltaPercent))
        let rateStr = ratePct >= 0 ? "+\(ratePct)%" : "\(ratePct)%"
        let pitchHz = max(-20, min(20, style.edgePitchDeltaHz))
        let pitchStr = pitchHz >= 0 ? "+\(pitchHz)Hz" : "\(pitchHz)Hz"

        let body = paragraphs.map { p -> String in
            let esc = escapeXml(p)
            return (esc.hasSuffix(".") || esc.hasSuffix("!") || esc.hasSuffix("?")) ? esc : "\(esc)."
        }.joined(separator: "\n")

        return "<speak version='1.0' xmlns='http://www.w3.org/2001/10/synthesis' xml:lang='vi-VN'>" +
            "<voice name='\(voice.shortName)'>" +
            "<prosody pitch='\(pitchStr)' rate='\(rateStr)' volume='+0%'>" +
            body +
            "</prosody></voice></speak>"
    }

    private func escapeXml(_ s: String) -> String {
        s.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
            .replacingOccurrences(of: "'", with: "&apos;")
    }

    private func formatJsDateUtc() -> String {
        let fmt = DateFormatter()
        fmt.locale = Locale(identifier: "en_US_POSIX")
        fmt.timeZone = TimeZone(abbreviation: "UTC")
        fmt.dateFormat = "EEE MMM dd yyyy HH:mm:ss 'GMT+0000 (Coordinated Universal Time)'"
        return fmt.string(from: Date())
    }
}
