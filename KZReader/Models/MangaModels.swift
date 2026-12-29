import Foundation
import CryptoKit

enum ContentMode: String, Codable, CaseIterable, Identifiable {
    case comic = "COMIC"
    case novel = "NOVEL"

    var id: String { rawValue }
    var label: String {
        switch self {
        case .comic: return "Truyện tranh"
        case .novel: return "Truyện chữ"
        }
    }
}

enum ThemeMode: String, Codable, CaseIterable, Identifiable {
    case system = "SYSTEM"
    case light = "LIGHT"
    case dark = "DARK"

    var id: String { rawValue }
    var label: String {
        switch self {
        case .system: return "Tự động theo hệ thống"
        case .light: return "Sáng"
        case .dark: return "Tối"
        }
    }
}

enum ComicSourceType: String, Codable, CaseIterable, Identifiable {
    case truyenQQ = "TRUYEN_QQ"
    case zetTruyen = "ZET_TRUYEN"
    case webNovel = "WEB_NOVEL"
    case hakoLN = "HAKO_LN"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .truyenQQ: return "TruyenQQ"
        case .zetTruyen: return "ZetTruyen"
        case .webNovel: return "WebNovel.vn"
        case .hakoLN: return "Hako Light Novel"
        }
    }

    var shortBadge: String {
        switch self {
        case .truyenQQ: return "TruyenQQ"
        case .zetTruyen: return "ZetTruyen"
        case .webNovel: return "WebNovel"
        case .hakoLN: return "Hako LN"
        }
    }

    var roleLabel: String {
        switch self {
        case .truyenQQ: return "Nguồn chính"
        case .zetTruyen: return "Nguồn dự phòng"
        case .webNovel: return "Tiểu thuyết"
        case .hakoLN: return "Light Novel • Chống chặn"
        }
    }

    var defaultDomain: String {
        switch self {
        case .truyenQQ: return TruyenQQCatalog.defaultDomain
        case .zetTruyen: return "https://www.zettruyen6.com"
        case .webNovel: return WebNovelCatalog.defaultDomain
        case .hakoLN: return HakoLightNovelCatalog.defaultDomain
        }
    }

    var mirrorDomains: [String] {
        switch self {
        case .truyenQQ: return TruyenQQCatalog.mirrorDomains
        case .zetTruyen:
            return [
                "https://www.zettruyen6.com",
                "https://zettruyen6.com",
                "https://zettruyen.net",
                "https://zettruyen.top"
            ]
        case .webNovel: return WebNovelCatalog.mirrorDomains
        case .hakoLN: return HakoLightNovelCatalog.mirrorDomains
        }
    }

    var contentMode: ContentMode {
        switch self {
        case .truyenQQ, .zetTruyen: return .comic
        case .webNovel, .hakoLN: return .novel
        }
    }

    var isNovel: Bool { contentMode == .novel }

    static var comicSources: [ComicSourceType] { [.truyenQQ, .zetTruyen] }
    static var novelSources: [ComicSourceType] { [.webNovel, .hakoLN] }

    static func detectFromUrl(_ url: String?, fallback: ComicSourceType = .truyenQQ) -> ComicSourceType {
        let lower = (url ?? "").lowercased()
        if lower.contains("hako.vn") || lower.contains("hako.re") || lower.contains("hako.vip")
            || lower.contains("docln.net") || lower.contains("docln.sbs") || lower.contains("docln.in") {
            return .hakoLN
        }
        if lower.contains("webnovel.vn") { return .webNovel }
        if lower.contains("zettruyen") { return .zetTruyen }
        if lower.contains("truyenqq") { return .truyenQQ }
        return fallback
    }

    static func detectFromIdOrUrl(id: String?, url: String?, fallback: ComicSourceType = .truyenQQ) -> ComicSourceType {
        let lowerId = (id ?? "").lowercased()
        if lowerId.hasPrefix("hk-") || lowerId.hasPrefix("hkc-") { return .hakoLN }
        if lowerId.hasPrefix("wn-") || lowerId.hasPrefix("wnc-") { return .webNovel }
        if lowerId.hasPrefix("zt-") || lowerId.hasPrefix("ztc-") { return .zetTruyen }
        return detectFromUrl(url, fallback: fallback)
    }
}

