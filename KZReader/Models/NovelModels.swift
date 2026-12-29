import Foundation

enum DnsOverHttpsProvider: String, Codable, CaseIterable, Identifiable {
    case cloudflare = "CLOUDFLARE"
    case google = "GOOGLE"
    case adguard = "ADGUARD"
    case system = "SYSTEM"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .cloudflare: return "Cloudflare (1.1.1.1)"
        case .google: return "Google (8.8.8.8)"
        case .adguard: return "AdGuard DNS"
        case .system: return "DNS mặc định máy"
        }
    }

    var shortLabel: String {
        switch self {
        case .cloudflare: return "1.1.1.1"
        case .google: return "8.8.8.8"
        case .adguard: return "AdGuard"
        case .system: return "Mặc định"
        }
    }

    var descriptionText: String {
        switch self {
        case .cloudflare: return "Nhanh nhất, vượt chặn DNS nhà mạng Việt Nam ổn định"
        case .google: return "DNS công cộng Google mã hóa HTTPS ổn định cao"
        case .adguard: return "Vượt chặn DNS kèm hạn chế tên miền quảng cáo"
        case .system: return "Dùng DNS của mạng Wi-Fi / 4G hiện tại"
        }
    }

    var dohUrls: [String] {
        switch self {
        case .cloudflare: return ["https://1.1.1.1/dns-query", "https://1.0.0.1/dns-query"]
        case .google: return ["https://8.8.8.8/resolve", "https://8.8.4.4/resolve"]
        case .adguard: return ["https://94.140.14.14/dns-query", "https://94.140.15.15/dns-query"]
        case .system: return []
        }
    }

    var isEnabled: Bool { self != .system }
}

enum NovelContentBlock: Codable, Equatable, Identifiable {
    case textParagraph(paragraphIndex: Int, text: String)
    case illustration(imageUrl: String, localFilePath: String, caption: String)

    var id: String {
        switch self {
        case .textParagraph(let idx, _): return "p_\(idx)"
        case .illustration(let url, let local, _): return "img_\(local.isEmpty ? url : local)"
        }
    }
}

struct NovelChapterContent: Codable, Equatable {
    let chapterTitle: String
    let paragraphs: [String]
    let blocks: [NovelContentBlock]
    let wordCount: Int
    let prevChapterUrl: String
    let nextChapterUrl: String

    init(
        chapterTitle: String,
        paragraphs: [String],
        blocks: [NovelContentBlock]? = nil,
        prevChapterUrl: String = "",
        nextChapterUrl: String = ""
    ) {
        self.chapterTitle = chapterTitle
        self.paragraphs = paragraphs
        self.blocks = blocks ?? paragraphs.enumerated().map { .textParagraph(paragraphIndex: $0.offset, text: $0.element) }
        self.wordCount = paragraphs.reduce(0) { acc, p in
            acc + p.split(whereSeparator: { $0.isWhitespace }).count
        }
        self.prevChapterUrl = prevChapterUrl
        self.nextChapterUrl = nextChapterUrl
    }

    var hasDisplayableContent: Bool {
        !blocks.isEmpty || !paragraphs.isEmpty
    }
}

enum NovelReadingTheme: String, Codable, CaseIterable, Identifiable {
    case paper = "PAPER"
    case sepia = "SEPIA"
    case dark = "DARK"
    case amoled = "AMOLED"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .paper: return "Giấy sáng"
        case .sepia: return "Sepia ấm"
        case .dark: return "Tối dịu"
        case .amoled: return "AMOLED"
        }
    }

    var backgroundColorHex: UInt64 {
        switch self {
        case .paper: return 0xFAF7F0
        case .sepia: return 0xF4ECD8
        case .dark: return 0x15181E
        case .amoled: return 0x000000
        }
    }

    var surfaceColorHex: UInt64 {
        switch self {
        case .paper: return 0xF1EAE0
        case .sepia: return 0xE8DDC2
        case .dark: return 0x20242D
        case .amoled: return 0x121419
        }
    }

    var textColorHex: UInt64 {
        switch self {
        case .paper: return 0x1F1B16
        case .sepia: return 0x3B2E1E
        case .dark: return 0xD9DEE8
        case .amoled: return 0xD0D4DC
        }
    }

    var secondaryTextColorHex: UInt64 {
        switch self {
        case .paper: return 0x6E655B
        case .sepia: return 0x7B674E
        case .dark: return 0x8C95A6
        case .amoled: return 0x808694
        }
    }

    var ttsHighlightHex: UInt64 {
        switch self {
        case .paper: return 0xE07A2F
        case .sepia: return 0xC26D1F
        case .dark: return 0x60A5FA
        case .amoled: return 0x818CF8
        }
    }

    var isDark: Bool {
        self == .dark || self == .amoled
    }
}

