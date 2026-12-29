import Foundation
import SwiftSoup

final class NhacCuaTuiSource {
    static let baseUrl = "https://www.nhaccuatui.com"
    private static let lrclibBaseUrl = "https://lrclib.net"
    private static let streamCacheTtlMs: Int64 = 4 * 60 * 1000
    private static let readingKeywords = [
        "chill", "lofi", "lo-fi", "không lời", "piano", "acoustic",
        "nhẹ nhàng", "thư giãn", "relax", "tâm trạng", "đọc sách",
        "ngủ", "mưa", "ballad", "cafe", "ost", "soundtrack", "instrumental",
        "yên bình", "chữa lành"
    ]

    private let http = HTTPClient(timeout: 18)
    private let lock = NSLock()
    private var chartKeysCache: [NctChartRegion: String] = [:]
    private var streamCache: [String: (stream: ResolvedAudioStream, atMs: Int64)] = [:]
    private var lyricsCache: [String: SongLyrics] = [:]
    private var chartSongsCache: [NctChartRegion: [LocalAudioTrack]] = [:]
    private var cachedHomeFeed: NctHomeFeed?

    var defaultMediaHeaders: [String: String] {
        ["User-Agent": HTTPClient.desktopUserAgent, "Referer": "\(Self.baseUrl)/"]
    }

    func fetchHomeFeed(forceRefresh: Bool = false) async throws -> NctHomeFeed {
        if !forceRefresh {
            lock.lock(); let hit = cachedHomeFeed; lock.unlock()
            if let hit = hit { return hit }
        }
        let html = try await fetchHtml("\(Self.baseUrl)/")
        let root = decodeNuxtData(html)
        let data = (root?["data"] as? [String: Any])
        let indexDetail = data?["indexDataDetail"] as? [String: Any]
        let sections = (indexDetail?["list"] as? [[String: Any]]) ?? []

        var featured: [OnlineMusicPlaylist] = []
        var featuredSeen = Set<String>()
        var reading: [OnlineMusicPlaylist] = []
        var readingSeen = Set<String>()
        var newSongs: [LocalAudioTrack] = []
        var songSeen = Set<String>()

        for section in sections {
            let sectionTitle = asString(section["title"])
            let children = (section["child"] as? [[String: Any]]) ?? []
            let lowerTitle = sectionTitle.lowercased()
            if lowerTitle.contains("bảng xếp hạng") {
                extractChartKeys(from: children)
                continue
            }
            let isReadingSec = lowerTitle.contains("tâm trạng") || lowerTitle.contains("chill")
                || lowerTitle.contains("thư giãn") || lowerTitle.contains("không lời") || lowerTitle.contains("lofi")
            let isSongSec = lowerTitle.contains("single") || lowerTitle.contains("mới phát hành") || lowerTitle.contains("top mix")

            for child in children {
                let itemType = asString(child["type"]).lowercased()
                if itemType == "playlist" || itemType == "album" {
                    guard let pl = parsePlaylist(child, fallbackSubtitle: sectionTitle) else { continue }
                    let nameLow = pl.title.lowercased()
                    let isBgm = isReadingSec || Self.readingKeywords.contains { nameLow.contains($0) }
                    if isBgm && reading.count < 16 {
                        if readingSeen.insert(pl.key).inserted { reading.append(pl) }
                    } else if featured.count < 18 {
                        if featuredSeen.insert(pl.key).inserted { featured.append(pl) }
                    }
                } else if itemType == "song" && (isSongSec || newSongs.count < 15) {
                    if let t = parseSong(child), newSongs.count < 15, songSeen.insert(t.uri).inserted {
                        newSongs.append(t)
                    }
                }
            }
        }

        if reading.count < 6, let bgm = try? await search("lofi chill không lời") {
            for pl in bgm.playlists where reading.count < 12 {
                if readingSeen.insert(pl.key).inserted { reading.append(pl) }
            }
        }

        lock.lock()
        let keysCopy = chartKeysCache
        let feed = NctHomeFeed(featuredPlaylists: featured, readingPlaylists: reading, newReleaseSongs: newSongs, chartKeysByRegion: keysCopy)
        if !featured.isEmpty || !reading.isEmpty || !newSongs.isEmpty { cachedHomeFeed = feed }
        lock.unlock()
        return feed
    }

