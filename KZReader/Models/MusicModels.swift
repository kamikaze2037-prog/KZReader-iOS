import Foundation

let nctUriPrefix = "nct://song/"

func nctTrackUri(_ songKey: String) -> String {
    "\(nctUriPrefix)\(songKey.trimmingCharacters(in: .whitespacesAndNewlines))"
}

enum AudioTrackSource: String, Codable {
    case local = "LOCAL"
    case nhaccuatui = "NHACCUATUI"
}

enum MusicPlaybackChannel: String, Codable {
    case online = "ONLINE"
    case local = "LOCAL"
}

struct LocalAudioTrack: Codable, Equatable, Hashable, Identifiable {
    let uri: String
    var title: String
    var artist: String = "Không rõ nghệ sĩ"
    var durationMs: Int64 = 0
    var addedAt: Int64 = 0
    var sourceType: AudioTrackSource = .local
    var remoteKey: String = ""
    var artworkUrl: String = ""
    var pageUrl: String = ""

    var id: String { uri }

    var isOnline: Bool {
        sourceType == .nhaccuatui || uri.hasPrefix(nctUriPrefix)
    }

    var effectiveRemoteKey: String {
        if !remoteKey.isEmpty { return remoteKey }
        if uri.hasPrefix(nctUriPrefix) {
            return String(uri.dropFirst(nctUriPrefix.count))
        }
        return ""
    }
}

enum NctChartRegion: String, CaseIterable, Identifiable {
    case vn = "VN"
    case usuk = "USUK"
    case kpop = "KPOP"

    var id: String { rawValue }
    var label: String {
        switch self {
        case .vn: return "Việt Nam"
        case .usuk: return "Âu Mỹ"
        case .kpop: return "Hàn Quốc"
        }
    }

    var categoryKey: String {
        switch self {
        case .vn: return "V-POP"
        case .usuk: return "US-UK"
        case .kpop: return "K-POP"
        }
    }

    var fallbackChartId: Int {
        switch self {
        case .vn: return 1
        case .usuk: return 2
        case .kpop: return 3
        }
    }
}

struct OnlineMusicPlaylist: Codable, Equatable, Hashable, Identifiable {
    let key: String
    var title: String
    var subtitle: String = ""
    var artworkUrl: String = ""
    var songCount: Int = 0
    var pageUrl: String = ""
    var isAlbum: Bool = false

    var id: String { key }
}

enum LyricsProviderType: String, Codable, CaseIterable, Identifiable {
    case auto = "AUTO"
    case lyricsPlus = "LYRICS_PLUS"
    case betterLyrics = "BETTER_LYRICS"
    case lrclib = "LRCLIB"
    case nhaccuatui = "NHACCUATUI"

    var id: String { rawValue }
    var displayName: String {
        switch self {
        case .auto: return "Tự động"
        case .lyricsPlus: return "LyricsPlus"
        case .betterLyrics: return "BetterLyrics"
        case .lrclib: return "LRCLIB"
        case .nhaccuatui: return "NhacCuaTui"
        }
    }

    var subtitle: String {
        switch self {
        case .auto: return "Ưu tiên từng từ • Tự dự phòng"
        case .lyricsPlus: return "Đồng bộ từng từ • Song ca & hát bè"
        case .betterLyrics: return "Chuẩn Apple TTML • Từng âm tiết"
        case .lrclib: return "Kho lời LRC đồng bộ quốc tế"
        case .nhaccuatui: return "Lời nhạc Việt từ NhacCuaTui"
        }
    }
}

enum KaraokeAnimationStyle: String, Codable, CaseIterable, Identifiable {
    case appleGlow = "APPLE_GLOW"
    case karaokeSweep = "KARAOKE_SWEEP"
    case springSlide = "SPRING_SLIDE"
    case classicFade = "CLASSIC_FADE"

    var id: String { rawValue }
    var label: String {
        switch self {
        case .appleGlow: return "Apple Glow"
        case .karaokeSweep: return "Quét mượt"
        case .springSlide: return "Trượt nổi"
        case .classicFade: return "Tối giản"
        }
    }
}

enum KaraokeTextAlignment: String, Codable, CaseIterable, Identifiable {
    case autoDuet = "AUTO_DUET"
    case left = "LEFT"
    case center = "CENTER"

    var id: String { rawValue }
    var label: String {
        switch self {
        case .autoDuet: return "Song ca"
        case .left: return "Căn trái"
        case .center: return "Căn giữa"
        }
    }
}