enum NovelFontChoice: String, Codable, CaseIterable, Identifiable {
    case lora = "LORA"
    case literata = "LITERATA"
    case newsreader = "NEWSREADER"
    case merriweather = "MERRIWEATHER"
    case spectral = "SPECTRAL"
    case sourceSerif = "SOURCE_SERIF"
    case beVietnamPro = "BE_VIETNAM_PRO"
    case lexend = "LEXEND"
    case systemSerif = "SYSTEM_SERIF"
    case systemSans = "SYSTEM_SANS"
    case custom = "CUSTOM"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .lora: return "Lora Serif"
        case .literata: return "Literata E-Book"
        case .newsreader: return "Newsreader"
        case .merriweather: return "Merriweather"
        case .spectral: return "Spectral"
        case .sourceSerif: return "Source Serif 4"
        case .beVietnamPro: return "Be Vietnam Pro"
        case .lexend: return "Lexend"
        case .systemSerif: return "Hệ thống Serif"
        case .systemSans: return "Hệ thống Sans"
        case .custom: return "Phông tự nhập"
        }
    }

    var shortLabel: String {
        switch self {
        case .lora: return "Lora"
        case .literata: return "Literata"
        case .newsreader: return "Newsreader"
        case .merriweather: return "Merriweather"
        case .spectral: return "Spectral"
        case .sourceSerif: return "Source Serif"
        case .beVietnamPro: return "Be Vietnam"
        case .lexend: return "Lexend"
        case .systemSerif: return "Serif"
        case .systemSans: return "Sans"
        case .custom: return "Tùy chỉnh"
        }
    }

    var styleTag: String {
        switch self {
        case .lora: return "Sách văn học"
        case .literata: return "Chuẩn E-Book"
        case .newsreader: return "Cổ điển"
        case .merriweather: return "Dễ đọc lâu"
        case .spectral: return "Sắc nét"
        case .sourceSerif: return "Thanh lịch"
        case .beVietnamPro: return "Hiện đại"
        case .lexend: return "Êm mắt"
        case .systemSerif, .systemSans: return "Mặc định"
        case .custom: return "Từ máy"
        }
    }

    /// Exact PostScript names extracted from the bundled TTF files.
    var postScriptName: String? {
        switch self {
        case .lora: return "Lora-Regular"
        case .literata: return "Literata-Regular"
        case .newsreader: return "Newsreader16pt16pt-Regular"
        case .merriweather: return "MerriweatherLight18pt-Regular"
        case .spectral: return "Spectral-Regular"
        case .sourceSerif: return "SourceSerif4-Regular"
        case .beVietnamPro: return "BeVietnamPro-Regular"
        case .lexend: return "Lexend-Regular"
        case .systemSerif, .systemSans, .custom: return nil
        }
    }

    static var builtInChoices: [NovelFontChoice] {
        allCases.filter { $0 != .custom }
    }
}

enum NovelFontWeightPreset: String, Codable, CaseIterable, Identifiable {
    case light = "LIGHT"
    case normal = "NORMAL"
    case medium = "MEDIUM"
    case semiBold = "SEMI_BOLD"

    var id: String { rawValue }
    var label: String {
        switch self {
        case .light: return "Mảnh"
        case .normal: return "Thường"
        case .medium: return "Trung bình"
        case .semiBold: return "Đậm vừa"
        }
    }
}

struct CustomFontItem: Codable, Equatable, Identifiable {
    let id: String
    var displayName: String
    var fileName: String
    var postScriptName: String
    var vietnameseCoveragePercent: Int = 100
    var missingSampleGlyphs: String = ""
    var addedAt: Int64 = 0

    var isFullyVietnameseSafe: Bool { vietnameseCoveragePercent >= 98 }
}

enum NovelTextAlign: String, Codable, CaseIterable, Identifiable {
    case left = "LEFT"
    case justify = "JUSTIFY"

    var id: String { rawValue }
    var label: String {
        switch self {
        case .left: return "Căn trái"
        case .justify: return "Căn đều"
        }
    }
}

enum NovelMarginPreset: String, Codable, CaseIterable, Identifiable {
    case narrow = "NARROW"
    case medium = "MEDIUM"
    case wide = "WIDE"

