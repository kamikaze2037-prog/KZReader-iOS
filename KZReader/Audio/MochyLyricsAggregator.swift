import Foundation

final class MochyLyricsAggregator {
    private static let betterLyricsBase = "https://lyrics-api.boidu.dev"
    private static let lyricsPlusMirrors = [
        "https://lyricsplus.binimum.org",
        "https://lyricsplus.atomix.one",
        "https://lyricsplus-seven.vercel.app",
        "https://lyricsplus.prjktla.workers.dev"
    ]

    private let nctSource: NhacCuaTuiSource
    private let http = HTTPClient(timeout: 8)
    private var cache: [String: SongLyrics] = [:]
    private let lock = NSLock()

    init(nctSource: NhacCuaTuiSource) {
        self.nctSource = nctSource
    }

    func fetchLyrics(
        track: LocalAudioTrack,
        provider: LyricsProviderType = .auto,
        fallbackDurationMs: Int64 = 0,
        forceRefresh: Bool = false
    ) async -> SongLyrics {
        let dur = max(track.durationMs, fallbackDurationMs)
        let songKey = track.effectiveRemoteKey.isEmpty
            ? "local:\(track.title.lowercased())|\(track.artist.lowercased())"
            : track.effectiveRemoteKey
        let cacheKey = "\(songKey)|\(provider.rawValue)"

        if !forceRefresh {
            lock.lock(); let hit = cache[cacheKey]; lock.unlock()
            if let hit = hit, !hit.isEmpty {
                return hit
            }
        }

        let resolved: SongLyrics
        switch provider {
        case .auto:
            resolved = await fetchAutoBest(track: track, songKey: songKey, durationMs: dur)
        case .lyricsPlus:
            resolved = await fetchLyricsPlus(track: track, songKey: songKey, durationMs: dur) ?? empty(songKey, .lyricsPlus)
        case .betterLyrics:
            resolved = await fetchBetterLyrics(track: track, songKey: songKey, durationMs: dur) ?? empty(songKey, .betterLyrics)
        case .lrclib:
            let raw = await nctSource.fetchLrcLibLyricsOnly(track: track, fallbackDurationMs: dur)
            resolved = upgradePlainIfPossible(raw, songKey: songKey, durationMs: dur, fallbackProvider: .lrclib) ?? empty(songKey, .lrclib)
        case .nhaccuatui:
            let raw = await nctSource.fetchNctLyricsOnly(track: track, fallbackDurationMs: dur)
            resolved = upgradePlainIfPossible(raw, songKey: songKey, durationMs: dur, fallbackProvider: .nhaccuatui) ?? empty(songKey, .nhaccuatui)
        }

        if !resolved.isEmpty {
            lock.lock()
            cache[cacheKey] = resolved
            if provider == .auto && resolved.provider != .auto {
                cache["\(songKey)|\(resolved.provider.rawValue)"] = resolved
            }
            lock.unlock()
        }
        return resolved
    }

    private func fetchAutoBest(track: LocalAudioTrack, songKey: String, durationMs: Int64) async -> SongLyrics {
        async let lpTask = fetchLyricsPlus(track: track, songKey: songKey, durationMs: durationMs)
        async let blTask = fetchBetterLyrics(track: track, songKey: songKey, durationMs: durationMs)

        let lp = await lpTask
        if let lp = lp, lp.isWordSynced { return lp }
        let bl = await blTask
        if let bl = bl, bl.isWordSynced { return bl }

        async let nctTask: SongLyrics? = track.isOnline ? nctSource.fetchNctLyricsOnly(track: track, fallbackDurationMs: durationMs) : nil
        async let lrcTask = nctSource.fetchLrcLibLyricsOnly(track: track, fallbackDurationMs: durationMs)
        let nct = await nctTask
        let lrc = await lrcTask

        for candidate in [lp, bl, nct, lrc] {
            if let c = candidate, c.syncSource == .syncedLrc && !c.lines.isEmpty {
                return c
            }
        }
        let plain = [nct, lrc, lp, bl].compactMap { $0 }.first { !$0.isEmpty && !$0.plainText.isEmpty }
        return upgradePlainIfPossible(plain, songKey: songKey, durationMs: durationMs, fallbackProvider: plain?.provider ?? .auto)
            ?? empty(songKey, .auto)
    }

