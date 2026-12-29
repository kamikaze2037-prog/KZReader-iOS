import Foundation
import SwiftSoup

final class TruyenQQSource: ComicSourceProvider {
    private let http = HTTPClient(timeout: 22)
    private let lock = NSLock()
    private var baseUrl = TruyenQQCatalog.defaultDomain
    private var observedCoverSize = "190x247"
    private var knownHighResCovers: [String: String] = [:]
    private var recentRandomIds: [String] = []

    func getBaseUrl() -> String {
        lock.lock(); defer { lock.unlock() }
        return baseUrl
    }

    func updateBaseUrl(_ url: String) {
        lock.lock()
        baseUrl = StringUtils.normalizeBaseUrl(url)
        lock.unlock()
    }

    func fetchHomeFeed() async throws -> HomeFeed {
        let base = getBaseUrl()
        let doc: Document
        if let d = try? await fetchDocument("\(base)/doc-truyen", referer: "\(base)/") {
            doc = d
        } else {
            doc = try await fetchDocument("\(base)/", referer: "\(base)/")
        }

        let featured = distinctById(parseMangaNodes(
            try? doc.select("#list_suggest li, .story-list-suggest li, .list_grid_out li, .homepage_suggest li, .owl-carousel .item"),
            baseUrl: base
        ))
        let latest = distinctById(parseMangaNodes(
            try? doc.select("ul.list_grid.grid li, .list_grid li, .story-list li, div.list-story .item"),
            baseUrl: base
        ))

        let effectiveFeatured = Array((featured.isEmpty ? latest : featured).prefix(12))
        let effectiveLatest = latest.isEmpty ? featured : latest
        if effectiveFeatured.isEmpty && effectiveLatest.isEmpty {
            throw NetworkError.message("Không phân tích được danh sách truyện từ \(base). Trang có thể đang bảo trì hoặc đã đổi tên miền.")
        }

        let host = base.replacingOccurrences(of: "https://", with: "").replacingOccurrences(of: "http://", with: "")
        return HomeFeed(featured: effectiveFeatured, latest: effectiveLatest, sourceHost: host)
    }

    func fetchLatestUpdates(page: Int) async throws -> [MangaSummary] {
        let base = getBaseUrl()
        let url = page <= 1 ? "\(base)/truyen-moi-cap-nhat.html" : "\(base)/truyen-moi-cap-nhat/trang-\(page).html"
        let doc = try await fetchDocument(url, referer: "\(base)/")
        return distinctById(parseMangaNodes(try? doc.select("ul.list_grid.grid li, .list_grid li, .story-list li"), baseUrl: base))
    }

    func fetchRanking(period: RankingPeriod, page: Int) async throws -> [MangaSummary] {
        let base = getBaseUrl()
        let pathNoExt = period.pathSegment.replacingOccurrences(of: ".html", with: "")
        let url = page <= 1 ? "\(base)/\(period.pathSegment)" : "\(base)/\(pathNoExt)/trang-\(page).html"
        let doc = try await fetchDocument(url, referer: "\(base)/")
        return distinctById(parseMangaNodes(try? doc.select("ul.list_grid.grid li, .list_grid li, .story-list li"), baseUrl: base))
    }

    func fetchRandomManga(fallbackPool: [MangaSummary]) async throws -> MangaSummary {
        var candidates: [MangaSummary] = []
        let roll = Int.random(in: 0..<4)
        switch roll {
        case 0, 1:
            candidates = (try? await fetchLatestUpdates(page: Int.random(in: 1...60))) ?? []
        case 2:
            candidates = (try? await fetchRanking(period: RankingPeriod.allCases.randomElement() ?? .day, page: Int.random(in: 1...20))) ?? []
        default:
            let g = TruyenQQCatalog.genres.randomElement() ?? TruyenQQCatalog.genres[0]
            candidates = (try? await searchAndFilter(filter: BrowseFilter(genreId: g.id, genreSlug: g.slug), page: Int.random(in: 1...10))) ?? []
        }
        if candidates.isEmpty {
            candidates = (try? await fetchLatestUpdates(page: Int.random(in: 1...8))) ?? []
        }
        if candidates.isEmpty { candidates = fallbackPool }
        if candidates.isEmpty {
            let home = try await fetchHomeFeed()
            candidates = home.latest + home.featured
        }
        let valid = distinctById(candidates.filter { !$0.url.isEmpty && !$0.title.isEmpty })
        guard !valid.isEmpty else {
            throw NetworkError.message("Không tìm thấy truyện ngẫu nhiên từ TruyenQQ.")
        }
        let withChapters = valid.filter { !$0.latestChapter.isEmpty }
        let pool = withChapters.isEmpty ? valid : withChapters
        lock.lock()
        let recentSet = Set(recentRandomIds)
        lock.unlock()
        let unseen = pool.filter { !recentSet.contains($0.id) }
        let picked = (unseen.isEmpty ? pool : unseen).randomElement()!
        lock.lock()
        recentRandomIds.append(picked.id)
        if recentRandomIds.count > 30 { recentRandomIds.removeFirst() }
        lock.unlock()
        return picked
    }