    var id: String { rawValue }
    var label: String {
        switch self {
        case .narrow: return "Hẹp"
        case .medium: return "Vừa"
        case .wide: return "Rộng"
        }
    }

    var horizontalPt: Double {
        switch self {
        case .narrow: return 14
        case .medium: return 22
        case .wide: return 30
        }
    }
}

enum NovelTtsEngineMode: String, Codable, CaseIterable, Identifiable {
    case edgeNeural = "EDGE_NEURAL"
    case offlineDevice = "OFFLINE_DEVICE"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .edgeNeural: return "Edge Neural AI"
        case .offlineDevice: return "Giọng Offline máy"
        }
    }

    var badgeTag: String {
        switch self {
        case .edgeNeural: return "Hoài My • Nam Minh"
        case .offlineDevice: return "Không cần mạng"
        }
    }

    var statusBadge: String {
        switch self {
        case .edgeNeural: return "Miễn phí"
        case .offlineDevice: return "0ms"
        }
    }

    var subtitle: String {
        switch self {
        case .edgeNeural:
            return "Giọng đọc AI Tiếng Việt tự nhiên như sách nói, miễn phí không cần API key. Tự lưu đệm trên máy để nghe lại offline."
        case .offlineDevice:
            return "Giọng nói iOS tích hợp sẵn (AVSpeechSynthesizer), đọc tức thì 0ms, dùng mọi lúc không cần Wi-Fi / 4G."
        }
    }

    var isCloudAi: Bool { self == .edgeNeural }
}

enum EdgeVietnameseVoicePreset: String, Codable, CaseIterable, Identifiable {
    case hoaiMy = "HOAI_MY"
    case namMinh = "NAM_MINH"

    var id: String { rawValue }

    var shortName: String {
        switch self {
        case .hoaiMy: return "vi-VN-HoaiMyNeural"
        case .namMinh: return "vi-VN-NamMinhNeural"
        }
    }

    var displayName: String {
        switch self {
        case .hoaiMy: return "Hoài My Neural"
        case .namMinh: return "Nam Minh Neural"
        }
    }

    var genderLabel: String {
        switch self {
        case .hoaiMy: return "Nữ"
        case .namMinh: return "Nam"
        }
    }

    var descriptionText: String {
        switch self {
        case .hoaiMy: return "Giọng nữ Tiếng Việt tự nhiên, truyền cảm, chuẩn dấu mượt mà như sách nói"
        case .namMinh: return "Giọng nam Tiếng Việt trầm ấm, rõ chữ, rất hợp tiên hiệp & kiếm hiệp"
        }
    }
}

enum TtsSleepTimerMode: String, Codable, CaseIterable, Identifiable {
    case off = "OFF"
    case min15 = "MIN_15"
    case min30 = "MIN_30"
    case min45 = "MIN_45"
    case min60 = "MIN_60"
    case endOfChapter = "END_OF_CHAPTER"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .off: return "Tắt"
        case .min15: return "15 phút"
        case .min30: return "30 phút"
        case .min45: return "45 phút"
        case .min60: return "60 phút"
        case .endOfChapter: return "Hết chương"
        }
    }

    var shortLabel: String {
        switch self {
        case .off: return "Tắt"
        case .min15: return "15p"
        case .min30: return "30p"
        case .min45: return "45p"
        case .min60: return "60p"
        case .endOfChapter: return "Hết chương"
        }
    }

    var minutes: Int {
        switch self {
        case .off: return 0
        case .min15: return 15
        case .min30: return 30
        case .min45: return 45
        case .min60: return 60
        case .endOfChapter: return -1
        }
    }

    var isEnabled: Bool { self != .off }

    func next() -> TtsSleepTimerMode {
        let all = Self.allCases
        guard let idx = all.firstIndex(of: self) else { return .off }
        return all[(idx + 1) % all.count]
    }
}

struct TtsAudioCacheStats: Equatable {
    var fileCount: Int = 0
    var totalBytes: Int64 = 0

    var formattedSize: String {
        if totalBytes <= 0 { return "0 KB" }
        if totalBytes < 1024 * 1024 {
            return "\(max(1, totalBytes / 1024)) KB"
        }
        return String(format: "%.1f MB", Double(totalBytes) / (1024.0 * 1024.0))
    }
}