    private func upgradePlainIfPossible(_ lyrics: SongLyrics?, songKey: String, durationMs: Int64, fallbackProvider: LyricsProviderType) -> SongLyrics? {
        guard let lyrics = lyrics, !lyrics.isEmpty else { return nil }
        if lyrics.hasTimestamps { return lyrics }
        if durationMs >= 15000 && !lyrics.plainText.isEmpty {
            return nctSource.estimateTimingsFromPlain(
                songKey: songKey,
                rawPlain: lyrics.plainText,
                durationMs: durationMs,
                contributor: lyrics.contributor,
                provider: lyrics.provider == .auto ? fallbackProvider : lyrics.provider
            )
        }
        return lyrics
    }

    private func fetchLyricsPlus(track: LocalAudioTrack, songKey: String, durationMs: Int64) async -> SongLyrics? {
        let title = cleanQuery(track.title)
        guard !title.isEmpty else { return nil }
        let artist = cleanArtist(track.artist)
        var q = "/v2/lyrics/get?title=\(StringUtils.urlEncode(title))"
        if !artist.isEmpty { q += "&artist=\(StringUtils.urlEncode(artist))" }
        if durationMs >= 15000 && durationMs <= 1_800_000 { q += "&duration=\(durationMs / 1000)" }
        q += "&source=apple,lyricsplus,musixmatch-word,spotify"

        for mirror in Self.lyricsPlusMirrors {
            guard let resp = try? await http.get("\(mirror)\(q)", headers: ["Accept": "application/json"], userAgent: "KZReader/1.0 (iOS)"),
                  (200...299).contains(resp.statusCode),
                  let root = try? JSONSerialization.jsonObject(with: resp.data) as? [String: Any],
                  let arr = root["lyrics"] as? [[String: Any]], !arr.isEmpty else { continue }

            var lines: [LyricLine] = []
            var anyWords = false
            for obj in arr {
                let startMs = (obj["time"] as? NSNumber)?.int64Value
                let durMs = max(0, (obj["duration"] as? NSNumber)?.int64Value ?? 0)
                let rawText = (obj["text"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                let element = obj["element"] as? [String: Any]
                let isBg = (obj["isBackground"] as? Bool) == true || (element?["isBackground"] as? Bool) == true
                let singer = (element?["singer"] as? String ?? obj["singer"] as? String ?? "").lowercased()
                let agent = singer.contains("v2") ? "v2" : (singer.contains("v1") ? "v1" : "")

                var words: [LyricWord] = []
                if let syl = obj["syllabus"] as? [[String: Any]] {
                    for w in syl {
                        let wt = (w["text"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !wt.isEmpty, let ws = (w["time"] as? NSNumber)?.int64Value, ws >= 0 else { continue }
                        let wd = max(120, (w["duration"] as? NSNumber)?.int64Value ?? 200)
                        let wbg = isBg || (w["isBackground"] as? Bool) == true
                        words.append(LyricWord(text: wt, startTimeMs: ws, endTimeMs: ws + wd, isBackground: wbg, attachNext: false))
                    }
                }
                if !words.isEmpty { anyWords = true }
                let text = rawText.isEmpty ? words.map { $0.text }.joined(separator: " ") : rawText
                guard !text.isEmpty else { continue }
                let s = startMs ?? words.first?.startTimeMs
                let e: Int64? = (s != nil && durMs > 0) ? (s! + durMs) : words.last?.endTimeMs
                lines.append(LyricLine(startTimeMs: s, endTimeMs: e, text: text, words: words, isBackground: isBg, vocalAgent: agent))
            }
            if !lines.isEmpty {
                let filled = fillEndTimes(lines, trackDurationMs: durationMs)
                return SongLyrics(
                    songKey: songKey,
                    lines: filled,
                    hasTimestamps: filled.contains { $0.startTimeMs != nil },
                    syncSource: anyWords ? .wordSynced : .syncedLrc,
                    provider: .lyricsPlus,
                    contributor: "LyricsPlus",
                    plainText: filled.map { $0.text }.joined(separator: "\n")
                )
            }
        }
        return nil
    }

    private func fetchBetterLyrics(track: LocalAudioTrack, songKey: String, durationMs: Int64) async -> SongLyrics? {
        let title = cleanQuery(track.title)
        guard !title.isEmpty else { return nil }
        let artist = cleanArtist(track.artist)
        var url = "\(Self.betterLyricsBase)/getLyrics?s=\(StringUtils.urlEncode(title))"
        if !artist.isEmpty { url += "&a=\(StringUtils.urlEncode(artist))" }
        if durationMs >= 15000 && durationMs <= 1_800_000 { url += "&d=\(durationMs / 1000)" }

        guard let resp = try? await http.get(url, headers: ["Accept": "application/json, application/xml, text/xml"], userAgent: "KZReader/1.0 (iOS)"),
              (200...299).contains(resp.statusCode) else { return nil }
        let body = resp.text.trimmingCharacters(in: .whitespacesAndNewlines)
        var ttml = ""
        if body.hasPrefix("<") {
            ttml = body
        } else if let root = try? JSONSerialization.jsonObject(with: resp.data) as? [String: Any] {
            if let direct = root["ttml"] as? String, direct.contains("<") { ttml = direct }
            else if let d = root["data"] as? [String: Any], let nested = d["ttml"] as? String { ttml = nested }
        }
        guard !ttml.isEmpty, let xmlData = ttml.data(using: .utf8) else { return nil }
        let parser = TtmlXmlParser(data: xmlData)
        let lines = parser.parse()
        guard !lines.isEmpty else { return nil }
        let filled = fillEndTimes(lines, trackDurationMs: durationMs)
        let hasWords = filled.contains { $0.hasWordTimings }
        return SongLyrics(
            songKey: songKey,
            lines: filled,
            hasTimestamps: filled.contains { $0.startTimeMs != nil },
            syncSource: hasWords ? .wordSynced : .syncedLrc,
            provider: .betterLyrics,
            contributor: "BetterLyrics (TTML)",
            plainText: filled.map { $0.text }.joined(separator: "\n")
        )
    }

    private func fillEndTimes(_ lines: [LyricLine], trackDurationMs: Int64) -> [LyricLine] {
        lines.enumerated().map { idx, line in
            guard let start = line.startTimeMs else { return line }
            if let end = line.endTimeMs, end > start { return line }
            let nextStart = lines.dropFirst(idx + 1).first { !$0.isBackground }?.startTimeMs
            let inferred: Int64
            if let lastW = line.words.last { inferred = lastW.endTimeMs }
            else if let ns = nextStart, ns > start { inferred = min(ns, start + 8000) }
            else if trackDurationMs > start + 500 { inferred = min(trackDurationMs, start + 6000) }
            else { inferred = start + 4500 }
            var copy = line
            copy.endTimeMs = max(start + 450, inferred)
            return copy
        }
    }

    private func cleanQuery(_ raw: String) -> String {
        var s = StringUtils.replacingRegex(in: raw, pattern: "(?i)\\((official|lyric|audio|mv|video|remix|live|acoustic|feat\\.?|ft\\.?).*?\\)", with: "")
        s = StringUtils.replacingRegex(in: s, pattern: "\\[.*?\\]", with: "")
        return StringUtils.replacingRegex(in: s, pattern: "\\s+", with: " ").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func cleanArtist(_ raw: String) -> String {
        let low = raw.lowercased()
        if raw.isEmpty || low.contains("không rõ") || low.contains("unknown") { return "" }
        return raw.components(separatedBy: CharacterSet(charactersIn: ",;&/")).first?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    }

    private func empty(_ key: String, _ provider: LyricsProviderType) -> SongLyrics {
        SongLyrics(songKey: key, lines: [], hasTimestamps: false, syncSource: .plainText, provider: provider)
    }
}

private final class TtmlXmlParser: NSObject, XMLParserDelegate {
    private let parser: XMLParser
    private var lines: [LyricLine] = []
    private var inP = false
    private var pStart: Int64?
    private var pEnd: Int64?
    private var pAgent = ""
    private var pIsBg = false
    private var pText = ""
    private var words: [LyricWord] = []
    private var spanStart: Int64?
    private var spanEnd: Int64?
    private var spanBg = false
    private var spanText = ""

    init(data: Data) {
        self.parser = XMLParser(data: data)
        super.init()
        self.parser.delegate = self
    }

    func parse() -> [LyricLine] {
        parser.parse()
        return lines
    }

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) {
        let tag = elementName.components(separatedBy: ":").last?.lowercased() ?? elementName.lowercased()
        if tag == "p" {
            inP = true
            pStart = parseTime(attributeDict["begin"])
            pEnd = parseTime(attributeDict["end"])
            let ag = (attributeDict["ttm:agent"] ?? attributeDict["agent"] ?? "").lowercased()
            pAgent = ag.contains("v2") ? "v2" : (ag.contains("v1") ? "v1" : "")
            pIsBg = (attributeDict["ttm:role"] ?? attributeDict["role"] ?? "").lowercased() == "x-bg"
            pText = ""
            words = []
        } else if tag == "span" && inP {
            if let b = parseTime(attributeDict["begin"]) {
                spanStart = b
                spanEnd = parseTime(attributeDict["end"])
                spanBg = pIsBg || (attributeDict["ttm:role"] ?? attributeDict["role"] ?? "").lowercased() == "x-bg"
                spanText = ""
            }
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        guard inP else { return }
        if spanStart != nil {
            spanText += string
        } else {
            pText += string
        }
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
        let tag = elementName.components(separatedBy: ":").last?.lowercased() ?? elementName.lowercased()
        if tag == "span" && inP {
            if let s = spanStart {
                let cleaned = spanText.trimmingCharacters(in: .whitespacesAndNewlines)
                if !cleaned.isEmpty {
                    let e = max(s + 100, spanEnd ?? (s + 350))
                    words.append(LyricWord(text: cleaned, startTimeMs: s, endTimeMs: e, isBackground: spanBg))
                    pText += spanText
                }
                spanStart = nil; spanEnd = nil; spanText = ""
            }
        } else if tag == "p" && inP {
            inP = false
            let cleanedText = StringUtils.replacingRegex(in: pText, pattern: "\\s+", with: " ").trimmingCharacters(in: .whitespacesAndNewlines)
            if !words.isEmpty {
                let lead = words.filter { !$0.isBackground }
                if !lead.isEmpty {
                    lines.append(LyricLine(startTimeMs: pStart ?? lead.first?.startTimeMs, endTimeMs: pEnd ?? lead.last?.endTimeMs, text: lead.map { $0.text }.joined(separator: " "), words: lead, isBackground: pIsBg, vocalAgent: pAgent))
                }
            } else if !cleanedText.isEmpty {
                lines.append(LyricLine(startTimeMs: pStart, endTimeMs: pEnd, text: cleanedText, isBackground: pIsBg, vocalAgent: pAgent))
            }
        }
    }

    private func parseTime(_ raw: String?) -> Int64? {
        guard let v = raw?.trimmingCharacters(in: .whitespaces), !v.isEmpty else { return nil }
        if v.hasSuffix("ms"), let d = Double(v.dropLast(2)) { return Int64(d) }
        if v.hasSuffix("s"), let d = Double(v.dropLast(1)) { return Int64(d * 1000) }
        let parts = v.split(separator: ":").map(String.init)
        if parts.count == 1, let d = Double(parts[0]) { return Int64(d * 1000) }
        if parts.count == 2, let m = Int64(parts[0]), let s = Double(parts[1]) { return m * 60_000 + Int64(s * 1000) }
        if parts.count == 3, let h = Int64(parts[0]), let m = Int64(parts[1]), let s = Double(parts[2]) { return h * 3_600_000 + m * 60_000 + Int64(s * 1000) }
        return nil
    }
}
