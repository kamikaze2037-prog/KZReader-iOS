import Foundation
import SwiftSoup

extension Element {
    func selectFirst(_ cssQuery: String) throws -> Element? {
        try select(cssQuery).first()
    }
}

protocol ComicSourceProvider: AnyObject {
    func getBaseUrl() -> String
    func updateBaseUrl(_ url: String)
    func fetchHomeFeed() async throws -> HomeFeed
    func fetchLatestUpdates(page: Int) async throws -> [MangaSummary]
    func fetchRanking(period: RankingPeriod, page: Int) async throws -> [MangaSummary]
    func fetchRandomManga(fallbackPool: [MangaSummary]) async throws -> MangaSummary
    func searchAndFilter(filter: BrowseFilter, page: Int) async throws -> [MangaSummary]
    func fetchMangaDetail(mangaUrl: String) async throws -> MangaDetail
    func fetchChapterPages(chapterUrl: String) async throws -> [ChapterPageSource]
    func fetchNovelChapterContent(chapterUrl: String) async throws -> NovelChapterContent
    func testDomainConnection(domainUrl: String) async -> DomainTestResult
}

extension ComicSourceProvider {
    func fetchChapterPages(chapterUrl: String) async throws -> [ChapterPageSource] { [] }
    func fetchNovelChapterContent(chapterUrl: String) async throws -> NovelChapterContent {
        throw NetworkError.message("Nguồn này không hỗ trợ đọc truyện chữ.")
    }
}

final class MangaSourceRouter {
    let truyenQQ: TruyenQQSource
    let zetTruyen: ZetTruyenSource
    let webNovel: WebNovelSource
    let hakoLN: HakoLightNovelSource

    private var activeSource: ComicSourceType = .truyenQQ

    init(dohResolver: DohDnsResolver, prefs: AppPreferences) {
        self.truyenQQ = TruyenQQSource()
        self.zetTruyen = ZetTruyenSource()
        self.webNovel = WebNovelSource()
        self.hakoLN = HakoLightNovelSource(dohResolver: dohResolver)
        sync(with: prefs)
    }

    func sync(with prefs: AppPreferences) {
        activeSource = prefs.activeSource
        truyenQQ.updateBaseUrl(prefs.truyenQQBaseUrl)
        zetTruyen.updateBaseUrl(prefs.zetTruyenBaseUrl)
        webNovel.updateBaseUrl(prefs.webNovelBaseUrl)
        hakoLN.updateBaseUrl(prefs.hakoBaseUrl)
    }

    func provider(for sourceType: ComicSourceType) -> ComicSourceProvider {
        switch sourceType {
        case .truyenQQ: return truyenQQ
        case .zetTruyen: return zetTruyen
        case .webNovel: return webNovel
        case .hakoLN: return hakoLN
        }
    }

    func activeProvider() -> ComicSourceProvider {
        provider(for: activeSource)
    }

    func fetchHomeFeed() async throws -> HomeFeed {
        try await activeProvider().fetchHomeFeed()
    }

    func fetchLatestUpdates(page: Int) async throws -> [MangaSummary] {
        try await activeProvider().fetchLatestUpdates(page: page)
    }

    func fetchRanking(period: RankingPeriod, page: Int) async throws -> [MangaSummary] {
        try await activeProvider().fetchRanking(period: period, page: page)
    }

    func fetchRandomManga(fallbackPool: [MangaSummary]) async throws -> MangaSummary {
        try await activeProvider().fetchRandomManga(fallbackPool: fallbackPool)
    }

    func searchAndFilter(filter: BrowseFilter, page: Int) async throws -> [MangaSummary] {
        try await activeProvider().searchAndFilter(filter: filter, page: page)
    }

    func fetchMangaDetail(mangaUrl: String, sourceType: ComicSourceType? = nil) async throws -> MangaDetail {
        let detected = sourceType ?? ComicSourceType.detectFromUrl(mangaUrl, fallback: activeSource)
        return try await provider(for: detected).fetchMangaDetail(mangaUrl: mangaUrl)
    }

    func fetchChapterPages(chapterUrl: String, sourceType: ComicSourceType? = nil) async throws -> [ChapterPageSource] {
        let detected = sourceType ?? ComicSourceType.detectFromUrl(chapterUrl, fallback: activeSource)
        return try await provider(for: detected).fetchChapterPages(chapterUrl: chapterUrl)
    }

    func fetchNovelChapterContent(chapterUrl: String, sourceType: ComicSourceType? = nil) async throws -> NovelChapterContent {
        let detected = sourceType ?? ComicSourceType.detectFromUrl(chapterUrl, fallback: activeSource)
        return try await provider(for: detected).fetchNovelChapterContent(chapterUrl: chapterUrl)
    }

    func testDomain(sourceType: ComicSourceType, domainUrl: String) async -> DomainTestResult {
        await provider(for: sourceType).testDomainConnection(domainUrl: domainUrl)
    }
}