enum LyricsSyncSource: String, Codable {
    case wordSynced = "WORD_SYNCED"
    case syncedLrc = "SYNCED_LRC"
    case estimatedTiming = "ESTIMATED_TIMING"
    case plainText = "PLAIN_TEXT"
}

struct LyricWord: Codable, Equatable {
    let text: String
    let startTimeMs: Int64
    let endTimeMs: Int64
    var isBackground: Bool = false
    var attachNext: Bool = false
}

struct LyricLine: Codable, Equatable, Identifiable {
    let startTimeMs: Int64?
    var endTimeMs: Int64? = nil
    let text: String
    var words: [LyricWord] = []
    var isBackground: Bool = false
    var vocalAgent: String = ""

    var id: String { "\(startTimeMs ?? -1)_\(text.prefix(24))_\(isBackground)" }
    var hasWordTimings: Bool { !words.isEmpty }
}

struct SongLyrics: Equatable {
    let songKey: String
    let lines: [LyricLine]
    let hasTimestamps: Bool
    var syncSource: LyricsSyncSource = .plainText
    var provider: LyricsProviderType = .auto
    var contributor: String = ""
    var plainText: String = ""

    var isEmpty: Bool {
        lines.isEmpty && plainText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var isWordSynced: Bool {
        syncSource == .wordSynced && lines.contains { $0.hasWordTimings }
    }
}

struct OnlineSearchResult: Equatable {
    let query: String
    let songs: [LocalAudioTrack]
    let playlists: [OnlineMusicPlaylist]
}

struct NctHomeFeed: Equatable {
    let featuredPlaylists: [OnlineMusicPlaylist]
    let readingPlaylists: [OnlineMusicPlaylist]
    let newReleaseSongs: [LocalAudioTrack]
    var chartKeysByRegion: [NctChartRegion: String] = [:]
}

struct ResolvedAudioStream: Equatable {
    var streamUrl: String = ""
    var headers: [String: String] = [:]
    var isVipOnly: Bool = false
    var qualityLabel: String = ""
    var durationMs: Int64 = 0
    var artworkUrl: String = ""
    var errorReason: String? = nil
}

enum MusicRepeatMode: String, Codable, CaseIterable {
    case off = "OFF"
    case all = "ALL"
    case one = "ONE"

    var label: String {
        switch self {
        case .off: return "Tắt lặp"
        case .all: return "Lặp tất cả"
        case .one: return "Lặp 1 bài"
        }
    }

    func next() -> MusicRepeatMode {
        switch self {
        case .off: return .all
        case .all: return .one
        case .one: return .off
        }
    }
}

struct MusicPlaybackState: Equatable {
    var activeChannel: MusicPlaybackChannel = .online
    var onlineQueue: [LocalAudioTrack] = []
    var onlineIndex: Int = -1
    var localQueue: [LocalAudioTrack] = []
    var localIndex: Int = -1
    var isPlaying: Bool = false
    var isPreparing: Bool = false
    var positionMs: Int64 = 0
    var durationMs: Int64 = 0
    var repeatMode: MusicRepeatMode = .all
    var isShuffleEnabled: Bool = false
    var volume: Float = 0.85
    var sleepTimerRemainingMs: Int64? = nil
    var errorMessage: String? = nil

    var playlist: [LocalAudioTrack] {
        activeChannel == .online ? onlineQueue : localQueue
    }

    var currentIndex: Int {
        activeChannel == .online ? onlineIndex : localIndex
    }

    var currentTrack: LocalAudioTrack? {
        let list = playlist
        let idx = currentIndex
        guard idx >= 0 && idx < list.count else { return nil }
        return list[idx]
    }

    var hasTrack: Bool { currentTrack != nil }

    var progressFraction: Double {
        guard durationMs > 0 else { return 0 }
        return min(1, max(0, Double(positionMs) / Double(durationMs)))
    }
}

func formatDurationMs(_ ms: Int64) -> String {
    let totalSeconds = max(0, ms) / 1000
    let hours = totalSeconds / 3600
    let minutes = (totalSeconds % 3600) / 60
    let seconds = totalSeconds % 60
    if hours > 0 {
        return String(format: "%d:%02d:%02d", hours, minutes, seconds)
    } else {
        return String(format: "%02d:%02d", minutes, seconds)
    }
}