enum AccentPalette: String, Codable, CaseIterable, Identifiable {
    case coral = "CORAL"
    case indigo = "INDIGO"
    case emerald = "EMERALD"
    case rose = "ROSE"
    case ocean = "OCEAN"
    case violet = "VIOLET"
    case amber = "AMBER"
    case lime = "LIME"
    case custom = "CUSTOM"

    var id: String { rawValue }
    var label: String {
        switch self {
        case .coral: return "Cam San Hô"
        case .indigo: return "Xanh Tím Điện"
        case .emerald: return "Ngọc Lục Bảo"
        case .rose: return "Hồng Anh Đào"
        case .ocean: return "Xanh Đại Dương"
        case .violet: return "Tím Hoàng Gia"
        case .amber: return "Hổ Phách Nắng"
        case .lime: return "Xanh Bạc Hà"
        case .custom: return "Tự chọn"
        }
    }

    static var presets: [AccentPalette] {
        allCases.filter { $0 != .custom }
    }
}

enum ReadingMode: String, Codable, CaseIterable, Identifiable {
    case webtoon = "WEBTOON"
    case pagedLTR = "PAGED_LTR"
    case pagedRTL = "PAGED_RTL"

    var id: String { rawValue }
    var label: String {
        switch self {
        case .webtoon: return "Cuộn dọc Webtoon"
        case .pagedLTR: return "Lật ngang (Trái → Phải)"
        case .pagedRTL: return "Lật ngang Manga (Phải → Trái)"
        }
    }
}

enum RankingPeriod: String, Codable, CaseIterable, Identifiable {
    case day = "DAY"
    case week = "WEEK"
    case month = "MONTH"
    case favorite = "FAVORITE"

    var id: String { rawValue }
    var label: String {
        switch self {
        case .day: return "Top Ngày"
        case .week: return "Top Tuần"
        case .month: return "Top Tháng"
        case .favorite: return "Yêu Thích"
        }
    }

    var pathSegment: String {
        switch self {
        case .day: return "top-ngay.html"
        case .week: return "top-tuan.html"
        case .month: return "top-thang.html"
        case .favorite: return "top-yeu-thich.html"
        }
    }
}

struct GenreOption: Codable, Equatable, Hashable, Identifiable {
    let id: String
    let name: String
    let slug: String
}

struct StatusOption: Codable, Equatable, Hashable, Identifiable {
    let code: String
    let label: String
    var id: String { code }
}

struct CountryOption: Codable, Equatable, Hashable, Identifiable {
    let code: String
    let label: String
    var id: String { code }
}

struct SortOption: Codable, Equatable, Hashable, Identifiable {
    let code: String
    let label: String
    var id: String { code }
}

struct BrowseFilter: Codable, Equatable {
    var query: String = ""
    var genreId: String = ""
    var genreSlug: String = ""
    var genreName: String = ""
    var includeGenres: [GenreOption] = []
    var excludeGenres: [GenreOption] = []
    var statusCode: String = "-1"
    var countryCode: String = "0"
    var sortCode: String = "2"

    var effectiveIncludeGenres: [GenreOption] {
        if !includeGenres.isEmpty { return includeGenres }
        if !genreId.isEmpty || !genreSlug.isEmpty {
            return [
                GenreOption(
                    id: genreId.isEmpty ? genreSlug : genreId,
                    name: genreName.isEmpty ? genreSlug : genreName,
                    slug: genreSlug.isEmpty ? genreId : genreSlug
                )
            ]
        }
        return []
    }

    var hasActiveFilters: Bool {
        !genreId.isEmpty || !includeGenres.isEmpty || !excludeGenres.isEmpty
            || statusCode != "-1" || countryCode != "0" || sortCode != "2"
    }
}