    func fetchChart(region: NctChartRegion, forceRefresh: Bool = false) async throws -> [LocalAudioTrack] {
        if !forceRefresh {
            lock.lock(); let cached = chartSongsCache[region]; lock.unlock()
            if let c = cached, !c.isEmpty { return c }
        }
        guard let key = try await resolveChartKey(region, forceRefresh: forceRefresh) else {
            throw NetworkError.message("Không tìm thấy bảng xếp hạng \(region.label) trên NhacCuaTui.")
        }
        let html = try await fetchHtml("\(Self.baseUrl)/chart/\(key)")
        let root = decodeNuxtData(html)
        let data = root?["data"] as? [String: Any]
        var chartDetail = data?["artistDataDetail"] as? [String: Any]
        if chartDetail == nil, let vals = data?.values {
            for v in vals {
                if let m = v as? [String: Any], (m["items"] != nil || m["songs"] != nil) {
                    chartDetail = m; break
                }
            }
        }
        let raw = (chartDetail?["items"] as? [[String: Any]]) ?? (chartDetail?["songs"] as? [[String: Any]]) ?? []
        var seen = Set<String>()
        let tracks = raw.compactMap { parseSong($0) }.filter { seen.insert($0.uri).inserted }
        if !tracks.isEmpty {
            lock.lock(); chartSongsCache[region] = tracks; lock.unlock()
        }
        return tracks
    }

    func search(_ query: String) async throws -> OnlineSearchResult {
        let clean = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return OnlineSearchResult(query: "", songs: [], playlists: []) }
        let enc = StringUtils.urlEncode(clean)
        let html = try await fetchHtml("\(Self.baseUrl)/tim-kiem?q=\(enc)")
        let root = decodeNuxtData(html)
        let data = root?["data"] as? [String: Any]
        let box = data?["search-category-result"] as? [String: Any]
        let payload = box?["data"] as? [String: Any]

        var songs: [LocalAudioTrack] = []; var songSeen = Set<String>()
        var playlists: [OnlineMusicPlaylist] = []; var plSeen = Set<String>()

