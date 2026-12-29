import Foundation
import SwiftSoup

final class ZetTruyenSource: ComicSourceProvider {
    static let idPrefix = "zt-"
    static let chapPrefix = "ztc-"

    private let http = HTTPClient(timeout: 22)
    private let lock = NSLock()
    private var baseUrl = ComicSourceType.zetTruyen.defaultDomain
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
        let doc = try await fetchDocument("\(base)/", referer: "\(base)/")
        let effectiveBase = StringUtils.extractOrigin(doc.location()) ?? base
        let featured = Array(distinctById(extractFeatured(doc, baseUrl: effectiveBase)).prefix(12))
        let latest = distinctById(extractListing(doc, baseUrl: effectiveBase))
        let effFeatured = featured.isEmpty ? Array(latest.prefix(8)) : featured
        let effLatest = latest.isEmpty ? featured : latest
        if effFeatured.isEmpty && effLatest.isEmpty {
            throw NetworkError.message("Không phân tích được danh sách truyện từ \(base).")
        }
        let host = effectiveBase.replacingOccurrences(of: "https://", with: "").replacingOccurrences(of: "http://", with: "")
        return HomeFeed(featured: effFeatured, latest: effLatest, sourceHost: host)
    }

    func fetchLatestUpdates(page: Int) async throws -> [MangaSummary] {
        let base = getBaseUrl()
        let p = max(1, page)
        let urls = [p == 1 ? "\(base)/" : "\(base)/?page=\(p)", "\(base)/tim-kiem-nang-cao?sort=latest&page=\(p)"]
        for u in urls {
            if let doc = try? await fetchDocument(u, referer: "\(base)/") {
                let items = distinctById(extractListing(doc, baseUrl: StringUtils.extractOrigin(doc.location()) ?? base))
                if !items.isEmpty { return items }
            }
        }
        return []
    }

    func fetchRanking(period: RankingPeriod, page: Int) async throws -> [MangaSummary] {
        let base = getBaseUrl()
        let p = max(1, page)
        let urls: [String]
        switch period {
        case .day: urls = ["\(base)/tim-kiem-nang-cao?sort=latest&page=\(p)", "\(base)/?page=\(p)"]
        case .week: urls = ["\(base)/tim-kiem-nang-cao?sort=rating&status=\(StringUtils.urlEncode("Đang"))&page=\(p)", "\(base)/tim-kiem-nang-cao?sort=rating&page=\(p)"]
        case .month: urls = ["\(base)/tim-kiem-nang-cao?sort=rating&page=\(p)", "\(base)/tim-kiem-nang-cao?sort=bookmark&page=\(p)"]
        case .favorite: urls = ["\(base)/tim-kiem-nang-cao?sort=bookmark&page=\(p)", "\(base)/tim-kiem-nang-cao?sort=rating&page=\(p)"]
        }
        for u in urls {
            if let doc = try? await fetchDocument(u, referer: "\(base)/") {
                let items = distinctById(extractListing(doc, baseUrl: StringUtils.extractOrigin(doc.location()) ?? base))
                if !items.isEmpty { return items }
            }
        }
        return []
    }

    func fetchRandomManga(fallbackPool: [MangaSummary]) async throws -> MangaSummary {
        var candidates: [MangaSummary] = []
        if let batch = try? await fetchLatestUpdates(page: Int.random(in: 1...12)) {
            candidates = batch
        }
        if candidates.isEmpty { candidates = fallbackPool }
        if candidates.isEmpty {
            let home = try await fetchHomeFeed()
            candidates = home.latest + home.featured
        }
        let valid = distinctById(candidates.filter { !$0.url.isEmpty && !$0.title.isEmpty })
        guard !valid.isEmpty else { throw NetworkError.message("Không tìm thấy truyện ngẫu nhiên từ ZetTruyen.") }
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
        let safePage = max(1, page)
        let q = filter.query.trimmingCharacters(in: .whitespacesAndNewlines)
        if !q.isEmpty {
            return await searchByKeyword(q, page: safePage, base: base)
        }
        let slug = filter.effectiveIncludeGenres.first?.slug ?? ""
        let sortParam: String = filter.sortCode == "4" ? "rating" : (filter.sortCode == "6" ? "bookmark" : "latest")
        let statusParam: String = filter.statusCode == "0" ? "Đang" : (filter.statusCode == "2" ? "Hoàn thành" : "all")

        var queryParts: [String] = []
        if !slug.isEmpty { queryParts.append("genre=\(StringUtils.urlEncode(slug))") }
        if statusParam != "all" { queryParts.append("status=\(StringUtils.urlEncode(statusParam))") }
        queryParts.append("sort=\(sortParam)")
        queryParts.append("page=\(safePage)")

        let urls: [String] = !slug.isEmpty
            ? ["\(base)/the-loai/\(slug)?page=\(safePage)", "\(base)/tim-kiem-nang-cao?\(queryParts.joined(separator: "&"))"]
            : ["\(base)/tim-kiem-nang-cao?\(queryParts.joined(separator: "&"))"]
        for u in urls {
            if let doc = try? await fetchDocument(u, referer: "\(base)/") {
                let items = distinctById(extractListing(doc, baseUrl: StringUtils.extractOrigin(doc.location()) ?? base))
                if !items.isEmpty { return items }
            }
        }
        return []
    }

    private func searchByKeyword(_ query: String, page: Int, base: String) async -> [MangaSummary] {
        let enc = StringUtils.urlEncode(query)
        if let doc = try? await fetchDocument("\(base)/tim-kiem-nang-cao?name=\(enc)&page=\(page)", referer: "\(base)/") {
            let items = distinctById(extractListing(doc, baseUrl: StringUtils.extractOrigin(doc.location()) ?? base))
            if !items.isEmpty { return items }
        }
        if page > 1 { return [] }
        let quick = await fetchQuickSearch(query: query, base: base)
        if !quick.isEmpty { return quick }
        let unacc = StringUtils.stripVietnameseAccents(query)
        if !unacc.isEmpty && unacc.lowercased() != query.lowercased() {
            return await fetchQuickSearch(query: unacc, base: base)
        }
        return []
    }

    private func fetchQuickSearch(query: String, base: String) async -> [MangaSummary] {
        let enc = StringUtils.urlEncode(query)
        guard let resp = try? await http.get("\(base)/api/quick-search?q=\(enc)", referer: "\(base)/", headers: ["Accept": "application/json"]),
              (200...299).contains(resp.statusCode),
              let root = try? JSONSerialization.jsonObject(with: resp.data) as? [String: Any],
              (root["success"] as? Bool) == true,
              let arr = root["data"] as? [[String: Any]] else { return [] }

        return distinctById(arr.compactMap { obj in
            let title = (obj["name"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            var rawUrl = (obj["url"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if rawUrl.isEmpty, let slug = obj["slug"] as? String, !slug.isEmpty {
                rawUrl = "\(base)/truyen-tranh/\(slug)"
            }
            guard !title.isEmpty, !rawUrl.isEmpty else { return nil }
            let fullUrl = StringUtils.resolveUrl(rawUrl, baseUrl: base)
            let cover = StringUtils.resolveUrl(obj["thumbnail"] as? String ?? "", baseUrl: base)
            let latest = (obj["last_chapter"] as? [String: Any])?["chapter_name"] as? String ?? ""
            return MangaSummary(id: makeMangaId(fullUrl), title: title, url: fullUrl, coverUrl: cover, latestChapter: latest)
        })
    }

    func fetchMangaDetail(mangaUrl: String) async throws -> MangaDetail {
        let base = getBaseUrl()
        let resolvedUrl = StringUtils.resolveUrl(mangaUrl, baseUrl: base)
        let doc = try await fetchDocument(resolvedUrl, referer: "\(base)/")
        let finalUrl = doc.location().hasPrefix("http") ? doc.location() : resolvedUrl
        let effectiveBase = StringUtils.extractOrigin(finalUrl) ?? base
        let mangaId = makeMangaId(finalUrl)

        let script = parseComicDataScript(doc, finalUrl: finalUrl, base: effectiveBase)
        let title = nonEmpty(
            try? doc.selectFirst("h1.comic-title-content, h1")?.text(),
            script.name.isEmpty ? nil : script.name,
            (try? doc.selectFirst("meta[property=og:title]")?.attr("content"))?.components(separatedBy: " - ").first,
            fallback: "Không rõ tên truyện"
        )
        let coverEl = (try? doc.selectFirst("div.bg-card-section-color .thumb-cover img, img[src*='zetimage.com/thumb/'], .thumb-cover img"))
        let coverUrl = nonEmpty(
            extractImageUrl(coverEl, baseUrl: effectiveBase),
            StringUtils.resolveUrl((try? doc.selectFirst("meta[property=og:image]")?.attr("content")) ?? "", baseUrl: effectiveBase)
        )
        let desc = nonEmpty(
            try? doc.selectFirst("p.comic-content.desk, p.comic-content")?.text(),
            try? doc.selectFirst("meta[property=og:description]")?.attr("content"),
            fallback: "Chưa có mô tả cho bộ truyện này."
        )

        var seenGenre = Set<String>()
        let genres: [GenreOption] = ((try? doc.select("a[href*='/the-loai/']"))?.array() ?? []).compactMap { a in
            let name = ((try? a.text()) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let href = ((try? a.attr("href")) ?? "").trimmingCharacters(in: .whitespaces)
            guard !name.isEmpty, name.count <= 36, name.lowercased() != "thể loại", seenGenre.insert(name.lowercased()).inserted else { return nil }
            let slug = href.trimmingCharacters(in: CharacterSet(charactersIn: "/")).components(separatedBy: "/").last?.replacingOccurrences(of: ".html", with: "") ?? ""
            guard !slug.isEmpty && slug.lowercased() != "the-loai" else { return nil }
            return GenreOption(id: slug, name: name, slug: slug)
        }.prefix(14).map { $0 }

        var chapters = await fetchChaptersApi(script: script, mangaId: mangaId, referer: finalUrl, base: effectiveBase)
        if chapters.isEmpty {
            chapters = parseHtmlChapters(doc, slug: script.slug, mangaId: mangaId, base: effectiveBase)
        }

        return MangaDetail(
            id: mangaId, title: title, url: finalUrl, coverUrl: coverUrl,
            author: "Đang cập nhật", status: "Đang cập nhật", genres: genres,
            description: desc, chapters: chapters
        )
    }

    private struct ScriptData {
        let slug: String
        let name: String
        let apiUrl: String
        let template: String
    }

    private func parseComicDataScript(_ doc: Document, finalUrl: String, base: String) -> ScriptData {
        let fallbackSlug = finalUrl.components(separatedBy: "?").first?.trimmingCharacters(in: CharacterSet(charactersIn: "/")).components(separatedBy: "/").last ?? ""
        let scriptText = ((try? doc.select("script"))?.array().first { $0.data().contains("window.comicData") }?.data()) ?? ""
        func field(_ key: String) -> String {
            StringUtils.firstRegexMatch(in: scriptText, pattern: "\(key)\\s*:\\s*['\"]([^'\"]+)['\"]")?[1] ?? ""
        }
        let slug = field("slug").isEmpty ? fallbackSlug : field("slug")
        let api = field("apiUrl").isEmpty ? "\(base)/api/comics/\(slug)/chapters" : field("apiUrl")
        let tmpl = field("chapterRouteTemplate").isEmpty ? "\(base)/truyen-tranh/\(slug)/chuong-CHAPTER_NUM" : field("chapterRouteTemplate")
        return ScriptData(slug: slug, name: field("name"), apiUrl: StringUtils.resolveUrl(api, baseUrl: base), template: StringUtils.resolveUrl(tmpl, baseUrl: base))
    }

    private func fetchChaptersApi(script: ScriptData, mangaId: String, referer: String, base: String) async -> [ChapterItem] {
        guard !script.slug.isEmpty else { return [] }
        func pageURL(_ p: Int) -> String {
            let sep = script.apiUrl.contains("?") ? "&" : "?"
            return "\(script.apiUrl)\(sep)page=\(p)&per_page=100&order=desc"
        }
        guard let first = try? await http.get(pageURL(1), referer: referer, headers: ["Accept": "application/json"]),
              let json = try? JSONSerialization.jsonObject(with: first.data) as? [String: Any],
              (json["success"] as? Bool) == true,
              let data = json["data"] as? [String: Any] else { return [] }

        var all = parseChapterArray(data["chapters"] as? [[String: Any]] ?? [], script: script, mangaId: mangaId, base: base)
        let lastPage = min(40, max(1, (data["last_page"] as? Int) ?? 1))
        if lastPage > 1 {
            for p in 2...lastPage {
                if let resp = try? await http.get(pageURL(p), referer: referer, headers: ["Accept": "application/json"]),
                   let j = try? JSONSerialization.jsonObject(with: resp.data) as? [String: Any],
                   let d = j["data"] as? [String: Any] {
                    all.append(contentsOf: parseChapterArray(d["chapters"] as? [[String: Any]] ?? [], script: script, mangaId: mangaId, base: base))
                }
            }
        }
        var seen = Set<String>()
        return all.filter { seen.insert($0.id).inserted }
    }

    private func parseChapterArray(_ arr: [[String: Any]], script: ScriptData, mangaId: String, base: String) -> [ChapterItem] {
        arr.compactMap { obj in
            let numStr: String
            if let d = obj["chapter_num"] as? Double {
                numStr = d.truncatingRemainder(dividingBy: 1) == 0 ? String(Int(d)) : String(d)
            } else if let s = obj["chapter_num"] as? String {
                numStr = s.trimmingCharacters(in: .whitespaces)
            } else {
                numStr = ""
            }
            let chUrl: String
            if !numStr.isEmpty {
                chUrl = StringUtils.resolveUrl(script.template.replacingOccurrences(of: "CHAPTER_NUM", with: numStr), baseUrl: base)
            } else if let chapSlug = obj["chapter_slug"] as? String, !chapSlug.isEmpty {
                chUrl = "\(base)/truyen-tranh/\(script.slug)/\(chapSlug)"
            } else {
                return nil
            }
            let rawName = (obj["chapter_name"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let title = !numStr.isEmpty ? "Chương \(numStr)" : (rawName.isEmpty ? "Chương mới" : rawName)
            let updated = String((obj["updated_at"] as? String ?? "").prefix(10))
            return ChapterItem(
                id: Self.chapPrefix + IdSanitizer.fromUrl(chUrl, fallbackPrefix: "chap"),
                mangaId: mangaId,
                title: title,
                url: chUrl,
                updatedAt: updated,
                chapterNumber: Float(numStr) ?? StringUtils.extractChapterNumber(title)
            )
        }
    }

    private func parseHtmlChapters(_ doc: Document, slug: String, mangaId: String, base: String) -> [ChapterItem] {
        guard !slug.isEmpty, let links = try? doc.select("a[href]") else { return [] }
        let prefix = "/truyen-tranh/\(slug.lowercased())/"
        var seen = Set<String>()
        var list: [ChapterItem] = []
        for a in links.array() {
            let href = ((try? a.attr("href")) ?? "").trimmingCharacters(in: .whitespaces)
            let low = href.lowercased()
            guard low.contains(prefix), (low.contains("/chuong-") || low.contains("/chapter-")) else { continue }
            let chUrl = StringUtils.resolveUrl(href, baseUrl: base)
            let id = Self.chapPrefix + IdSanitizer.fromUrl(chUrl, fallbackPrefix: "chap")
            guard seen.insert(id).inserted else { continue }
            let title = nonEmpty(try? a.text(), fallback: "Chương mới")
            list.append(ChapterItem(id: id, mangaId: mangaId, title: title, url: chUrl, chapterNumber: StringUtils.extractChapterNumber(title)))
        }
        return list.sorted { $0.chapterNumber > $1.chapterNumber }
    }

    func fetchChapterPages(chapterUrl: String) async throws -> [ChapterPageSource] {
        let base = getBaseUrl()
        let resolvedUrl = StringUtils.resolveUrl(chapterUrl, baseUrl: base)
        let doc = try await fetchDocument(resolvedUrl, referer: "\(base)/")
        let finalUrl = doc.location().hasPrefix("http") ? doc.location() : resolvedUrl
        let effectiveBase = StringUtils.extractOrigin(finalUrl) ?? base
        let refererRoot = "\(effectiveBase)/"

        let selectors = [
            ".chapter-images-container div.center img",
            ".chapter-images-container img",
            "div.w-full.mx-auto.center img",
            "img[src*='zetimage.com']",
            "div.reading-content img",
            ".page-chapter img",
            ".chapter-content img",
            "#chapter-content img"
        ]
        var seen = Set<String>()
        for sel in selectors {
            if let imgs = try? doc.select(sel), !imgs.isEmpty() {
                var pages: [ChapterPageSource] = []
                for img in imgs.array() {
                    var cands: [String] = []
                    for attr in ["data-src", "data-original", "src", "data-lazy-src", "data-cdn"] {
                        let v = ((try? img.attr(attr)) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                        let low = v.lowercased()
                        if v.isEmpty || low.hasPrefix("data:image") || low.hasPrefix("javascript:") { continue }
                        let full = StringUtils.resolveUrl(v, baseUrl: effectiveBase)
                        if full.contains("logo") || full.contains("banner") || full.contains("icon") || full.contains("loading.gif") { continue }
                        if !cands.contains(full) { cands.append(full) }
                    }
                    if let first = cands.first, seen.insert(first).inserted {
                        pages.append(ChapterPageSource(urls: cands, referer: refererRoot, chapterUrl: finalUrl))
                    }
                }
                if !pages.isEmpty { return pages }
            }
        }
        throw NetworkError.message("Không tìm thấy hình ảnh trang truyện trên ZetTruyen.")
    }

    func testDomainConnection(domainUrl: String) async -> DomainTestResult {
        let normalized = StringUtils.normalizeBaseUrl(domainUrl)
        let start = StringUtils.nowMs()
        do {
            let doc = try await fetchDocument("\(normalized)/", referer: "\(normalized)/")
            let items = distinctById(extractListing(doc, baseUrl: normalized))
            let elapsed = StringUtils.nowMs() - start
            return DomainTestResult(
                success: !items.isEmpty,
                latencyMs: elapsed,
                parsedCount: items.count,
                message: items.isEmpty ? "Phản hồi (\(elapsed)ms) nhưng không đọc được danh sách truyện." : "Kết nối ZetTruyen thành công (\(elapsed)ms) — \(items.count) truyện."
            )
        } catch {
            let elapsed = StringUtils.nowMs() - start
            return DomainTestResult(success: false, latencyMs: elapsed, parsedCount: 0, message: "Lỗi kết nối: \(error.localizedDescription)")
        }
    }

    private func fetchDocument(_ url: String, referer: String) async throws -> Document {
        let resp = try await http.get(url, referer: referer)
        guard (200...299).contains(resp.statusCode) else {
            throw NetworkError.httpStatus(resp.statusCode, "HTTP \(resp.statusCode) từ ZetTruyen.")
        }
        return try SwiftSoup.parse(resp.text, resp.finalURL.isEmpty ? url : resp.finalURL)
    }

    private func extractFeatured(_ doc: Document, baseUrl: String) -> [MangaSummary] {
        parseCards(try? doc.select(".owl-carousel .thumb-cover, .owl-carousel .item"), baseUrl: baseUrl)
    }

    private func extractListing(_ doc: Document, baseUrl: String) -> [MangaSummary] {
        let cards = parseCards(try? doc.select(".grid .comic-card, .grid div:has(> a[href*='/truyen-tranh/']), .thumb-cover"), baseUrl: baseUrl)
        if !cards.isEmpty { return cards }
        guard let anchors = try? doc.select("a[href*='/truyen-tranh/']") else { return [] }
        var out: [MangaSummary] = []
        for a in anchors.array() {
            let href = ((try? a.attr("href")) ?? "").trimmingCharacters(in: .whitespaces)
            if href.contains("/chuong-") || href.contains("/chapter-") { continue }
            let fullUrl = StringUtils.resolveUrl(href, baseUrl: baseUrl)
            let img = try? a.selectFirst("img")
            let title = nonEmpty(try? a.attr("title"), try? img?.attr("alt"), try? a.text())
            let cover = extractImageUrl(img, baseUrl: baseUrl)
            guard title.count >= 2, !cover.isEmpty else { continue }
            out.append(MangaSummary(id: makeMangaId(fullUrl), title: title, url: fullUrl, coverUrl: cover))
        }
        return out
    }

    private func parseCards(_ elements: Elements?, baseUrl: String) -> [MangaSummary] {
        guard let elements = elements else { return [] }
        var out: [MangaSummary] = []
        for el in elements.array() {
            guard let a = try? el.selectFirst("a[href*='/truyen-tranh/']") else { continue }
            let href = ((try? a.attr("href")) ?? "").trimmingCharacters(in: .whitespaces)
            if href.contains("/chuong-") || href.contains("/chapter-") { continue }
            let fullUrl = StringUtils.resolveUrl(href, baseUrl: baseUrl)
            let img = try? el.selectFirst("img")
            let title = nonEmpty(try? el.selectFirst("h3, h2, .comic-name, .name")?.text(), try? a.attr("title"), try? img?.attr("alt"), try? a.text())
            let cover = extractImageUrl(img, baseUrl: baseUrl)
            guard title.count >= 2 else { continue }
            let latest = ((try? el.selectFirst("a[href*='/chuong-'], a[href*='/chapter-']")?.text()) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            out.append(MangaSummary(id: makeMangaId(fullUrl), title: title, url: fullUrl, coverUrl: cover, latestChapter: latest))
        }
        return out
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

    private func makeMangaId(_ url: String) -> String {
        let baseId = IdSanitizer.fromUrl(url, fallbackPrefix: "manga")
        return baseId.hasPrefix(Self.idPrefix) ? baseId : "\(Self.idPrefix)\(baseId)"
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