enum NovelStorytellingStyle: String, Codable, CaseIterable, Identifiable {
    case expressive = "EXPRESSIVE"
    case epicWuxia = "EPIC_WUXIA"
    case lateNight = "LATE_NIGHT"
    case conversational = "CONVERSATIONAL"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .expressive: return "Truyền cảm"
        case .epicWuxia: return "Kiếm hiệp / Tiên hiệp"
        case .lateNight: return "Đêm khuya thư giãn"
        case .conversational: return "Đời thường hoạt bát"
        }
    }

    var descriptionText: String {
        switch self {
        case .expressive: return "Nhịp kể giàu cảm xúc như sách nói chuyên nghiệp"
        case .epicWuxia: return "Trầm hùng, nhấn mạnh cao trào và khí thế"
        case .lateNight: return "Nhẹ nhàng, chậm rãi, êm dịu dễ ngủ"
        case .conversational: return "Gần gũi, linh hoạt cho ngôn tình & đô thị"
        }
    }

    var offlinePitchOffset: Float {
        switch self {
        case .expressive: return 0.0
        case .epicWuxia: return -0.06
        case .lateNight: return -0.04
        case .conversational: return 0.04
        }
    }

    var offlineRateMultiplier: Float {
        switch self {
        case .expressive: return 0.96
        case .epicWuxia: return 0.94
        case .lateNight: return 0.88
        case .conversational: return 1.02
        }
    }

    var edgePitchDeltaHz: Int {
        switch self {
        case .expressive: return 0
        case .epicWuxia: return -5
        case .lateNight: return -4
        case .conversational: return 3
        }
    }

    var edgeRateDeltaPercent: Int {
        switch self {
        case .expressive: return -2
        case .epicWuxia: return -4
        case .lateNight: return -10
        case .conversational: return 3
        }
    }
}

struct DeviceVoiceInfo: Identifiable, Equatable {
    let identifier: String
    let displayName: String
    let localeLabel: String
    let isHighQuality: Bool

    var id: String { identifier }
}

struct TtsProviderDiagnostic: Equatable {
    let provider: NovelTtsEngineMode
    var isTesting: Bool = false
    var isSuccess: Bool = false
    var message: String = ""
    var latencyMs: Int64? = nil
}

struct NovelReaderSettings: Codable, Equatable {
    var fontSizeSp: Double = 18.5
    var lineHeightMultiplier: Double = 1.65
    var paragraphSpacingDp: Double = 14
    var fontChoice: NovelFontChoice = .lora
    var fontWeightPreset: NovelFontWeightPreset = .normal
    var letterSpacingSp: Double = 0.2
    var customFontId: String = ""
    var customFonts: [CustomFontItem] = []
    var theme: NovelReadingTheme = .sepia
    var textAlign: NovelTextAlign = .left
    var marginPreset: NovelMarginPreset = .medium
    var autoScrollSpeedPxPerSec: Double = 46
    var ttsSpeed: Float = 1.0
    var ttsPitch: Float = 1.0
    var ttsParagraphPauseMs: Int = 550
    var ttsEngineMode: NovelTtsEngineMode = .edgeNeural
    var ttsEdgeVoice: EdgeVietnameseVoicePreset = .hoaiMy
    var ttsStorytellingStyle: NovelStorytellingStyle = .expressive
    var ttsDeviceVoiceId: String = ""
    var ttsCleanAndDialoguePacing: Bool = true
    var ttsAutoFallbackOffline: Bool = true
    var ttsAutoNextChapter: Bool = true

    var activeCustomFont: CustomFontItem? {
        guard fontChoice == .custom, !customFontId.isEmpty else { return nil }
        return customFonts.first { $0.id == customFontId }
    }
}

enum WebNovelCatalog {
    static let defaultDomain = "https://webnovel.vn"
    static let mirrorDomains = ["https://webnovel.vn", "https://www.webnovel.vn"]

