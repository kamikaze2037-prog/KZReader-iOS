import Foundation
import Combine

struct AppPreferences: Codable, Equatable {
    var themeMode: ThemeMode = .system
    var accentPalette: AccentPalette = .coral
    var customAccentHue: Double = 12.0
    var activeSource: ComicSourceType = .truyenQQ
    var lastComicSource: ComicSourceType = .truyenQQ
    var lastNovelSource: ComicSourceType = .webNovel
    var truyenQQBaseUrl: String = TruyenQQCatalog.defaultDomain
    var zetTruyenBaseUrl: String = ComicSourceType.zetTruyen.defaultDomain
    var webNovelBaseUrl: String = WebNovelCatalog.defaultDomain
    var hakoBaseUrl: String = HakoLightNovelCatalog.defaultDomain
    var dohProvider: DnsOverHttpsProvider = .cloudflare
    var defaultReadingMode: ReadingMode = .webtoon
    var comicPageWidthFraction: Double = 1.0
    var readerBrightness: Double = -1.0 // -1 means system brightness
    var keepScreenOn: Bool = true
    var hideSystemBarsInReader: Bool = true
    var nightBlueLightFilterEnabled: Bool = false
    var nightBlueLightFilterIntensity: Double = 0.28
    var globalEnhancement: ReaderEnhancementSettings = .init()
    var perMangaEnhancement: [String: ReaderEnhancementSettings] = [:]
    var novelSettings: NovelReaderSettings = .init()
    var karaokeProvider: LyricsProviderType = .auto
    var karaokeAnimationStyle: KaraokeAnimationStyle = .appleGlow
    var karaokeAlignment: KaraokeTextAlignment = .autoDuet
    var karaokeSpeed: Double = 1.0
    var karaokeOffsetMs: Int64 = 0
    var musicVolume: Float = 0.85
    var musicRepeatMode: MusicRepeatMode = .all
    var musicShuffleEnabled: Bool = false

    func baseUrl(for source: ComicSourceType) -> String {
        switch source {
        case .truyenQQ: return truyenQQBaseUrl
        case .zetTruyen: return zetTruyenBaseUrl
        case .webNovel: return webNovelBaseUrl
        case .hakoLN: return hakoBaseUrl
        }
    }

    mutating func setBaseUrl(_ url: String, for source: ComicSourceType) {
        let normalized = source == .hakoLN
            ? StringUtils.sanitizeHakoBaseUrl(url)
            : StringUtils.normalizeBaseUrl(url)
        switch source {
        case .truyenQQ: truyenQQBaseUrl = normalized
        case .zetTruyen: zetTruyenBaseUrl = normalized
        case .webNovel: webNovelBaseUrl = normalized
        case .hakoLN: hakoBaseUrl = normalized
        }
    }

    func enhancement(for mangaId: String) -> ReaderEnhancementSettings {
        perMangaEnhancement[mangaId] ?? globalEnhancement
    }
}

final class PreferencesStore: ObservableObject {
    private let defaultsKey = "kzreader_app_preferences_v1"

    @Published var prefs: AppPreferences {
        didSet { save() }
    }

    init() {
        if let data = UserDefaults.standard.data(forKey: defaultsKey),
           let decoded = try? JSONDecoder().decode(AppPreferences.self, from: data) {
            self.prefs = decoded
        } else {
            self.prefs = AppPreferences()
        }
    }

    private func save() {
        if let data = try? JSONEncoder().encode(prefs) {
            UserDefaults.standard.set(data, forKey: defaultsKey)
        }
    }

    func update(_ block: (inout AppPreferences) -> Void) {
        var copy = prefs
        block(&copy)
        prefs = copy
    }

    func switchSource(_ source: ComicSourceType) {
        update { p in
            p.activeSource = source
            if source.isNovel {
                p.lastNovelSource = source
            } else {
                p.lastComicSource = source
            }
        }
    }
}