struct MangaSummary: Codable, Equatable, Hashable, Identifiable {
    let id: String
    var title: String
    var url: String
    var coverUrl: String
    var latestChapter: String = ""
    var updatedAgo: String = ""
    var badge: String = ""
    var views: String = ""
}

struct ChapterItem: Codable, Equatable, Hashable, Identifiable {
    let id: String
    var mangaId: String
    var title: String
    var url: String
    var updatedAt: String = ""
    var chapterNumber: Float = 0
    var volumeTitle: String = ""
    var volumeCoverUrl: String = ""
    var volumeIndex: Int = 0
}

struct ChapterPageSource: Codable, Equatable, Hashable {
    let urls: [String]
    let referer: String
    let chapterUrl: String
}

struct MangaDetail: Codable, Equatable {
    let id: String
    var title: String
    var otherName: String = ""
    var url: String
    var coverUrl: String
    var author: String = ""
    var status: String = ""
    var likes: String = ""
    var followers: String = ""
    var views: String = ""
    var genres: [GenreOption] = []
    var description: String = ""
    var chapters: [ChapterItem] = []

    var asSummary: MangaSummary {
        MangaSummary(
            id: id,
            title: title,
            url: url,
            coverUrl: coverUrl,
            latestChapter: chapters.first?.title ?? "",
            badge: status,
            views: views
        )
    }
}

struct HomeFeed: Equatable {
    let featured: [MangaSummary]
    let latest: [MangaSummary]
    let sourceHost: String
}

struct DomainTestResult: Equatable {
    let success: Bool
    let latencyMs: Int64
    let parsedCount: Int
    let message: String
}

struct ReaderEnhancementSettings: Codable, Equatable {
    var sharpness: Float = 0
    var contrast: Float = 1.0
    var inkBoost: Float = 0
    var saturation: Float = 1.0
    var paperGrain: Float = 0
    var photoGrainAmount: Float = 0
    var photoGrainSize: Float = 0.5
    var photoGrainColor: Bool = false

    var isDefault: Bool {
        sharpness <= 0.01 && abs(contrast - 1.0) <= 0.01 && inkBoost <= 0.01
            && abs(saturation - 1.0) <= 0.01 && paperGrain <= 0.01 && photoGrainAmount <= 0.01
    }
}

struct ReadingHistoryEntry: Codable, Equatable, Identifiable {
    let mangaId: String
    var title: String
    var url: String
    var coverUrl: String
    var lastChapterId: String
    var lastChapterTitle: String
    var lastChapterUrl: String
    var lastPageIndex: Int
    var totalPages: Int
    var lastParagraphIndex: Int
    var totalParagraphs: Int
    var contentMode: ContentMode
    var sourceType: ComicSourceType
    var updatedAt: Int64

    var id: String { mangaId }

    var progressFraction: Double {
        if contentMode == .novel {
            guard totalParagraphs > 0 else { return 0 }
            return min(1, max(0, Double(lastParagraphIndex + 1) / Double(totalParagraphs)))
        } else {
            guard totalPages > 0 else { return 0 }
            return min(1, max(0, Double(lastPageIndex + 1) / Double(totalPages)))
        }
    }
}

struct FollowedMangaEntry: Codable, Equatable, Identifiable {
    let mangaId: String
    var title: String
    var url: String
    var coverUrl: String
    var latestChapter: String
    var author: String
    var status: String
    var contentMode: ContentMode
    var sourceType: ComicSourceType
    var followedAt: Int64

    var id: String { mangaId }
}

struct DownloadedChapterEntry: Codable, Equatable, Identifiable {
    let chapterId: String
    var mangaId: String
    var mangaTitle: String
    var mangaUrl: String
    var mangaCoverUrl: String
    var chapterTitle: String
    var chapterUrl: String
    var contentMode: ContentMode
    var sourceType: ComicSourceType
    var pageCount: Int
    var sizeBytes: Int64
    var downloadedAt: Int64

    var id: String { "\(mangaId)__\(chapterId)" }
}