    static let genres: [GenreOption] = [
        .init(id: "tien-hiep", name: "Tiên Hiệp", slug: "tien-hiep"),
        .init(id: "kiem-hiep", name: "Kiếm Hiệp", slug: "kiem-hiep"),
        .init(id: "ngon-tinh", name: "Ngôn Tình", slug: "ngon-tinh"),
        .init(id: "xuyen-khong", name: "Xuyên Không", slug: "xuyen-khong"),
        .init(id: "trong-sinh", name: "Trọng Sinh", slug: "trong-sinh"),
        .init(id: "dien-van", name: "Điền Văn", slug: "dien-van"),
        .init(id: "huyen-huyen", name: "Huyền Huyễn", slug: "huyen-huyen"),
        .init(id: "co-dai", name: "Cổ Đại", slug: "co-dai"),
        .init(id: "hien-dai", name: "Hiện Đại", slug: "hien-dai"),
        .init(id: "tong-tai", name: "Tổng Tài", slug: "tong-tai"),
        .init(id: "do-thi", name: "Đô Thị", slug: "do-thi"),
        .init(id: "quan-truong", name: "Quan Trường", slug: "quan-truong"),
        .init(id: "lich-su", name: "Lịch Sử", slug: "lich-su"),
        .init(id: "thap-nien-60-70-80", name: "Thập Niên 60 70 80", slug: "thap-nien-60-70-80"),
        .init(id: "he-thong", name: "Hệ Thống", slug: "he-thong"),
        .init(id: "vong-du", name: "Võng Du", slug: "vong-du"),
        .init(id: "tam-linh", name: "Tâm Linh", slug: "tam-linh"),
        .init(id: "khoa-huyen", name: "Khoa Huyễn", slug: "khoa-huyen"),
        .init(id: "kinh-doanh", name: "Kinh Doanh", slug: "kinh-doanh"),
        .init(id: "phat-trien-ban-than", name: "Bản Thân", slug: "phat-trien-ban-than")
    ]

    static let featuredGenreSlugs = [
        "tien-hiep", "huyen-huyen", "ngon-tinh", "xuyen-khong", "trong-sinh",
        "do-thi", "he-thong", "kiem-hiep", "dien-van", "co-dai",
        "hien-dai", "tong-tai", "thap-nien-60-70-80", "tam-linh"
    ]
}

enum HakoLightNovelCatalog {
    static let defaultDomain = "https://ln.hako.vn"
    static let mirrorDomains = ["https://ln.hako.vn", "https://docln.net", "https://docln.sbs"]

    static let genres: [GenreOption] = [
        .init(id: "action", name: "Action", slug: "action"),
        .init(id: "adapted-to-anime", name: "Adapted to Anime", slug: "adapted-to-anime"),
        .init(id: "adventure", name: "Adventure", slug: "adventure"),
        .init(id: "comedy", name: "Comedy", slug: "comedy"),
        .init(id: "drama", name: "Drama", slug: "drama"),
        .init(id: "ecchi", name: "Ecchi", slug: "ecchi"),
        .init(id: "fantasy", name: "Fantasy", slug: "fantasy"),
        .init(id: "game", name: "Game", slug: "game"),
        .init(id: "gender-bender", name: "Gender Bender", slug: "gender-bender"),
        .init(id: "harem", name: "Harem", slug: "harem"),
        .init(id: "historical", name: "Historical", slug: "historical"),
        .init(id: "horror", name: "Horror", slug: "horror"),
        .init(id: "isekai", name: "Isekai", slug: "isekai"),
        .init(id: "josei", name: "Josei", slug: "josei"),
        .init(id: "magic", name: "Magic", slug: "magic"),
        .init(id: "martial-arts", name: "Martial Arts", slug: "martial-arts"),
        .init(id: "mecha", name: "Mecha", slug: "mecha"),
        .init(id: "mystery", name: "Mystery", slug: "mystery"),
        .init(id: "one-shot", name: "One shot", slug: "one-shot"),
        .init(id: "psychological", name: "Psychological", slug: "psychological"),
        .init(id: "romance", name: "Romance", slug: "romance"),
        .init(id: "school-life", name: "School Life", slug: "school-life"),
        .init(id: "sci-fi", name: "Science Fiction", slug: "science-fiction"),
        .init(id: "seinen", name: "Seinen", slug: "seinen"),
        .init(id: "shoujo", name: "Shoujo", slug: "shoujo"),
        .init(id: "shounen", name: "Shounen", slug: "shounen"),
        .init(id: "slice-of-life", name: "Slice of Life", slug: "slice-of-life"),
        .init(id: "sports", name: "Sports", slug: "sports"),
        .init(id: "supernatural", name: "Supernatural", slug: "supernatural"),
        .init(id: "tragedy", name: "Tragedy", slug: "tragedy"),
        .init(id: "web-novel", name: "Web Novel", slug: "web-novel")
    ]

    static let featuredGenreSlugs = [
        "isekai", "fantasy", "romance", "action", "comedy",
        "school-life", "slice-of-life", "adventure", "drama",
        "supernatural", "mystery", "psychological", "harem", "adapted-to-anime"
    ]
}
