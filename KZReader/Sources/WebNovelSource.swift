import Foundation
import SwiftSoup

final class WebNovelSource: ComicSourceProvider {
    static let idPrefix = "wn-"
    static let chapPrefix = "wnc-"

    private static let nonNovelSlugs: Set<String> = [
        "all", "truyen-moi-dang", "truyen-duoc-yeu-thich-nhat", "truyen-duoc-xem-nhieu-nhat",
        "truyen-full", "truyen-hot", "truyen-de-cu", "truyen-moi", "hoan-thanh",
        "tien-hiep", "kiem-hiep", "ngon-tinh", "xuyen-khong", "trong-sinh", "dien-van",
        "huyen-huyen", "co-dai", "hien-dai", "tong-tai", "do-thi", "quan-truong",
        "lich-su", "thap-nien-60-70-80", "he-thong", "vong-du", "tam-linh", "khoa-huyen",
        "kinh-doanh", "phat-trien-ban-than", "sach-hay", "blog", "history", "tim-kiem",
        "search", "the-loai", "danh-sach", "bang-xep-hang", "tac-gia", "author",
        "gioi-thieu", "lien-he", "chinh-sach", "dieu-khoan", "dang-nhap", "dang-ky",
        "tai-khoan", "nap-xu", "hoi-vien", "ajax", "login", "register", "user", "profile"
    ]

    private let http = HTTPClient(timeout: 22)
    private let lock = NSLock()
    private var baseUrl = ComicSourceType.webNovel.defaultDomain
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
        async let homeTask = fetchDocument("\(base)/", referer: "\(base)/")
        async let allTask: Document? = try? fetchDocument("\(base)/all/", referer: "\(base)/")
        let homeDoc = try await homeTask
        let allDoc = await allTask