enum IdSanitizer {
    static func fromUrl(_ url: String, fallbackPrefix: String = "item") -> String {
        let noQuery = url.components(separatedBy: "?").first ?? url
        let noHash = noQuery.components(separatedBy: "#").first ?? noQuery
        let trimmed = noHash.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let last = trimmed.components(separatedBy: "/").last ?? trimmed
        var base = last
        if base.hasSuffix(".html") { base = String(base.dropLast(5)) }
        if base.hasSuffix(".htm") { base = String(base.dropLast(4)) }
        let cleaned = sanitizeChars(base)
        if !cleaned.isEmpty && cleaned.count <= 120 { return cleaned }
        if cleaned.count > 120 {
            return String(cleaned.prefix(100)) + "-" + shortHash(url)
        }
        return "\(fallbackPrefix)-\(shortHash(url))"
    }

    static func sanitizeId(_ raw: String, fallbackPrefix: String = "id") -> String {
        let cleaned = sanitizeChars(raw)
        if !cleaned.isEmpty && cleaned.count <= 120 { return cleaned }
        return "\(fallbackPrefix)-\(shortHash(raw))"
    }

    private static func sanitizeChars(_ input: String) -> String {
        let replaced = input.replacingOccurrences(
            of: "[^a-zA-Z0-9_\\-]",
            with: "-",
            options: .regularExpression
        )
        let collapsed = replaced.replacingOccurrences(
            of: "-+",
            with: "-",
            options: .regularExpression
        )
        return collapsed.trimmingCharacters(in: CharacterSet(charactersIn: "-"))
    }

    static func shortHash(_ input: String) -> String {
        let digest = SHA256.hash(data: Data(input.utf8))
        return digest.prefix(6).map { String(format: "%02x", $0) }.joined()
    }
}

enum TruyenQQCatalog {
    static let defaultDomain = "https://truyenqqko.com"
    static let mirrorDomains = [
        "https://truyenqqko.com",
        "https://truyenqqto.com",
        "https://truyenqqgo.com",
        "https://truyenqqno.com"
    ]

    static let genres: [GenreOption] = [
        .init(id: "26", name: "Action", slug: "action-26"),
        .init(id: "27", name: "Adventure", slug: "adventure-27"),
        .init(id: "62", name: "Anime", slug: "anime-62"),
        .init(id: "91", name: "Chuyển Sinh", slug: "chuyen-sinh-91"),
        .init(id: "90", name: "Cổ Đại", slug: "co-dai-90"),
        .init(id: "28", name: "Comedy", slug: "comedy-28"),
        .init(id: "60", name: "Comic", slug: "comic-60"),
        .init(id: "99", name: "Demons", slug: "demons-99"),
        .init(id: "100", name: "Detective", slug: "detective-100"),
        .init(id: "96", name: "Doujinshi", slug: "doujinshi-96"),
        .init(id: "29", name: "Drama", slug: "drama-29"),
        .init(id: "30", name: "Fantasy", slug: "fantasy-30"),
        .init(id: "45", name: "Gender Bender", slug: "gender-bender-45"),
        .init(id: "47", name: "Harem", slug: "harem-47"),
        .init(id: "51", name: "Historical", slug: "historical-51"),
        .init(id: "44", name: "Horror", slug: "horror-44"),
        .init(id: "468", name: "Huyền Huyễn", slug: "huyen-huyen-468"),
        .init(id: "85", name: "Isekai", slug: "isekai-85"),
        .init(id: "54", name: "Josei", slug: "josei-54"),
        .init(id: "69", name: "Mafia", slug: "mafia-69"),
        .init(id: "58", name: "Magic", slug: "magic-58"),
        .init(id: "469", name: "Manga", slug: "manga-469"),
        .init(id: "35", name: "Manhua", slug: "manhua-35"),
        .init(id: "49", name: "Manhwa", slug: "manhwa-49"),
        .init(id: "41", name: "Martial Arts", slug: "martial-arts-41"),
        .init(id: "101", name: "Military", slug: "military-101"),
        .init(id: "39", name: "Mystery", slug: "mystery-39"),
        .init(id: "87", name: "Ngôn Tình", slug: "ngon-tinh-87"),
        .init(id: "95", name: "One shot", slug: "one-shot-95"),
        .init(id: "40", name: "Psychological", slug: "psychological-40"),
        .init(id: "36", name: "Romance", slug: "romance-36"),
        .init(id: "37", name: "School Life", slug: "school-life-37"),
        .init(id: "43", name: "Sci-fi", slug: "sci-fi-43"),
        .init(id: "42", name: "Seinen", slug: "seinen-42"),
        .init(id: "38", name: "Shoujo", slug: "shoujo-38"),
        .init(id: "98", name: "Shoujo Ai", slug: "shoujo-ai-98"),
        .init(id: "31", name: "Shounen", slug: "shounen-31"),
        .init(id: "86", name: "Shounen Ai", slug: "shounen-ai-86"),
        .init(id: "46", name: "Slice of life", slug: "slice-of-life-46"),
        .init(id: "57", name: "Sports", slug: "sports-57"),
        .init(id: "32", name: "Supernatural", slug: "supernatural-32"),
        .init(id: "52", name: "Tragedy", slug: "tragedy-52"),
        .init(id: "82", name: "Trọng Sinh", slug: "trong-sinh-82"),
        .init(id: "92", name: "Truyện Màu", slug: "truyen-mau-92"),
        .init(id: "55", name: "Webtoon", slug: "webtoon-55"),
        .init(id: "88", name: "Xuyên Không", slug: "xuyen-khong-88")
    ]