        if let top = payload?["top"] as? [String: Any] {
            let t = asString(top["type"]).lowercased()
            if t == "song" || top["streamURL"] != nil {
                if let s = parseSong(top), songSeen.insert(s.uri).inserted { songs.append(s) }
            } else if t == "playlist" || t == "album" {
                if let p = parsePlaylist(top), plSeen.insert(p.key).inserted { playlists.append(p) }
            }
        }
        for item in (payload?["songs"] as? [[String: Any]]) ?? [] {
            if let s = parseSong(item), songSeen.insert(s.uri).inserted { songs.append(s) }
        }
        for item in (payload?["playlists"] as? [[String: Any]]) ?? [] {
            if let p = parsePlaylist(item), plSeen.insert(p.key).inserted { playlists.append(p) }
        }
        for item in (payload?["albums"] as? [[String: Any]]) ?? [] {
            if let p = parsePlaylist(item, forceAlbum: true), plSeen.insert(p.key).inserted { playlists.append(p) }
        }
        return OnlineSearchResult(query: clean, songs: songs, playlists: playlists)
    }

    func fetchPlaylistSongs(_ playlist: OnlineMusicPlaylist) async -> [LocalAudioTrack] {
        let primary = playlist.isAlbum ? "album" : "playlist"
        let fallback = playlist.isAlbum ? "playlist" : "album"
        var candidates: [String] = []
        if playlist.pageUrl.hasPrefix(Self.baseUrl) { candidates.append(playlist.pageUrl) }
        candidates.append("\(Self.baseUrl)/\(primary)/\(playlist.key)")
        candidates.append("\(Self.baseUrl)/\(fallback)/\(playlist.key)")

        for url in candidates {
            if let html = try? await fetchHtml(url) {
                let root = decodeNuxtData(html)
                let data = root?["data"] as? [String: Any]
                var detail = data?["dataDetail:\(playlist.key)"] as? [String: Any]
                if detail == nil, let vals = data?.values {
                    for v in vals {
                        if let m = v as? [String: Any], (m["listSong"] != nil || m["songs"] != nil || m["items"] != nil) {
                            detail = m; break
                        }
                    }
                }
                let list = (detail?["listSong"] as? [[String: Any]])
                    ?? (detail?["songs"] as? [[String: Any]])
                    ?? (detail?["items"] as? [[String: Any]]) ?? []
                var seen = Set<String>()
                let tracks = list.compactMap { parseSong($0) }.filter { seen.insert($0.uri).inserted }
                if !tracks.isEmpty { return tracks }
            }
        }
        return []
    }

    func resolveStreamUrl(songKey: String, pageUrl: String = "", forceRefresh: Bool = false) async -> ResolvedAudioStream {
        let cleanKey = songKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanKey.isEmpty else { return ResolvedAudioStream(errorReason: "Không tìm thấy mã bài hát.") }

        if !forceRefresh {
            lock.lock(); let cached = streamCache[cleanKey]; lock.unlock()
            if let c = cached, StringUtils.nowMs() - c.atMs < Self.streamCacheTtlMs, !c.stream.streamUrl.isEmpty, !c.stream.isVipOnly {
                return c.stream
            }
        }
        let target = pageUrl.hasPrefix("\(Self.baseUrl)/song/") ? pageUrl : "\(Self.baseUrl)/song/\(cleanKey)"
        guard let html = try? await fetchHtml(target) else {
            return ResolvedAudioStream(errorReason: "Không kết nối được NhacCuaTui.")
        }
        let root = decodeNuxtData(html)
        let data = root?["data"] as? [String: Any]
        var detail = data?["dataDetail:\(cleanKey)"] as? [String: Any]
        if detail == nil, let vals = data?.values {
            for v in vals {
                if let m = v as? [String: Any], (m["streamURL"] != nil || m["key"] != nil) {
                    detail = m; break
                }
            }
        }
        guard let det = detail else {
            return ResolvedAudioStream(errorReason: "Không đọc được thông tin bài hát.")
        }
        if let lyricObj = det["LyricDetail"] as? [String: Any], let parsed = await parseLyricsObject(songKey: cleanKey, obj: lyricObj), !parsed.isEmpty {
            lock.lock(); lyricsCache[cleanKey] = parsed; lock.unlock()
        }
        let resolved = extractBestStream(det)
        if !resolved.streamUrl.isEmpty && !resolved.isVipOnly {
            lock.lock(); streamCache[cleanKey] = (resolved, StringUtils.nowMs()); lock.unlock()
        }
        return resolved
    }

    func fetchNctLyricsOnly(track: LocalAudioTrack, fallbackDurationMs: Int64) async -> SongLyrics? {
        let key = track.effectiveRemoteKey
        guard track.isOnline && !key.isEmpty else { return nil }
        lock.lock(); let cached = lyricsCache[key]; lock.unlock()
        if let c = cached, !c.isEmpty {
            var copy = c; copy.provider = .nhaccuatui
            if copy.contributor.isEmpty { copy.contributor = "NhacCuaTui" }
            return copy
        }
        let target = track.pageUrl.hasPrefix("\(Self.baseUrl)/song/") ? track.pageUrl : "\(Self.baseUrl)/song/\(key)"
        guard let html = try? await fetchHtml(target) else { return nil }
        let root = decodeNuxtData(html)
        let data = root?["data"] as? [String: Any]
        var detail = data?["dataDetail:\(key)"] as? [String: Any]
        if detail == nil, let vals = data?.values {
            for v in vals {
                if let m = v as? [String: Any], (m["LyricDetail"] != nil || m["key"] != nil) {
                    detail = m; break
                }
            }
        }
        guard let lyricObj = detail?["LyricDetail"] as? [String: Any],
              var parsed = await parseLyricsObject(songKey: key, obj: lyricObj), !parsed.isEmpty else { return nil }
        parsed.provider = .nhaccuatui
        if parsed.contributor.isEmpty { parsed.contributor = "NhacCuaTui" }
        lock.lock(); lyricsCache[key] = parsed; lock.unlock()
        return parsed
    }

    func fetchLrcLibLyricsOnly(track: LocalAudioTrack, fallbackDurationMs: Int64) async -> SongLyrics? {
        let cleanTitle = cleanTitleForLyrics(track.title)
        guard !cleanTitle.isEmpty else { return nil }
        let cleanArtist = cleanArtistForLyrics(track.artist)
        let dur = max(track.durationMs, fallbackDurationMs)
        let durSec = (dur >= 15000 && dur <= 1_800_000) ? Int(dur / 1000) : nil
        let songKey = track.effectiveRemoteKey.isEmpty ? "local:\(track.title.lowercased())|\(track.artist.lowercased())" : track.effectiveRemoteKey

        if !cleanArtist.isEmpty {
            var url = "\(Self.lrclibBaseUrl)/api/get?track_name=\(StringUtils.urlEncode(cleanTitle))&artist_name=\(StringUtils.urlEncode(cleanArtist))"
            if let d = durSec { url += "&duration=\(d)" }
            if let resp = try? await http.get(url, headers: ["Accept": "application/json"], userAgent: "KZReader/1.0 (iOS)"),
               (200...299).contains(resp.statusCode),
               let obj = try? JSONSerialization.jsonObject(with: resp.data) as? [String: Any],
               let parsed = buildLrcLibSongLyrics(songKey: songKey, obj: obj, durationMs: dur),
               parsed.syncSource == .syncedLrc {
                return parsed
            }
        }

        let q = cleanArtist.isEmpty ? cleanTitle : "\(cleanTitle) \(cleanArtist)"
        let searchUrl = "\(Self.lrclibBaseUrl)/api/search?q=\(StringUtils.urlEncode(q))"
        guard let resp = try? await http.get(searchUrl, headers: ["Accept": "application/json"], userAgent: "KZReader/1.0 (iOS)"),
              (200...299).contains(resp.statusCode),
              let arr = try? JSONSerialization.jsonObject(with: resp.data) as? [[String: Any]] else { return nil }

        for item in arr {
            let synced = asString(item["syncedLyrics"])
            if !synced.isEmpty && StringUtils.firstRegexMatch(in: synced, pattern: "\\[(\\d{1,2}):(\\d{2})") != nil {
                if let parsed = buildLrcLibSongLyrics(songKey: songKey, obj: item, durationMs: dur) {
                    return parsed
                }
            }
        }
        if let first = arr.first {
            return buildLrcLibSongLyrics(songKey: songKey, obj: first, durationMs: dur)
        }
        return nil
    }

    func estimateTimingsFromPlain(songKey: String, rawPlain: String, durationMs: Int64, contributor: String, provider: LyricsProviderType) -> SongLyrics {
        let rawLines = rawPlain.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        guard !rawLines.isEmpty, durationMs >= 15000 else {
            return SongLyrics(songKey: songKey, lines: rawLines.map { LyricLine(startTimeMs: nil, text: $0) }, hasTimestamps: false, syncSource: .plainText, provider: provider, contributor: contributor, plainText: rawPlain)
        }
        let intro = min(14000, max(3500, Int64(Double(durationMs) * 0.065)))
        let outro = min(12000, max(3000, Int64(Double(durationMs) * 0.06)))
        let span = max(durationMs / 2, durationMs - intro - outro)
        let weights = rawLines.map { max(3.0, Double($0.split(separator: " ").count) * 2.1 + Double($0.count) * 0.24) }
        let total = max(1.0, weights.reduce(0, +))
        var cursor = 0.0
        var out: [LyricLine] = []
        for (i, line) in rawLines.enumerated() {
            let start = intro + Int64((cursor / total) * Double(span))
            cursor += weights[i]
            let end = max(start + 850, intro + Int64((cursor / total) * Double(span)))
            out.append(LyricLine(startTimeMs: start, endTimeMs: end, text: line))
        }
        return SongLyrics(songKey: songKey, lines: out, hasTimestamps: true, syncSource: .estimatedTiming, provider: provider, contributor: contributor, plainText: rawPlain)
    }

    // MARK: - Private helpers
    private func resolveChartKey(_ region: NctChartRegion, forceRefresh: Bool) async throws -> String? {
        if !forceRefresh {
            lock.lock(); let k = chartKeysCache[region]; lock.unlock()
            if let k = k { return k }
        }
        let html = try await fetchHtml("\(Self.baseUrl)/charts")
        let root = decodeNuxtData(html)
        let data = root?["data"] as? [String: Any]
        let list = (data?["getChartsData"] as? [[String: Any]]) ?? []
        extractChartKeys(from: list)
        lock.lock(); defer { lock.unlock() }
        return chartKeysCache[region]
    }

    private func extractChartKeys(from list: [[String: Any]]) {
        lock.lock(); defer { lock.unlock() }
        for chart in list {
            let key = asString(chart["key"])
            guard !key.isEmpty else { continue }
            let cat = asString(chart["category"]).uppercased()
            let tag = asString(chart["tag"]).uppercased()
            let id = Int(asInt64(chart["id"]))
            let title = asString(chart["title"]).lowercased()
            if cat == "V-POP" || tag == "V-POP" || id == 1 || title.contains("nhạc việt") { chartKeysCache[.vn] = key }
            else if cat == "US-UK" || tag == "US-UK" || id == 2 || title.contains("âu mỹ") { chartKeysCache[.usuk] = key }
            else if cat == "K-POP" || tag == "K-POP" || id == 3 || title.contains("nhạc hàn") { chartKeysCache[.kpop] = key }
        }
    }

    private func parsePlaylist(_ item: [String: Any], fallbackSubtitle: String = "", forceAlbum: Bool = false) -> OnlineMusicPlaylist? {
        let key = asString(item["key"])
        let title = asString(item["name"]).isEmpty ? asString(item["title"]) : asString(item["name"])
        guard !key.isEmpty && !title.isEmpty else { return nil }
        let isAlbum = forceAlbum || (item["isAlbum"] as? Bool) == true || asString(item["type"]).lowercased() == "album"
        let artwork = normalizeImage(asString(item["image"]))
        let artist = asString(item["artistName"])
        let sub = !artist.isEmpty ? artist : (!fallbackSubtitle.isEmpty ? fallbackSubtitle : (isAlbum ? "Album NhacCuaTui" : "Playlist NhacCuaTui"))
        let path = isAlbum ? "album" : "playlist"
        return OnlineMusicPlaylist(key: key, title: title, subtitle: sub, artworkUrl: artwork, songCount: Int(asInt64(item["totalSongs"])), pageUrl: "\(Self.baseUrl)/\(path)/\(key)", isAlbum: isAlbum)
    }

    private func parseSong(_ item: [String: Any]) -> LocalAudioTrack? {
        let key = asString(item["key"])
        let title = asString(item["name"]).isEmpty ? asString(item["title"]) : asString(item["name"])
        guard !key.isEmpty && !title.isEmpty else { return nil }
        var artist = asString(item["artistName"])
        if artist.isEmpty, let artists = item["artist"] as? [[String: Any]] {
            artist = artists.compactMap { asString($0["name"]).isEmpty ? nil : asString($0["name"]) }.joined(separator: ", ")
        }
        if artist.isEmpty { artist = "Không rõ nghệ sĩ" }
        let rawDur = asInt64(item["duration"])
        let durMs = rawDur > 10000 ? rawDur : rawDur * 1000
        let artwork = normalizeImage(asString(item["image"]).isEmpty ? asString(item["imageShare"]) : asString(item["image"]))
        if item["streamURL"] != nil {
            let resolved = extractBestStream(item)
            if !resolved.streamUrl.isEmpty && !resolved.isVipOnly {
                lock.lock(); streamCache[key] = (resolved, StringUtils.nowMs()); lock.unlock()
            }
        }
        return LocalAudioTrack(uri: nctTrackUri(key), title: title, artist: artist, durationMs: durMs, addedAt: StringUtils.nowMs(), sourceType: .nhaccuatui, remoteKey: key, artworkUrl: artwork, pageUrl: "\(Self.baseUrl)/song/\(key)")
    }

    private func extractBestStream(_ detail: [String: Any]) -> ResolvedAudioStream {
        let streams = (detail["streamURL"] as? [[String: Any]]) ?? []
        let rawDur = asInt64(detail["duration"])
        let durMs = rawDur > 10000 ? rawDur : rawDur * 1000
        let artwork = normalizeImage(asString(detail["image"]))

        var free: [(url: String, bitrate: Int, label: String)] = []
        var sawVip = false
        for s in streams {
            let u = (asString(s["stream"]).isEmpty ? asString(s["url"]) : asString(s["stream"])).replacingOccurrences(of: "\\u0026", with: "&")
            guard u.hasPrefix("http") else { continue }
            let vip = (s["onlyVIP"] as? Bool) == true
            if vip { sawVip = true; continue }
            let br = Int(asString(s["type"])) ?? 0
            let lbl = asString(s["typeUI"]).isEmpty ? (br > 0 ? "\(br)kbps" : "MP3") : asString(s["typeUI"])
            free.append((u, br, lbl))
        }
        if let best = free.max(by: { $0.bitrate < $1.bitrate }) {
            return ResolvedAudioStream(streamUrl: best.url, headers: defaultMediaHeaders, isVipOnly: false, qualityLabel: best.label, durationMs: durMs, artworkUrl: artwork)
        }
        return ResolvedAudioStream(isVipOnly: sawVip, durationMs: durMs, artworkUrl: artwork, errorReason: sawVip ? "Bài hát VIP trên NhacCuaTui." : "Không tìm thấy luồng phát miễn phí.")
    }

    private func parseLyricsObject(songKey: String, obj: [String: Any]) async -> SongLyrics? {
        let contributor = asString(obj["userName"])
        var rawTimed = ""
        for k in ["timedLyric", "syncLyric", "lrcContent"] {
            let s = asString(obj[k])
            if s.contains("[") && StringUtils.firstRegexMatch(in: s, pattern: "\\[(\\d{1,2}):(\\d{2})") != nil {
                rawTimed = s; break
            }
        }
        if rawTimed.isEmpty {
            for k in ["lyricFile", "lrcFile", "lrc", "timedLyricUrl", "file"] {
                let u = asString(obj[k])
                if u.hasPrefix("http"), let r = try? await http.get(u, referer: "\(Self.baseUrl)/", userAgent: HTTPClient.desktopUserAgent), (200...299).contains(r.statusCode) {
                    rawTimed = r.text; break
                }
            }
        }
        var plain = ""
        for k in ["content", "lyric", "text"] {
            let s = asString(obj[k])
            if !s.isEmpty { plain = s; break }
        }
        plain = StringUtils.replacingRegex(in: plain, pattern: "(?i)<br\\s*/?>", with: "\n")
        plain = StringUtils.replacingRegex(in: plain, pattern: "<[^>]+>", with: "").trimmingCharacters(in: .whitespacesAndNewlines)

        if rawTimed.isEmpty && StringUtils.firstRegexMatch(in: plain, pattern: "\\[(\\d{1,2}):(\\d{2})") != nil {
            rawTimed = plain
        }
        if !rawTimed.isEmpty {
            let lines = parseLrcLines(rawTimed, durationMs: 0)
            if !lines.isEmpty {
                return SongLyrics(songKey: songKey, lines: lines, hasTimestamps: true, syncSource: .syncedLrc, contributor: contributor, plainText: plain.isEmpty ? lines.map { $0.text }.joined(separator: "\n") : plain)
            }
        }
        guard !plain.isEmpty else { return nil }
        let plainLines = plain.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }.map { LyricLine(startTimeMs: nil, text: $0) }
        return SongLyrics(songKey: songKey, lines: plainLines, hasTimestamps: false, syncSource: .plainText, contributor: contributor, plainText: plain)
    }

    private func buildLrcLibSongLyrics(songKey: String, obj: [String: Any], durationMs: Int64) -> SongLyrics? {
        let synced = asString(obj["syncedLyrics"])
        let plain = asString(obj["plainLyrics"])
        let dur = max(durationMs, asInt64(obj["duration"]) * 1000)
        if !synced.isEmpty && StringUtils.firstRegexMatch(in: synced, pattern: "\\[(\\d{1,2}):(\\d{2})") != nil {
            let lines = parseLrcLines(synced, durationMs: dur)
            if !lines.isEmpty {
                return SongLyrics(songKey: songKey, lines: lines, hasTimestamps: true, syncSource: .syncedLrc, provider: .lrclib, contributor: "LRCLIB", plainText: plain.isEmpty ? lines.map { $0.text }.joined(separator: "\n") : plain)
            }
        }
        if !plain.isEmpty {
            let plainLines = plain.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }.map { LyricLine(startTimeMs: nil, text: $0) }
            return SongLyrics(songKey: songKey, lines: plainLines, hasTimestamps: false, syncSource: .plainText, provider: .lrclib, contributor: "LRCLIB", plainText: plain)
        }
        return nil
    }

    private func parseLrcLines(_ raw: String, durationMs: Int64) -> [LyricLine] {
        var entries: [(Int64, String)] = []
        for rawLine in raw.components(separatedBy: .newlines) {
            let matches = StringUtils.allRegexMatches(in: rawLine, pattern: "\\[(\\d{1,2}):(\\d{2})(?:[.:](\\d{1,3}))?]")
            guard !matches.isEmpty else { continue }
            let text = StringUtils.replacingRegex(in: rawLine, pattern: "\\[(\\d{1,2}):(\\d{2})(?:[.:](\\d{1,3}))?]", with: "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { continue }
            for m in matches {
                let mins = Int64(m[1]) ?? 0
                let secs = Int64(m[2]) ?? 0
                let frac = m[3]
                let ms: Int64
                if frac.count == 1 { ms = (Int64(frac) ?? 0) * 100 }
                else if frac.count == 2 { ms = (Int64(frac) ?? 0) * 10 }
                else { ms = Int64(frac) ?? 0 }
                entries.append((mins * 60_000 + secs * 1000 + ms, text))
            }
        }
        entries.sort { $0.0 < $1.0 }
        var out: [LyricLine] = []
        for (i, e) in entries.enumerated() {
            let nextStart = i + 1 < entries.count ? entries[i + 1].0 : nil
            let est = min(8500, max(2000, 1400 + Int64(e.1.count) * 72))
            let end: Int64
            if let ns = nextStart, ns > e.0 {
                end = (ns - e.0 <= 7500) ? ns : min(e.0 + est, ns - 1200)
            } else if durationMs > e.0 + 1200 {
                end = min(durationMs, e.0 + max(est, 4500))
            } else {
                end = e.0 + max(est, 4500)
            }
            out.append(LyricLine(startTimeMs: e.0, endTimeMs: max(e.0 + 600, end), text: e.1))
        }
        return out
    }

    private func decodeNuxtData(_ html: String) -> [String: Any]? {
        guard !html.isEmpty,
              let doc = try? SwiftSoup.parse(html, Self.baseUrl),
              let raw = try? doc.selectFirst("script#__NUXT_DATA__")?.data().trimmingCharacters(in: .whitespacesAndNewlines),
              !raw.isEmpty,
              let jsonData = raw.data(using: .utf8),
              let arr = (try? JSONSerialization.jsonObject(with: jsonData)) as? [Any] else {
            return nil
        }

        var memo: [Int: Any] = [:]
        var visiting = Set<Int>()

        func resolve(_ idx: Int) -> Any? {
            guard idx >= 0 && idx < arr.count else { return nil }
            if let cached = memo[idx] { return cached }
            if !visiting.insert(idx).inserted { return nil }

            let item = arr[idx]
            var result: Any? = item
            if let dict = item as? [String: Any] {
                var out: [String: Any] = [:]
                for (k, v) in dict {
                    if let n = v as? Int, !isBoolNumber(v) {
                        out[k] = resolve(n)
                    } else {
                        out[k] = v
                    }
                }
                result = out
            } else if let list = item as? [Any] {
                if list.count >= 2, let tag = list[0] as? String {
                    if ["ShallowReactive", "Reactive", "Ref", "ShallowRef", "NuxtError"].contains(tag),
                       let refIdx = list[1] as? Int, !isBoolNumber(list[1]) {
                        visiting.remove(idx)
                        let unwrapped = resolve(refIdx)
                        if let u = unwrapped { memo[idx] = u }
                        return unwrapped
                    }
                    if tag == "EmptyRef" || tag == "EmptyShallowRef" {
                        visiting.remove(idx)
                        return nil
                    }
                    if tag == "Set" {
                        var setOut: [Any] = []
                        for j in 1..<list.count {
                            if let n = list[j] as? Int, !isBoolNumber(list[j]), let r = resolve(n) {
                                setOut.append(r)
                            } else {
                                setOut.append(list[j])
                            }
                        }
                        visiting.remove(idx)
                        memo[idx] = setOut
                        return setOut
                    }
                }
                result = list.compactMap { el -> Any? in
                    if let n = el as? Int, !isBoolNumber(el) { return resolve(n) }
                    return el
                }
            }
            visiting.remove(idx)
            if let r = result { memo[idx] = r }
            return result
        }

        return resolve(0) as? [String: Any]
    }

    private func isBoolNumber(_ v: Any) -> Bool {
        if let n = v as? NSNumber {
            return CFGetTypeID(n) == CFBooleanGetTypeID()
        }
        return false
    }

    private func fetchHtml(_ url: String) async throws -> String {
        let resp = try await http.get(url, referer: "\(Self.baseUrl)/", userAgent: HTTPClient.desktopUserAgent)
        guard (200...299).contains(resp.statusCode) else {
            throw NetworkError.httpStatus(resp.statusCode, "NhacCuaTui HTTP \(resp.statusCode)")
        }
        return resp.text
    }

    private func normalizeImage(_ raw: String) -> String {
        let t = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.hasPrefix("https://") || t.hasPrefix("http://") { return t }
        if t.hasPrefix("//") { return "https:\(t)" }
        return ""
    }

    private func cleanTitleForLyrics(_ raw: String) -> String {
        var s = StringUtils.replacingRegex(in: raw, pattern: "(?i)\\s*[\\(\\[](?:official|mv|video|audio|lyric|lyrics|hd|4k|live|ver\\.?|version|remix|lofi|sped up|slowed|prod\\.|feat\\.|ft\\.)[^\\)\\]]*[\\)\\]]", with: "")
        s = StringUtils.replacingRegex(in: s, pattern: "(?i)\\s*(?:ft\\.|feat\\.)\\s+.*$", with: "")
        return StringUtils.replacingRegex(in: s, pattern: "\\s+", with: " ").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func cleanArtistForLyrics(_ raw: String) -> String {
        let t = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let low = t.lowercased()
        if t.isEmpty || low == "không rõ nghệ sĩ" || low == "unknown artist" || low == "v.a" { return "" }
        return t.components(separatedBy: CharacterSet(charactersIn: ",;&/")).first?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    }

    private func asString(_ v: Any?) -> String {
        if let s = v as? String { return s.trimmingCharacters(in: .whitespacesAndNewlines) }
        if let n = v as? NSNumber { return n.stringValue }
        return ""
    }

    private func asInt64(_ v: Any?) -> Int64 {
        if let i = v as? Int64 { return i }
        if let i = v as? Int { return Int64(i) }
        if let d = v as? Double { return Int64(d) }
        if let s = v as? String { return Int64(s) ?? 0 }
        return 0
    }
}