        let effectiveBase = StringUtils.extractOrigin(homeDoc.location()) ?? base
        let featured = Array(distinctById(extractFeatured(homeDoc, baseUrl: effectiveBase)).prefix(10))
        let latestFromAll = allDoc.map { extractListing($0, baseUrl: StringUtils.extractOrigin($0.location()) ?? effectiveBase) } ?? []
        let latestFromHome = extractListing(homeDoc, baseUrl: effectiveBase)
        let effLatest = distinctById(latestFromAll.isEmpty ? latestFromHome : latestFromAll)
        let effFeatured = featured.isEmpty ? Array(effLatest.prefix(8)) : featured
        if effFeatured.isEmpty && effLatest.isEmpty {
            throw NetworkError.message("Không phân tích được danh sách truyện chữ từ \(base).")
        }
        let host = effectiveBase.replacingOccurrences(of: "https://", with: "").replacingOccurrences(of: "http://", with: "")
        return HomeFeed(featured: effFeatured, latest: effLatest, sourceHost: host)
    }

    func fetchLatestUpdates(page: Int) async throws -> [MangaSummary] {
        let base = getBaseUrl()
        let p = max(1, page)
        let url = p == 1 ? "\(base)/all/" : "\(base)/all/\(p)/"
        let doc = try await fetchDocument(url, referer: "\(base)/")
        return distinctById(extractListing(doc, baseUrl: StringUtils.extractOrigin(doc.location()) ?? base))
    }

    func fetchRanking(period: RankingPeriod, page: Int) async throws -> [MangaSummary] {
        let base = getBaseUrl()
        let p = max(1, page)
        let slug: String
        switch period {
        case .day: slug = "truyen-duoc-xem-nhieu-nhat"
        case .week: slug = "truyen-moi-dang"
        case .month: slug = "truyen-full"
        case .favorite: slug = "truyen-duoc-yeu-thich-nhat"
        }
        let url = p == 1 ? "\(base)/\(slug)/" : "\(base)/\(slug)/\(p)/"
        if let doc = try? await fetchDocument(url, referer: "\(base)/") {
            let items = distinctById(extractListing(doc, baseUrl: StringUtils.extractOrigin(doc.location()) ?? base))
            if !items.isEmpty { return items }
        }
        let home = try await fetchDocument("\(base)/", referer: "\(base)/")
        return distinctById(extractRankingCards(home, baseUrl: StringUtils.extractOrigin(home.location()) ?? base))
    }

    func fetchRandomManga(fallbackPool: [MangaSummary]) async throws -> MangaSummary {
        var candidates = (try? await fetchLatestUpdates(page: Int.random(in: 1...5))) ?? []
        if candidates.isEmpty { candidates = fallbackPool }
        if candidates.isEmpty {
            let home = try await fetchHomeFeed()
            candidates = home.latest + home.featured
        }
        let valid = distinctById(candidates.filter { !$0.url.isEmpty && !$0.title.isEmpty })
        guard !valid.isEmpty else { throw NetworkError.message("Không tìm thấy truyện chữ ngẫu nhiên từ WebNovel.vn.") }
        lock.lock(); let recent = Set(recentRandomIds); lock.unlock()
        let unseen = valid.filter { !recent.contains($0.id) }
        let picked = (unseen.isEmpty ? valid : unseen).randomElement()!
        lock.lock()
        recentRandomIds.append(picked.id)
        if recentRandomIds.count > 30 { recentRandomIds.removeFirst() }
        lock.unlock()
        return picked
    }

    func searchAndFilter(filter: BrowseFilter, page: Int) async throws -> [MangaSummary] {
        let base = getBaseUrl()
        let p = max(1, page)
        let q = filter.query.trimmingCharacters(in: .whitespacesAndNewlines)
        if !q.isEmpty {
            let first = await searchByKeyword(q, page: p, base: base)
            if !first.isEmpty { return first }
            let unacc = StringUtils.stripVietnameseAccents(q)
            if !unacc.isEmpty && unacc.lowercased() != q.lowercased() {
                return await searchByKeyword(unacc, page: p, base: base)
            }
            return []
        }

        let slug = filter.effectiveIncludeGenres.first?.slug.trimmingCharacters(in: CharacterSet(charactersIn: "/")) ?? ""
        let targetSlug: String
        if !slug.isEmpty { targetSlug = slug }
        else if filter.statusCode == "2" { targetSlug = "truyen-full" }
        else if filter.statusCode == "0" { targetSlug = "truyen-moi-dang" }
        else if filter.sortCode == "4" || filter.sortCode == "6" { targetSlug = "truyen-duoc-xem-nhieu-nhat" }
        else { targetSlug = "all" }

        let url = p == 1 ? "\(base)/\(targetSlug)/" : "\(base)/\(targetSlug)/\(p)/"
        let doc = try await fetchDocument(url, referer: "\(base)/")
        return distinctById(extractListing(doc, baseUrl: StringUtils.extractOrigin(doc.location()) ?? base))
    }

    private func searchByKeyword(_ query: String, page: Int, base: String) async -> [MangaSummary] {
        let enc = StringUtils.urlEncode(query)
        let urls = page <= 1 ? ["\(base)/tim-kiem/?tukhoa=\(enc)"] : ["\(base)/tim-kiem/\(page)/?tukhoa=\(enc)", "\(base)/tim-kiem/?tukhoa=\(enc)&page=\(page)"]
        for u in urls {
            if let doc = try? await fetchDocument(u, referer: "\(base)/") {
                let items = distinctById(extractListing(doc, baseUrl: StringUtils.extractOrigin(doc.location()) ?? base))
                if !items.isEmpty { return items }
            }
        }
        return []
    }

    func fetchMangaDetail(mangaUrl: String) async throws -> MangaDetail {
        let base = getBaseUrl()
        let resolved = StringUtils.resolveUrl(mangaUrl, baseUrl: base)
        let doc = try await fetchDocument(resolved, referer: "\(base)/")
        let finalUrl = doc.location().hasPrefix("http") ? doc.location() : resolved
        let effectiveBase = StringUtils.extractOrigin(finalUrl) ?? base
        let novelId = makeNovelId(finalUrl)

        let title = nonEmpty(
            try? doc.selectFirst("h1.book-detail__title, #book-detail-title, h1")?.text(),
            (try? doc.selectFirst("meta[property=og:title]")?.attr("content"))?.components(separatedBy: " - ").first,
            fallback: "Không rõ tên truyện"
        )
        let coverEl = try? doc.selectFirst(".book-detail__cover img, figure.book-detail__cover img, .book-thumb img")
        let cover = nonEmpty(
            extractImageUrl(coverEl, baseUrl: effectiveBase),
            StringUtils.resolveUrl((try? doc.selectFirst("meta[property=og:image]")?.attr("content")) ?? "", baseUrl: effectiveBase)
        )
        let author = nonEmpty(try? doc.selectFirst(".book-detail__author a, a[href*='/tac-gia/'], a[itemprop=author]")?.text(), fallback: "Đang cập nhật")
        let status = nonEmpty(try? doc.selectFirst(".book-detail__cover .status__text, .book-detail__status .status__text")?.text(), fallback: "Đang ra")
        let views = ((try? doc.select(".book-detail__stats .book-detail__stat-text"))?.array() ?? []).compactMap { try? $0.text().trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }.joined(separator: " • ")

        var seenG = Set<String>()
        let genres: [GenreOption] = ((try? doc.select(".book-detail__genres a.genre, .book-detail__genres a[href]"))?.array() ?? []).compactMap { a in
            let name = ((try? a.text()) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let href = ((try? a.attr("href")) ?? "").trimmingCharacters(in: .whitespaces)
            let full = StringUtils.resolveUrl(href, baseUrl: effectiveBase)
            let slug = (URL(string: full)?.path ?? "").trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            guard !name.isEmpty, !slug.isEmpty, seenG.insert(slug.lowercased()).inserted else { return nil }
            return GenreOption(id: slug, name: name, slug: slug)
        }.prefix(12).map { $0 }

        let desc = nonEmpty(
            try? doc.selectFirst(".book-detail__summary, #panel-summary .book-detail__summary, .desc-text")?.text(),
            try? doc.selectFirst("meta[property=og:description], meta[name=description]")?.attr("content"),
            fallback: "Chưa có giới thiệu cho bộ truyện chữ này."
        )

        let p1Root = (try? doc.selectFirst("#chapterList, .chapter-list, #panel-chapters .list-chapter, #panel-chapters")) ?? doc.body() ?? doc
        var allChapters = extractChapters(from: p1Root, novelId: novelId, baseUrl: effectiveBase)

        let (storyId, storySlug) = extractAjaxMeta(doc: doc, finalUrl: finalUrl)
        let maxPage = min(150, extractMaxPage(doc))
        if maxPage > 1 {
            for pageNum in 2...maxPage {
                let batch = await fetchChapterPage(pageNum: pageNum, storyId: storyId, storySlug: storySlug, novelId: novelId, novelUrl: finalUrl, base: effectiveBase)
                allChapters.append(contentsOf: batch)
            }
        }

        // Deduplicate & keep newest first
        var seenC = Set<String>()
        let unique = allChapters.filter { seenC.insert($0.id).inserted }
        let ordered = ensureNewestFirst(unique)

        return MangaDetail(
            id: novelId, title: title, url: finalUrl, coverUrl: cover,
            author: author, status: status, views: views, genres: genres,
            description: desc, chapters: ordered
        )
    }

    private func fetchChapterPage(pageNum: Int, storyId: String?, storySlug: String, novelId: String, novelUrl: String, base: String) async -> [ChapterItem] {
        if let sid = storyId, !sid.isEmpty, !storySlug.isEmpty {
            if let resp = try? await http.postForm(
                "\(base)/ajax",
                fields: [("story_id", sid), ("page", String(pageNum)), ("slug", storySlug), ("type", "list_chapter")],
                referer: novelUrl,
                headers: ["X-Requested-With": "XMLHttpRequest", "Accept": "application/json, text/javascript, */*; q=0.01"]
            ), (200...299).contains(resp.statusCode),
               let json = try? JSONSerialization.jsonObject(with: resp.data) as? [String: Any],
               let chapHtml = json["chap_list"] as? String, !chapHtml.isEmpty,
               let frag = try? SwiftSoup.parseBodyFragment(chapHtml, base),
               let body = frag.body() {
                let items = extractChapters(from: body, novelId: novelId, baseUrl: base)
                if !items.isEmpty { return items }
            }
        }
        let pageUrl = "\(novelUrl.trimmingCharacters(in: CharacterSet(charactersIn: "/")))/\(pageNum)/"
        if let doc = try? await fetchDocument(pageUrl, referer: novelUrl) {
            let root = (try? doc.selectFirst("#chapterList")) ?? doc.body() ?? doc
            return extractChapters(from: root, novelId: novelId, baseUrl: base)
        }
        return []
    }

    func fetchNovelChapterContent(chapterUrl: String) async throws -> NovelChapterContent {
        let base = getBaseUrl()
        let resolved = StringUtils.resolveUrl(chapterUrl, baseUrl: base)
        let doc = try await fetchDocument(resolved, referer: "\(base)/")
        let finalUrl = doc.location().hasPrefix("http") ? doc.location() : resolved
        let effectiveBase = StringUtils.extractOrigin(finalUrl) ?? base

        let title = nonEmpty(
            try? doc.selectFirst("p.reader__chapter, .reader__chapter, h1.chapter-title, h2.chapter-title, .chapter-title")?.text(),
            (try? doc.title())?.components(separatedBy: " - ").first,
            fallback: "Nội dung chương"
        )

        let prevUrl = extractNavLink(doc, cls: "prev", baseUrl: effectiveBase)
        let nextUrl = extractNavLink(doc, cls: "next", baseUrl: effectiveBase)

        var contentEl: Element?
        for sel in ["#chapter-c", "article.reader__content", ".reader__content", "#chapter-content", ".chapter-content", ".reading-content", ".entry-content", "article"] {
            if let cand = try? doc.selectFirst(sel), ((try? cand.text().count) ?? 0) >= 80 {
                contentEl = cand
                break
            }
        }
        guard let container = contentEl else {
            throw NetworkError.message("Không trích xuất được nội dung văn bản từ WebNovel.vn (có thể chương VIP/khóa).")
        }

        _ = try? container.select("script, style, noscript, iframe, ins, form, button, nav, header, footer, .unlock__full, .unlock__chapter, .reader__actions, .ads, .ad, .advertisement, .adsbygoogle, .chapter-nav, .comment, .comments, .share, .social, [style*='display:none'], [style*='display: none']").remove()

        let paragraphs = extractCleanParagraphs(container)
        guard !paragraphs.isEmpty else {
            throw NetworkError.message("Nội dung chương đang trống hoặc yêu cầu mở khóa trên WebNovel.vn.")
        }
        return NovelChapterContent(chapterTitle: title, paragraphs: paragraphs, prevChapterUrl: prevUrl, nextChapterUrl: nextUrl)
    }

    func testDomainConnection(domainUrl: String) async -> DomainTestResult {
        let normalized = StringUtils.normalizeBaseUrl(domainUrl)
        let start = StringUtils.nowMs()
        do {
            let doc = try await fetchDocument("\(normalized)/all/", referer: "\(normalized)/")
            let items = distinctById(extractListing(doc, baseUrl: normalized))
            let elapsed = StringUtils.nowMs() - start
            return DomainTestResult(
                success: !items.isEmpty, latencyMs: elapsed, parsedCount: items.count,
                message: items.isEmpty ? "Trang phản hồi nhưng chưa thấy truyện chữ." : "Kết nối WebNovel.vn thành công (\(elapsed)ms) — \(items.count) truyện."
            )
        } catch {
            let elapsed = StringUtils.nowMs() - start
            return DomainTestResult(success: false, latencyMs: elapsed, parsedCount: 0, message: "Lỗi kết nối: \(error.localizedDescription)")
        }
    }

    // MARK: - Helpers
    private func fetchDocument(_ url: String, referer: String) async throws -> Document {
        let resp = try await http.get(url, referer: referer)
        guard (200...299).contains(resp.statusCode) else {
            throw NetworkError.httpStatus(resp.statusCode, "HTTP \(resp.statusCode) từ WebNovel.vn.")
        }
        return try SwiftSoup.parse(resp.text, resp.finalURL.isEmpty ? url : resp.finalURL)
    }

    private func extractFeatured(_ doc: Document, baseUrl: String) -> [MangaSummary] {
        var out: [MangaSummary] = []
        if let slides = try? doc.select("a.hero-slide[href]") {
            for s in slides.array() {
                let href = ((try? s.attr("href")) ?? "").trimmingCharacters(in: .whitespaces)
                guard isValidNovelUrl(href, baseUrl: baseUrl) else { continue }
                let full = StringUtils.resolveUrl(href, baseUrl: baseUrl)
                let img = try? s.selectFirst("img")
                let cover = extractImageUrl(img, baseUrl: baseUrl)
                let title = nonEmpty(try? img?.attr("alt"), try? s.attr("title"), try? s.text())
                guard title.count >= 2, !cover.isEmpty else { continue }
                out.append(MangaSummary(id: makeNovelId(full), title: title, url: full, coverUrl: cover, badge: "Nổi bật"))
            }
        }
        return out.isEmpty ? extractRankingCards(doc, baseUrl: baseUrl) : out
    }

    private func extractRankingCards(_ doc: Document, baseUrl: String) -> [MangaSummary] {
        guard let links = try? doc.select("a.ranking__link[href]") else { return [] }
        return links.array().compactMap { link -> MangaSummary? in
            let href = ((try? link.attr("href")) ?? "").trimmingCharacters(in: .whitespaces)
            guard isValidNovelUrl(href, baseUrl: baseUrl) else { return nil }
            let full = StringUtils.resolveUrl(href, baseUrl: baseUrl)
            let img = try? link.selectFirst("img")
            let title = nonEmpty(try? link.selectFirst("h3.ranking__name, .ranking__name")?.text(), try? link.attr("title"), try? img?.attr("alt"))
            let cover = extractImageUrl(img, baseUrl: baseUrl)
            let badge = ((try? link.selectFirst(".status__text")?.text()) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard title.count >= 2 else { return nil }
            return MangaSummary(id: makeNovelId(full), title: title, url: full, coverUrl: cover, badge: badge)
        }
    }

    private func extractListing(_ doc: Document, baseUrl: String) -> [MangaSummary] {
        var results: [MangaSummary] = []
        if let cards = try? doc.select(".catx-card") {
            for card in cards.array() {
                let anchor = (card.tagName().lowercased() == "a" && card.hasAttr("href")) ? card : (try? card.selectFirst(".catx-card__title a[href], .catx-card__media a[href], a[itemprop=url], a[href]"))
                guard let a = anchor else { continue }
                let href = ((try? a.attr("href")) ?? "").trimmingCharacters(in: .whitespaces)
                guard isValidNovelUrl(href, baseUrl: baseUrl) else { continue }
                let full = StringUtils.resolveUrl(href, baseUrl: baseUrl)
                let img = try? card.selectFirst(".catx-card__media img, img")
                let title = nonEmpty(try? card.selectFirst(".catx-card__title, h3, h2")?.text(), try? a.attr("title"), try? img?.attr("alt"))
                guard title.count >= 2 else { continue }
                let cover = extractImageUrl(img, baseUrl: baseUrl)
                let chapterMeta = ((try? card.select(".catx-meta__text"))?.array() ?? []).compactMap { try? $0.text() }.first { $0.lowercased().contains("chương") } ?? ""
                let badge = ((try? card.selectFirst(".status__text")?.text()) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                results.append(MangaSummary(id: makeNovelId(full), title: title, url: full, coverUrl: cover, latestChapter: chapterMeta, badge: badge))
            }
        }
        if results.count < 12, let books = try? doc.select("a.book-card[href]") {
            for b in books.array() {
                let href = ((try? b.attr("href")) ?? "").trimmingCharacters(in: .whitespaces)
                guard isValidNovelUrl(href, baseUrl: baseUrl) else { continue }
                let full = StringUtils.resolveUrl(href, baseUrl: baseUrl)
                let img = try? b.selectFirst("img")
                let title = nonEmpty(try? b.selectFirst("h3.book-card__title, .book-card__title")?.text(), try? b.attr("title"), try? img?.attr("alt"))
                guard title.count >= 2 else { continue }
                results.append(MangaSummary(id: makeNovelId(full), title: title, url: full, coverUrl: extractImageUrl(img, baseUrl: baseUrl)))
            }
        }
        return results.isEmpty ? extractRankingCards(doc, baseUrl: baseUrl) : results
    }

    private func extractChapters(from root: Element, novelId: String, baseUrl: String) -> [ChapterItem] {
        var anchors = (try? root.select("a.chapter-item__link[href]"))?.array() ?? []
        if anchors.isEmpty {
            anchors = (try? root.select("a[href*='/chuong-'], a[href*='/chapter-']"))?.array() ?? []
        }
        return anchors.compactMap { a in
            let href = ((try? a.attr("href")) ?? "").trimmingCharacters(in: .whitespaces)
            guard !href.isEmpty, !href.hasPrefix("#"), !href.lowercased().hasPrefix("javascript") else { return nil }
            let chUrl = StringUtils.resolveUrl(href, baseUrl: baseUrl)
            let title = nonEmpty(try? a.text(), fallback: "Chương mới")
            return ChapterItem(
                id: Self.chapPrefix + IdSanitizer.fromUrl(chUrl, fallbackPrefix: "chap"),
                mangaId: novelId,
                title: title,
                url: chUrl,
                chapterNumber: StringUtils.extractChapterNumber(title)
            )
        }
    }

    private func extractCleanParagraphs(_ container: Element) -> [String] {
        var rawHtml = (try? container.html()) ?? ""
        rawHtml = StringUtils.replacingRegex(in: rawHtml, pattern: "(?i)<br\\s*/?>", with: "\n")
        rawHtml = StringUtils.replacingRegex(in: rawHtml, pattern: "(?i)</(p|div|li|h[1-6])>", with: "\n")
        rawHtml = StringUtils.replacingRegex(in: rawHtml, pattern: "<[^>]+>", with: "")
        let unescaped = (try? Entities.unescape(rawHtml)) ?? rawHtml
        return unescaped
            .components(separatedBy: .newlines)
            .map { $0.replacingOccurrences(of: "\u{00A0}", with: " ").trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    private func extractAjaxMeta(doc: Document, finalUrl: String) -> (String?, String) {
        let html = (try? doc.html()) ?? ""
        let sid = StringUtils.firstRegexMatch(in: html, pattern: "story_id['\"]?\\s*[:=]\\s*['\"]?(\\d+)")?[1]
        let slug = URL(string: finalUrl)?.path.trimmingCharacters(in: CharacterSet(charactersIn: "/")).components(separatedBy: "/").last ?? ""
        return (sid, slug)
    }

    private func extractMaxPage(_ doc: Document) -> Int {
        var maxP = 1
        if let links = try? doc.select(".pagination a, .paging a, a[onclick*='page']") {
            for a in links.array() {
                if let t = try? a.text(), let n = Int(t.trimmingCharacters(in: .whitespaces)) {
                    maxP = max(maxP, n)
                }
                if let href = try? a.attr("href"), let m = StringUtils.firstRegexMatch(in: href, pattern: "/(\\d+)/?$"), let n = Int(m[1]) {
                    maxP = max(maxP, n)
                }
            }
        }
        return maxP
    }

    private func extractNavLink(_ doc: Document, cls: String, baseUrl: String) -> String {
        let selectors = cls == "prev"
            ? ["a.reader__nav-btn--prev[href]", "a.prev-chap[href]", "a[rel=prev][href]"]
            : ["a.reader__nav-btn--next[href]", "a.next-chap[href]", "a[rel=next][href]"]
        for s in selectors {
            if let href = try? doc.selectFirst(s)?.attr("href").trimmingCharacters(in: .whitespaces), !href.isEmpty, href != "#" {
                return StringUtils.resolveUrl(href, baseUrl: baseUrl)
            }
        }
        return ""
    }

    private func isValidNovelUrl(_ href: String, baseUrl: String) -> Bool {
        let trimmed = href.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.hasPrefix("#"), !trimmed.lowercased().hasPrefix("javascript") else { return false }
        let full = StringUtils.resolveUrl(trimmed, baseUrl: baseUrl)
        guard let path = URL(string: full)?.path else { return false }
        let segs = path.split(separator: "/").map(String.init)
        guard segs.count == 1 else { return false }
        return !Self.nonNovelSlugs.contains(segs[0].lowercased())
    }

    private func extractImageUrl(_ img: Element?, baseUrl: String) -> String {
        guard let img = img else { return "" }
        for attr in ["data-src", "data-original", "src", "data-lazy-src"] {
            let v = ((try? img.attr(attr)) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if !v.isEmpty && !v.lowercased().hasPrefix("data:image") {
                return StringUtils.resolveUrl(v, baseUrl: baseUrl)
            }
        }
        return ""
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

    private func makeNovelId(_ url: String) -> String {
        let id = IdSanitizer.fromUrl(url, fallbackPrefix: "novel")
        return id.hasPrefix(Self.idPrefix) ? id : "\(Self.idPrefix)\(id)"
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