    static let statuses: [StatusOption] = [
        .init(code: "-1", label: "Tất cả"),
        .init(code: "0", label: "Đang tiến hành"),
        .init(code: "2", label: "Hoàn thành")
    ]

    static let countries: [CountryOption] = [
        .init(code: "0", label: "Tất cả"),
        .init(code: "1", label: "Trung Quốc"),
        .init(code: "2", label: "Việt Nam"),
        .init(code: "3", label: "Hàn Quốc"),
        .init(code: "4", label: "Nhật Bản"),
        .init(code: "5", label: "Mỹ")
    ]

    static let sorts: [SortOption] = [
        .init(code: "2", label: "Ngày cập nhật"),
        .init(code: "0", label: "Ngày đăng giảm dần"),
        .init(code: "4", label: "Lượt xem giảm dần"),
        .init(code: "6", label: "Lượt theo dõi")
    ]
}

enum ZetTruyenCatalog {
    static let genres: [GenreOption] = [
        .init(id: "action", name: "Action", slug: "action"),
        .init(id: "adventure", name: "Adventure", slug: "adventure"),
        .init(id: "anime", name: "Anime", slug: "anime"),
        .init(id: "chuyen-sinh", name: "Chuyển Sinh", slug: "chuyen-sinh"),
        .init(id: "co-dai", name: "Cổ Đại", slug: "co-dai"),
        .init(id: "comedy", name: "Comedy", slug: "comedy"),
        .init(id: "comic", name: "Comic", slug: "comic"),
        .init(id: "cooking", name: "Cooking", slug: "cooking"),
        .init(id: "doujinshi", name: "Doujinshi", slug: "doujinshi"),
        .init(id: "drama", name: "Drama", slug: "drama"),
        .init(id: "fantasy", name: "Fantasy", slug: "fantasy"),
        .init(id: "gender-bender", name: "Gender Bender", slug: "gender-bender"),
        .init(id: "historical", name: "Historical", slug: "historical"),
        .init(id: "horror", name: "Horror", slug: "horror"),
        .init(id: "live-action", name: "Live action", slug: "live-action"),
        .init(id: "manga", name: "Manga", slug: "manga"),
        .init(id: "manhua", name: "Manhua", slug: "manhua"),
        .init(id: "manhwa", name: "Manhwa", slug: "manhwa"),
        .init(id: "martial-arts", name: "Martial Arts", slug: "martial-arts"),
        .init(id: "mecha", name: "Mecha", slug: "mecha"),
        .init(id: "mystery", name: "Mystery", slug: "mystery"),
        .init(id: "ngon-tinh", name: "Ngôn Tình", slug: "ngon-tinh"),
        .init(id: "psychological", name: "Psychological", slug: "psychological"),
        .init(id: "romance", name: "Romance", slug: "romance"),
        .init(id: "school-life", name: "School Life", slug: "school-life"),
        .init(id: "sci-fi", name: "Sci-fi", slug: "sci-fi"),
        .init(id: "shoujo", name: "Shoujo", slug: "shoujo"),
        .init(id: "shoujo-ai", name: "Shoujo Ai", slug: "shoujo-ai"),
        .init(id: "shounen", name: "Shounen", slug: "shounen"),
        .init(id: "shounen-ai", name: "Shounen Ai", slug: "shounen-ai"),
        .init(id: "slice-of-life", name: "Slice of Life", slug: "slice-of-life"),
        .init(id: "sports", name: "Sports", slug: "sports"),
        .init(id: "supernatural", name: "Supernatural", slug: "supernatural"),
        .init(id: "thieu-nhi", name: "Thiếu Nhi", slug: "thieu-nhi"),
        .init(id: "tragedy", name: "Tragedy", slug: "tragedy"),
        .init(id: "trinh-tham", name: "Trinh Thám", slug: "trinh-tham"),
        .init(id: "truyen-mau", name: "Truyện Màu", slug: "truyen-mau"),
        .init(id: "truyen-scan", name: "Truyện scan", slug: "truyen-scan"),
        .init(id: "tu-tien", name: "Tu Tiên", slug: "tu-tien"),
        .init(id: "webtoon", name: "Webtoon", slug: "webtoon"),
        .init(id: "xuyen-khong", name: "Xuyên Không", slug: "xuyen-khong"),
        .init(id: "dam-my", name: "Đam Mỹ", slug: "dam-my")
    ]
}