    func searchAndFilter(filter: BrowseFilter, page: Int) async throws -> [MangaSummary] {
        let base = getBaseUrl()
        let trimmed = filter.query.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            return await searchByKeyword(trimmed, page: page, base: base)
        }
        let url = buildBrowseUrl(base: base, filter: filter, page: page)
        let doc = try await fetchDocument(url, referer: "\(base)/")
        return distinctById(parseMangaNodes(
            try? doc.select("ul.list_grid.grid li, ul.list_grid li, .list_grid_out li, .list_grid li, .story-list li, div.list-story .item"),
            baseUrl: base
        ))
    }

    private func searchByKeyword(_ query: String, page: Int, base: String) async -> [MangaSummary] {
        let encoded = StringUtils.urlEncode(query)
        let pagePath = page > 1 ? "/trang-\(page).html" : ".html"
        if let doc = try? await fetchDocument("\(base)/tim-kiem\(pagePath)?q=\(encoded)", referer: "\(base)/") {
            let items = extractSearchItems(doc, base: base)
            if !items.isEmpty { return items }
        }
        let unaccented = StringUtils.stripVietnameseAccents(query)
        if !unaccented.isEmpty && unaccented.lowercased() != query.lowercased() {
            let enc2 = StringUtils.urlEncode(unaccented)
            if let doc = try? await fetchDocument("\(base)/tim-kiem\(pagePath)?q=\(enc2)", referer: "\(base)/") {
                let items = extractSearchItems(doc, base: base)
                if !items.isEmpty { return items }
            }
        }
        if page > 1 { return [] }
        let ajax = await fetchAjaxSearch(query: query, base: base)
        if !ajax.isEmpty { return ajax }
        if !unaccented.isEmpty && unaccented.lowercased() != query.lowercased() {
            return await fetchAjaxSearch(query: unaccented, base: base)
        }
        return []
    }

    private func extractSearchItems(_ doc: Document, base: String) -> [MangaSummary] {
        let primary = distinctById(parseMangaNodes(
            try? doc.select("ul.list_grid.grid li, ul.list_grid li, .list_grid_out li, .list_grid li, .story-list li, .list_search li, .search_result li, div.list-story .item"),
            baseUrl: base,
            isSearch: true
        ))
        if !primary.isEmpty { return primary }
        return distinctById(parseMangaNodes(
            try? doc.select(".main_content li:has(a[href*='/truyen-tranh/']), .div_middle li:has(a[href*='/truyen-tranh/']), #main_homepage li:has(a[href*='/truyen-tranh/']), main li:has(a[href*='/truyen-tranh/'])"),
            baseUrl: base,
            isSearch: true
        ))
    }

    private func fetchAjaxSearch(query: String, base: String) async -> [MangaSummary] {
        guard let resp = try? await http.postForm(
            "\(base)/frontend/search/search",
            fields: [("search", query), ("type", "0")],
            referer: "\(base)/",
            headers: [
                "X-Requested-With": "XMLHttpRequest",
                "Origin": base,
                "Accept": "text/html, */*; q=0.01"
            ]
        ), (200...299).contains(resp.statusCode) else { return [] }
        let body = resp.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !body.isEmpty, let frag = try? SwiftSoup.parseBodyFragment(body, base) else { return [] }
        let fromList = distinctById(parseMangaNodes(try? frag.select("li, .search_item, .item"), baseUrl: base, isSearch: true))
        if !fromList.isEmpty { return fromList }
        guard let anchors = try? frag.select("a[href*='/truyen-tranh/']") else { return [] }
        var out: [MangaSummary] = []
        for a in anchors.array() {
            let href = ((try? a.attr("href")) ?? "").trimmingCharacters(in: .whitespaces)
            guard !href.isEmpty && href != "#" else { continue }
            let fullUrl = StringUtils.resolveUrl(href, baseUrl: base)
            let title = nonEmpty(
                try? a.selectFirst(".name, .book_name, h3, p")?.text(),
                try? a.attr("title"),
                try? a.text()
            )
            guard !title.isEmpty else { continue }
            let mangaId = IdSanitizer.fromUrl(fullUrl, fallbackPrefix: "manga")
            let rawCover = extractImageUrl(try? a.selectFirst("img"), baseUrl: base, upgrade: false)
            let cover = enhanceSearchCover(mangaId: mangaId, rawCover: rawCover)
            out.append(MangaSummary(id: mangaId, title: title, url: fullUrl, coverUrl: cover))
        }
        return distinctById(out)
    }

    private func buildBrowseUrl(base: String, filter: BrowseFilter, page: Int) -> String {
        let includes = filter.effectiveIncludeGenres
        let excludes = filter.excludeGenres
        if includes.count == 1 && excludes.isEmpty && !includes[0].slug.isEmpty
            && filter.statusCode == "-1" && filter.countryCode == "0" && filter.sortCode == "2" {
            let slug = includes[0].slug
            return page <= 1 ? "\(base)/the-loai/\(slug).html" : "\(base)/the-loai/\(slug)/trang-\(page).html"
        }
        let catIds = includes.compactMap { numericId($0) }
        let notCatIds = excludes.compactMap { numericId($0) }
        let seg = page > 1 ? "/trang-\(page).html" : ".html"
        var params: [String] = []
        if !catIds.isEmpty { params.append("category=\(catIds.joined(separator: ","))") }
        params.append("notcategory=\(notCatIds.joined(separator: ","))")
        params.append("country=\(filter.countryCode)")
        params.append("status=\(filter.statusCode)")
        params.append("minchapter=0")
        params.append("sort=\(filter.sortCode)")
        return "\(base)/tim-kiem-nang-cao\(seg)?\(params.joined(separator: "&"))"
    }

    private func numericId(_ g: GenreOption) -> String? {
        if !g.id.isEmpty && g.id.allSatisfy({ $0.isNumber }) { return g.id }
        if let last = g.slug.split(separator: "-").last, last.allSatisfy({ $0.isNumber }) {
            return String(last)
        }
        return nil
    }

    func fetchMangaDetail(mangaUrl: String) async throws -> MangaDetail {
        let base = getBaseUrl()
        let resolvedUrl = StringUtils.resolveUrl(mangaUrl, baseUrl: base)
        let doc = try await fetchDocument(resolvedUrl, referer: "\(base)/")
        let finalUrl = doc.location().hasPrefix("http") ? doc.location() : resolvedUrl
        let effectiveBase = StringUtils.extractOrigin(finalUrl) ?? base

        let mangaId = IdSanitizer.fromUrl(finalUrl, fallbackPrefix: "manga")
        let title = nonEmpty(try? doc.selectFirst("h1[itemprop=name], .book_other h1, .book_detail h1, h1")?.text(), fallback: "Không rõ tên truyện")
        let coverEl = try? doc.selectFirst(".book_avatar img, .book_detail img, img[itemprop=image]")
        let coverUrl = extractImageUrl(coverEl, baseUrl: effectiveBase)
        observeCover(mangaId: mangaId, coverUrl: coverUrl)

        let otherName = ((try? doc.selectFirst("li.othername .col-xs-9, .other-name, h2.other-name")?.text()) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let authorEls = (try? doc.select("li.author a, li.author .col-xs-9, .info .author a"))?.array() ?? []
        let authorJoined = authorEls.compactMap { try? $0.text().trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }.joined(separator: ", ")
        let author = authorJoined.isEmpty ? "Đang cập nhật" : authorJoined
        let status = nonEmpty(try? doc.selectFirst("li.status p.col-xs-9, li.status .col-xs-9, .status p.col-xs-9")?.text(), fallback: "Đang cập nhật")

        var likes = ""; var followers = ""; var views = ""
        if let infoItems = try? doc.select(".list-info li, .book_other ul.list-info li") {
            for li in infoItems.array() {
                let label = ((try? li.selectFirst("p.name, .col-xs-3")?.text()) ?? "").lowercased()
                let value = ((try? li.selectFirst("p.col-xs-9, .col-xs-9")?.text()) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                if label.contains("thích") { likes = value }
                else if label.contains("theo dõi") { followers = value }
                else if label.contains("lượt xem") { views = value }
            }
        }

        var genreAnchors = (try? doc.select(".book_other ul.list01 li a, .book_detail ul.list01 li a, .book_info ul.list01 li a, ul.list01 li.li03 a, .list-tag-story a, .info .kind a"))?.array() ?? []
        if genreAnchors.isEmpty {
            genreAnchors = (try? doc.select(".book_other a[href*='/the-loai/'], .book_detail a[href*='/the-loai/'], .book_info a[href*='/the-loai/']"))?.array() ?? []
        }
        var seenGenres = Set<String>()
        let genres: [GenreOption] = genreAnchors.compactMap { a in
            let name = ((try? a.text()) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let href = ((try? a.attr("href")) ?? "").trimmingCharacters(in: .whitespaces)
            guard !name.isEmpty, !href.isEmpty, seenGenres.insert(name.lowercased()).inserted else { return nil }
            let slug = (href.components(separatedBy: "/").last ?? "").replacingOccurrences(of: ".html", with: "")
            let id = slug.components(separatedBy: "-").last ?? slug
            return GenreOption(id: id, name: name, slug: slug)
        }

        let description = nonEmpty(
            try? doc.selectFirst(".story-detail-info.detail-content, .story-detail-info, .detail-content p, .book_detail .detail-content")?.text(),
            fallback: "Chưa có mô tả cho bộ truyện này."
        )

        var rawChapters: [ChapterItem] = []
        var seenChap = Set<String>()
        if let rows = try? doc.select(".works-chapter-list .works-chapter-item, .list_chapter .works-chapter-item, div.list-chapter li.row") {
            for row in rows.array() {
                guard let a = try? row.selectFirst("a") else { continue }
                let href = ((try? a.attr("href")) ?? "").trimmingCharacters(in: .whitespaces)
                guard !href.isEmpty else { continue }
                let chUrl = StringUtils.resolveUrl(href, baseUrl: effectiveBase)
                let chId = IdSanitizer.fromUrl(chUrl, fallbackPrefix: "chap")
                guard seenChap.insert(chId).inserted else { continue }
                let chTitle = nonEmpty(try? a.text(), fallback: "Chương mới")
                let chUpdated = ((try? row.selectFirst(".time-chap, .col-xs-4, .text-right")?.text()) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                rawChapters.append(ChapterItem(
                    id: chId,
                    mangaId: mangaId,
                    title: chTitle,
                    url: chUrl,
                    updatedAt: chUpdated,
                    chapterNumber: StringUtils.extractChapterNumber(chTitle)
                ))
            }
        }

        let chapters = ensureNewestFirst(rawChapters)
        return MangaDetail(
            id: mangaId, title: title, otherName: otherName, url: finalUrl,
            coverUrl: coverUrl, author: author, status: status, likes: likes,
            followers: followers, views: views, genres: genres, description: description,
            chapters: chapters
        )
    }

    func fetchChapterPages(chapterUrl: String) async throws -> [ChapterPageSource] {
        let base = getBaseUrl()
        let resolvedUrl = StringUtils.resolveUrl(chapterUrl, baseUrl: base)
        let doc = try await fetchDocument(resolvedUrl, referer: "\(base)/")
        let finalChapterUrl = doc.location().hasPrefix("http") ? doc.location() : resolvedUrl
        let effectiveBase = StringUtils.extractOrigin(finalChapterUrl) ?? base
        let refererRoot = "\(effectiveBase)/"

        let selectors = [
            ".story-see-content .page-chapter img",
            ".chapter_content .page-chapter img",
            ".page-chapter img",
            ".story-see-content img",
            ".chapter_content img",
            ".reading-detail img",
            ".content_detail img",
            "#content_chap img, .box_doc img"
        ]

        var pages: [ChapterPageSource] = []
        for sel in selectors {
            if let imgs = try? doc.select(sel), !imgs.isEmpty() {
                let extracted = extractPages(from: imgs.array(), baseUrl: effectiveBase, refererRoot: refererRoot, chapterUrl: finalChapterUrl)
                if !extracted.isEmpty {
                    pages = extracted
                    break
                }
            }
        }

        if pages.isEmpty, let noscripts = try? doc.select(".story-see-content noscript, .chapter_content noscript, .page-chapter noscript") {
            var nsImgs: [Element] = []
            for ns in noscripts.array() {
                if let frag = try? SwiftSoup.parseBodyFragment(ns.data(), effectiveBase),
                   let found = try? frag.select("img") {
                    nsImgs.append(contentsOf: found.array())
                }
            }
            pages = extractPages(from: nsImgs, baseUrl: effectiveBase, refererRoot: refererRoot, chapterUrl: finalChapterUrl)
        }

        guard !pages.isEmpty else {
            throw NetworkError.message("Không tìm thấy hình ảnh trang truyện. Chương có thể đang bị khóa hoặc tên miền đã đổi.")
        }
        return pages
    }

    func testDomainConnection(domainUrl: String) async -> DomainTestResult {
        let normalized = StringUtils.normalizeBaseUrl(domainUrl)
        let start = StringUtils.nowMs()
        do {
            let doc = try await fetchDocument("\(normalized)/doc-truyen", referer: "\(normalized)/")
            let items = distinctById(parseMangaNodes(try? doc.select("ul.list_grid.grid li, .list_grid li, #list_suggest li"), baseUrl: normalized))
            let elapsed = StringUtils.nowMs() - start
            if !items.isEmpty {
                return DomainTestResult(success: true, latencyMs: elapsed, parsedCount: items.count, message: "Kết nối thành công (\(elapsed)ms) — tìm thấy \(items.count) truyện.")
            }
            return DomainTestResult(success: false, latencyMs: elapsed, parsedCount: 0, message: "Trang phản hồi (\(elapsed)ms) nhưng không đọc được cấu trúc truyện.")
        } catch {
            let elapsed = StringUtils.nowMs() - start
            return DomainTestResult(success: false, latencyMs: elapsed, parsedCount: 0, message: "Lỗi kết nối: \(error.localizedDescription)")
        }
    }

    // MARK: - Helpers
    private func fetchDocument(_ url: String, referer: String) async throws -> Document {
        let resp = try await http.get(url, referer: referer)
        guard (200...299).contains(resp.statusCode) else {
            let hint = (resp.statusCode == 403 || resp.statusCode == 503)
                ? "HTTP \(resp.statusCode) — Nguồn có thể đang bật chống bot hoặc đổi tên miền."
                : "HTTP \(resp.statusCode)"
            throw NetworkError.httpStatus(resp.statusCode, hint)
        }
        let html = resp.text
        guard !html.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw NetworkError.emptyBody }
        return try SwiftSoup.parse(html, resp.finalURL.isEmpty ? url : resp.finalURL)
    }

    private func parseMangaNodes(_ elements: Elements?, baseUrl: String, isSearch: Bool = false) -> [MangaSummary] {
        guard let elements = elements else { return [] }
        var out: [MangaSummary] = []
        for el in elements.array() {
            guard let anchor = (try? el.selectFirst(".book_name a, h3 a, .title a, a[title]"))
                ?? (try? el.selectFirst("a[href*='/truyen-tranh/']")) else { continue }
            let href = ((try? anchor.attr("href")) ?? "").trimmingCharacters(in: .whitespaces)
            guard !href.isEmpty && href != "#" else { continue }
            let fullUrl = StringUtils.resolveUrl(href, baseUrl: baseUrl)
            let title = nonEmpty(
                try? el.selectFirst(".search_info .name, p.name, .book_name a, h3 a")?.text(),
                try? anchor.attr("title"),
                try? anchor.text()
            )
            guard !title.isEmpty else { continue }
            let mangaId = IdSanitizer.fromUrl(fullUrl, fallbackPrefix: "manga")
            let rawCover = extractImageUrl(try? el.selectFirst(".book_avatar img, .search_avatar img, img"), baseUrl: baseUrl, upgrade: false)
            let coverUrl: String
            if isSearch {
                coverUrl = enhanceSearchCover(mangaId: mangaId, rawCover: rawCover)
            } else {
                let upgraded = upgradeCoverUrl(rawCover)
                observeCover(mangaId: mangaId, coverUrl: upgraded)
                coverUrl = upgraded
            }
            let latest = ((try? el.selectFirst(".last_chapter a, .last_chapter, .cl99, .chapter-latest")?.text()) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let updatedAgo = ((try? el.selectFirst(".time-ago, .time_ago, .top-notice .time-ago")?.text()) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let badge = ((try? el.selectFirst(".type-label, .hot, .badge")?.text()) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            out.append(MangaSummary(id: mangaId, title: title, url: fullUrl, coverUrl: coverUrl, latestChapter: latest, updatedAgo: updatedAgo, badge: badge))
        }
        return out
    }

    private func extractPages(from imgs: [Element], baseUrl: String, refererRoot: String, chapterUrl: String) -> [ChapterPageSource] {
        var seen = Set<String>()
        var results: [ChapterPageSource] = []
        let attrs = ["data-original", "src", "data-cdn", "data-src", "data-sv2", "data-s", "data-lazy-src", "data-lazy", "data-image"]
        for img in imgs {
            var candidates: [String] = []
            for attr in attrs {
                let val = ((try? img.attr(attr)) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                if !val.isEmpty { candidates.append(val) }
            }
            if let onErr = try? img.attr("onerror"), !onErr.isEmpty {
                for m in StringUtils.allRegexMatches(in: onErr, pattern: "(?:this\\.src|src)\\s*=\\s*['\"]([^'\"]+)['\"]") {
                    if m.count > 1 && !m[1].isEmpty { candidates.append(m[1]) }
                }
            }
            var resolved: [String] = []
            for raw in candidates {
                let cleaned = raw.replacingOccurrences(of: " ", with: "%20")
                let low = cleaned.lowercased()
                if cleaned.isEmpty || low.hasPrefix("data:image") || low.hasPrefix("javascript:") || low == "about:blank" { continue }
                let full = StringUtils.resolveUrl(cleaned, baseUrl: baseUrl)
                if full.isEmpty || isNonChapterUiImage(full) { continue }
                if !resolved.contains(full) { resolved.append(full) }
                if full.lowercased().hasPrefix("http://") {
                    let https = "https://" + String(full.dropFirst(7))
                    if !resolved.contains(https) { resolved.append(https) }
                }
            }
            if let primary = resolved.first, seen.insert(primary).inserted {
                results.append(ChapterPageSource(urls: resolved, referer: refererRoot, chapterUrl: chapterUrl))
            }
        }
        return results
    }

    private func isNonChapterUiImage(_ url: String) -> Bool {
        let lower = url.lowercased()
        let pathOnly = (lower.components(separatedBy: "?").first ?? lower).components(separatedBy: "#").first ?? lower
        let fileName = pathOnly.components(separatedBy: "/").last ?? ""
        let blocked: Set<String> = ["loading.gif", "load.gif", "loader.gif", "spinner.gif", "spacer.gif", "blank.gif", "1x1.gif", "pixel.gif", "logo.png", "logo.jpg", "logo.webp", "logo.svg", "donate.png", "donate.jpg", "donate.webp"]
        if blocked.contains(fileName) { return true }
        return pathOnly.contains("/ads/") || pathOnly.contains("/banners/") || pathOnly.contains("/banner/")
            || pathOnly.contains("/avatars/") || pathOnly.contains("/template/frontend/images/")
            || fileName.hasPrefix("logo-") || fileName.hasPrefix("banner-") || fileName.hasPrefix("donate-")
    }

    private func extractImageUrl(_ img: Element?, baseUrl: String, upgrade: Bool = true) -> String {
        guard let img = img else { return "" }
        let rawList = [
            (try? img.attr("data-original")) ?? "",
            (try? img.attr("data-cdn")) ?? "",
            (try? img.attr("data-src")) ?? "",
            (try? img.attr("data-lazy-src")) ?? "",
            (try? img.attr("src")) ?? ""
        ]
        for raw in rawList {
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            let low = trimmed.lowercased()
            if trimmed.isEmpty || low.hasPrefix("data:image") || low.hasPrefix("javascript:") || low == "about:blank" { continue }
            let resolved = StringUtils.resolveUrl(trimmed, baseUrl: baseUrl)
            let fname = (resolved.lowercased().components(separatedBy: "?").first ?? resolved).components(separatedBy: "/").last ?? ""
            if ["loading.gif", "load.gif", "loader.gif", "spinner.gif", "spacer.gif", "blank.gif"].contains(fname) { continue }
            return upgrade ? upgradeCoverUrl(resolved) : resolved
        }
        return ""
    }

    private func observeCover(mangaId: String, coverUrl: String) {
        guard !coverUrl.isEmpty, !mangaId.isEmpty else { return }
        if let m = StringUtils.firstRegexMatch(in: coverUrl, pattern: "/(\\d{2,4})x(\\d{2,4})/") {
            if let w = Int(m[1]), let h = Int(m[2]), w >= 180 && h >= 220 && w <= 600 && h <= 900 {
                lock.lock(); observedCoverSize = "\(w)x\(h)"; lock.unlock()
            }
        }
        lock.lock()
        if knownHighResCovers.count > 600 { knownHighResCovers.removeAll() }
        knownHighResCovers[mangaId] = coverUrl
        lock.unlock()
    }

    private func enhanceSearchCover(mangaId: String, rawCover: String) -> String {
        let upgraded = upgradeCoverUrl(rawCover)
        lock.lock(); let cached = knownHighResCovers[mangaId]; lock.unlock()
        if let c = cached, !c.isEmpty, c != upgraded {
            ImageLoader.shared.registerFallbacks(primary: c, fallbacks: [upgraded, rawCover])
            return c
        }
        return upgraded
    }

    private func upgradeCoverUrl(_ rawUrl: String) -> String {
        let trimmed = rawUrl.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        var working = trimmed
        var fallbacks: [String] = []

        if let m = StringUtils.firstRegexMatch(in: working, pattern: "(?i)^(https?://[^/]+)/cdn-cgi/image/[^/]+/(.+)$") {
            let origin = m[1]; let inner = m[2]
            let unwrapped = inner.lowercased().hasPrefix("http") ? inner : (inner.hasPrefix("/") ? "\(origin)\(inner)" : "\(origin)/\(inner)")
            if unwrapped != working { fallbacks.append(working); working = unwrapped }
        }

        if let m = StringUtils.firstRegexMatch(in: working, pattern: "/(\\d{2,4})x(\\d{2,4})/") {
            if let w = Int(m[1]), let h = Int(m[2]), w < 185 || h < 240 {
                lock.lock(); let pref = observedCoverSize; lock.unlock()
                let upgraded = working.replacingOccurrences(of: m[0], with: "/\(pref)/")
                if upgraded != working {
                    fallbacks.append(working)
                    if pref != "190x247" { fallbacks.append(working.replacingOccurrences(of: m[0], with: "/190x247/")) }
                    fallbacks.append(trimmed)
                    ImageLoader.shared.registerFallbacks(primary: upgraded, fallbacks: fallbacks)
                    return upgraded
                }
            }
        }
        if !fallbacks.isEmpty {
            ImageLoader.shared.registerFallbacks(primary: working, fallbacks: fallbacks)
        }
        return working
    }

    private func ensureNewestFirst(_ chapters: [ChapterItem]) -> [ChapterItem] {
        let numbered = chapters.filter { $0.chapterNumber > 0 }
        guard numbered.count >= 2 else { return chapters }
        var asc = 0; var desc = 0
        for i in 0..<(numbered.count - 1) {
            if numbered[i + 1].chapterNumber > numbered[i].chapterNumber { asc += 1 }
            else if numbered[i + 1].chapterNumber < numbered[i].chapterNumber { desc += 1 }
        }
        return asc > desc ? Array(chapters.reversed()) : chapters
    }

    private func distinctById(_ items: [MangaSummary]) -> [MangaSummary] {
        var seen = Set<String>()
        return items.filter { seen.insert($0.id).inserted }
    }

    private func nonEmpty(_ values: String?..., fallback: String = "") -> String {
        for v in values {
            if let s = v?.trimmingCharacters(in: .whitespacesAndNewlines), !s.isEmpty { return s }
        }
        return fallback
    }
}