enum SourceGenreCatalog {
    static func genres(for sourceType: ComicSourceType) -> [GenreOption] {
        switch sourceType {
        case .truyenQQ: return TruyenQQCatalog.genres
        case .zetTruyen: return ZetTruyenCatalog.genres
        case .webNovel: return WebNovelCatalog.genres
        case .hakoLN: return HakoLightNovelCatalog.genres
        }
    }

    static func featuredGenres(for sourceType: ComicSourceType) -> [GenreOption] {
        if sourceType == .webNovel {
            let map = Dictionary(uniqueKeysWithValues: WebNovelCatalog.genres.map { ($0.slug, $0) })
            let picked = WebNovelCatalog.featuredGenreSlugs.compactMap { map[$0] }
            return Array(distinctBySlug(picked + WebNovelCatalog.genres).prefix(14))
        }
        if sourceType == .hakoLN {
            let map = Dictionary(uniqueKeysWithValues: HakoLightNovelCatalog.genres.map { ($0.slug, $0) })
            let picked = HakoLightNovelCatalog.featuredGenreSlugs.compactMap { map[$0] }
            return Array(distinctBySlug(picked + HakoLightNovelCatalog.genres).prefix(14))
        }
        let preferred = [
            "Action", "Fantasy", "Manhwa", "Manhua", "Manga",
            "Chuyển Sinh", "Xuyên Không", "Romance", "Martial Arts",
            "Drama", "Tragedy", "Horror", "Comedy", "Ngôn Tình"
        ]
        let all = genres(for: sourceType)
        let byName = Dictionary(uniqueKeysWithValues: all.map { ($0.name.lowercased(), $0) })
        let picked = preferred.compactMap { byName[$0.lowercased()] }
        return Array(distinctBySlug(picked + all).prefix(14))
    }

    private static func distinctBySlug(_ list: [GenreOption]) -> [GenreOption] {
        var seen = Set<String>()
        var out: [GenreOption] = []
        for g in list where seen.insert(g.slug).inserted {
            out.append(g)
        }
        return out
    }
}
