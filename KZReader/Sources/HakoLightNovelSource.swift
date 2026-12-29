import Foundation
import SwiftSoup

final class HakoLightNovelSource: ComicSourceProvider {
    static let idPrefix = "hk-"
    static let chapPrefix = "hkc-"

    private static let deadHosts: Set<String> = ["ln.hako.re", "hako.re"]
    private static let hakoHosts: Set<String> = [
        "ln.hako.vn", "hako.vn", "ln.hako.re", "hako.re",
        "docln.net", "www.docln.net", "docln.sbs", "www.docln.sbs", "docln.in", "www.docln.in"
    ]
    private static let parkedMarkers = [
        "this domain is for sale", "domain is for sale", "buy this domain",
        "sedoparking", "afternic", "dan.com", "bodis.com", "parkingcrew",
        "hugedomains", "account suspended", "domain has expired"
    ]
    private static let authenticMarkers = [
        "cổng light novel", "đọc light novel", "thumb-item-flow", "series-name",
        "volume-list", "list-chapters", "chapter-content", "rd-basic_icon",
        "navbar-logo", "browse-section", "filters-wrapper", "docln", "ln.hako"
    ]

    private let dohResolver: DohDnsResolver
    private let http = HTTPClient(timeout: 20)
    private let lock = NSLock()
    private var currentBaseUrl = ComicSourceType.hakoLN.defaultDomain
    private var lastHealthyOrigin: String?
    private var recentRandomIds: [String] = []

    init(dohResolver: DohDnsResolver) {
        self.dohResolver = dohResolver
    }

    func getBaseUrl() -> String {
        lock.lock(); defer { lock.unlock() }
        return currentBaseUrl
    }

    func updateBaseUrl(_ url: String) {
        let sanitized = StringUtils.sanitizeHakoBaseUrl(url)
        lock.lock()
        if currentBaseUrl.lowercased() != sanitized.lowercased() {
            currentBaseUrl = sanitized
            lastHealthyOrigin = nil
        }
        lock.unlock()
    }

    private func effectiveOrigin() -> String {
        lock.lock()
        let h = lastHealthyOrigin
        let b = currentBaseUrl
        lock.unlock()
        if let h = h, !isDeadOrigin(h) { return h }
        return isDeadOrigin(b) ? HakoLightNovelCatalog.defaultDomain : b
    }

    func fetchHomeFeed() async throws -> HomeFeed {
        let homeDoc = try await fetchWithFailover(pathOrUrl: "/")
        let base = StringUtils.extractOrigin(homeDoc.location()) ?? effectiveOrigin()
        let featured = Array(distinctById(extractFeatured(homeDoc, baseUrl: base)).prefix(10))

        var latest: [MangaSummary] = []
        if let listDoc = try? await fetchWithFailover(pathOrUrl: "/danh-sach?sapxep=capnhat") {
            latest = extractListing(listDoc, baseUrl: StringUtils.extractOrigin(listDoc.location()) ?? base)
        }
        if latest.isEmpty { latest = extractListing(homeDoc, baseUrl: base) }

        let effLatest = distinctById(latest)
        let effFeatured = featured.isEmpty ? Array(effLatest.prefix(8)) : featured
        if effFeatured.isEmpty && effLatest.isEmpty {
            throw NetworkError.message("Không phân tích được danh sách Light Novel từ \(base). Hãy thử đổi tên miền dự phòng trong Cài đặt.")
        }
        let host = base.replacingOccurrences(of: "https://", with: "").replacingOccurrences(of: "http://", with: "")
        return HomeFeed(featured: effFeatured, latest: effLatest, sourceHost: host)
    }

    func fetchLatestUpdates(page: Int) async throws -> [MangaSummary] {
        let p = max(1, page)
        let path = p == 1 ? "/danh-sach?sapxep=capnhat" : "/danh-sach?sapxep=capnhat&page=\(p)"
        let doc = try await fetchWithFailover(pathOrUrl: path)
        return distinctById(extractListing(doc, baseUrl: StringUtils.extractOrigin(doc.location()) ?? effectiveOrigin()))
    }

    func fetchRanking(period: RankingPeriod, page: Int) async throws -> [MangaSummary] {
        let p = max(1, page)
        let sort: String
        switch period {
        case .day: sort = "topthang"
        case .week: sort = "truyenmoi"
        case .month: sort = "top"
        case .favorite: sort = "theodoi"
        }
        let path = p == 1 ? "/danh-sach?sapxep=\(sort)" : "/danh-sach?sapxep=\(sort)&page=\(p)"
        let doc = try await fetchWithFailover(pathOrUrl: path)
        return distinctById(extractListing(doc, baseUrl: StringUtils.extractOrigin(doc.location()) ?? effectiveOrigin()))
    }

    func fetchRandomManga(fallbackPool: [MangaSummary]) async throws -> MangaSummary {
        var candidates = (try? await fetchLatestUpdates(page: Int.random(in: 1...4))) ?? []
        if candidates.isEmpty { candidates = fallbackPool }
        if candidates.isEmpty {
            let home = try await fetchHomeFeed()
            candidates = home.latest + home.featured
        }
        let valid = distinctById(candidates.filter { !$0.url.isEmpty && !$0.title.isEmpty })
        guard !valid.isEmpty else { throw NetworkError.message("Không tìm thấy Light Novel ngẫu nhiên từ Hako.") }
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
        let p = max(1, page)
        let q = filter.query.trimmingCharacters(in: .whitespacesAndNewlines)
        if !q.isEmpty {
            let first = await searchByKeyword(q, page: p)
            if !first.isEmpty { return first }
            let unacc = StringUtils.stripVietnameseAccents(q)
            if !unacc.isEmpty && unacc.lowercased() != q.lowercased() {
                return await searchByKeyword(unacc, page: p)
            }
            return []
        }
        let sort: String = filter.sortCode == "0" ? "truyenmoi" : (filter.sortCode == "4" ? "top" : (filter.sortCode == "6" ? "theodoi" : "capnhat"))
        var parts = ["sapxep=\(sort)"]
        if filter.statusCode == "0" { parts.append("dangtienhanh=1") }
        else if filter.statusCode == "2" { parts.append("hoanthanh=1") }
        if p > 1 { parts.append("page=\(p)") }
        let genreSlug = filter.effectiveIncludeGenres.first?.slug.trimmingCharacters(in: CharacterSet(charactersIn: "/")) ?? ""
        let basePath = genreSlug.isEmpty ? "/danh-sach" : "/the-loai/\(genreSlug)"
        let doc = try await fetchWithFailover(pathOrUrl: "\(basePath)?\(parts.joined(separator: "&"))")
        return distinctById(extractListing(doc, baseUrl: StringUtils.extractOrigin(doc.location()) ?? effectiveOrigin()))
    }

    private func searchByKeyword(_ query: String, page: Int) async -> [MangaSummary] {
        let enc = StringUtils.urlEncode(query)
        let paths = page <= 1
            ? ["/tim-kiem?keywords=\(enc)", "/tim-kiem-nang-cao?title=\(enc)"]
            : ["/tim-kiem?keywords=\(enc)&page=\(page)", "/tim-kiem-nang-cao?title=\(enc)&page=\(page)"]
        for path in paths {
            if let doc = try? await fetchWithFailover(pathOrUrl: path) {
                let items = distinctById(extractListing(doc, baseUrl: StringUtils.extractOrigin(doc.location()) ?? effectiveOrigin()))
                if !items.isEmpty { return items }
            }
        }
        return []
    }

    func fetchMangaDetail(mangaUrl: String) async throws -> MangaDetail {
        let doc = try await fetchWithFailover(pathOrUrl: mangaUrl)
        let finalUrl = doc.location().hasPrefix("http") ? doc.location() : StringUtils.resolveUrl(StringUtils.extractPathAndQuery(mangaUrl), baseUrl: effectiveOrigin())
        let base = StringUtils.extractOrigin(finalUrl) ?? effectiveOrigin()
        let novelId = makeNovelId(finalUrl)

        let title = nonEmpty(
            try? doc.selectFirst("span.series-name a, .series-name a, .series-name, h1")?.text(),
            (try? doc.selectFirst("meta[property=og:title]")?.attr("content"))?.components(separatedBy: " - ").first,
            fallback: "Không rõ tên truyện"
        )
        var cover = ""
        for sel in [".series-cover .content[data-bg]", ".series-cover .img-in-ratio[data-bg]", ".series-cover .content", ".series-cover img"] {
            if let el = try? doc.selectFirst(sel) {
                let url = extractBgOrImg(el, baseUrl: base)
                if !url.isEmpty { cover = url; break }
            }
        }
        if cover.isEmpty {
            cover = StringUtils.resolveUrl((try? doc.selectFirst("meta[property=og:image]")?.attr("content")) ?? "", baseUrl: base)
        }

        var author = ""; var status = ""
        if let infoItems = try? doc.select(".series-information .info-item, .info-item") {
            for item in infoItems.array() {
                let lbl = ((try? item.selectFirst(".info-name")?.text()) ?? "").lowercased()
                let val = ((try? item.selectFirst(".info-value")?.text()) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                if lbl.contains("tác giả") && !val.isEmpty { author = val }
                if lbl.contains("tình trạng") && !val.isEmpty { status = val }
            }
        }

        var seenG = Set<String>()
        let genres: [GenreOption] = ((try? doc.select(".series-gernes a.series-gerne-item, .series-gernes a[href], a[href*='/the-loai/']"))?.array() ?? []).compactMap { a in
            let name = ((try? a.text()) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let href = ((try? a.attr("href")) ?? "").trimmingCharacters(in: .whitespaces)
            let path = (URL(string: StringUtils.resolveUrl(href, baseUrl: base))?.path ?? "").trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            guard path.hasPrefix("the-loai/"), !name.isEmpty, name.count <= 36 else { return nil }
            let slug = String(path.dropFirst("the-loai/".count)).components(separatedBy: "/").first ?? ""
            guard !slug.isEmpty, seenG.insert(slug.lowercased()).inserted else { return nil }
            return GenreOption(id: slug, name: name, slug: slug)
        }.prefix(14).map { $0 }

        let desc = nonEmpty(
            try? doc.selectFirst(".summary-content, .series-summary .summary-content")?.text(),
            try? doc.selectFirst("meta[property=og:description]")?.attr("content"),
            fallback: "Chưa có giới thiệu cho bộ Light Novel này."
        )

        let chronological = extractVolumeChapters(doc, novelId: novelId, baseUrl: base)
        var seenC = Set<String>()
        let standardized = chronological.reversed().filter { seenC.insert($0.id).inserted }

        return MangaDetail(
            id: novelId, title: title, url: finalUrl, coverUrl: cover,
            author: author.isEmpty ? "Đang cập nhật" : author,
            status: status.isEmpty ? "Đang tiến hành" : status,
            genres: genres, description: desc, chapters: standardized
        )
    }

    func fetchNovelChapterContent(chapterUrl: String) async throws -> NovelChapterContent {
        let doc = try await fetchWithFailover(pathOrUrl: chapterUrl)
        let finalUrl = doc.location().hasPrefix("http") ? doc.location() : StringUtils.resolveUrl(StringUtils.extractPathAndQuery(chapterUrl), baseUrl: effectiveOrigin())
        let base = StringUtils.extractOrigin(finalUrl) ?? effectiveOrigin()

        let title = nonEmpty(
            try? doc.selectFirst(".title-top h4.title-item, h4.title-item, h1.chapter-title, .chapter-title")?.text(),
            (try? doc.title())?.components(separatedBy: " - ").first,
            fallback: "Nội dung chương"
        )
        let prevUrl = extractNav(doc, isNext: false, baseUrl: base)
        let nextUrl = extractNav(doc, isNext: true, baseUrl: base)

        guard let container = findContentContainer(doc) else {
            throw NetworkError.message("Không trích xuất được nội dung chương từ Hako (chương có thể bị khóa mật khẩu hoặc ẩn).")
        }
        _ = try? container.select("script, style, noscript, iframe, ins, form, button, nav, header, footer, img[src*='chapter-banner'], .note-icon, .note-reg, .note-content, .note-tooltip, .ads, .ad, .advertisement, .comment, .comments, .chapter-nav, [style*='display:none'], [style*='display: none']").remove()

        let (blocks, paragraphs) = extractMixedBlocks(from: container, baseUrl: base)
        guard !blocks.isEmpty else {
            throw NetworkError.message("Nội dung chương đang trống trên Hako.")
        }
        return NovelChapterContent(chapterTitle: title, paragraphs: paragraphs, blocks: blocks, prevChapterUrl: prevUrl, nextChapterUrl: nextUrl)
    }

    func testDomainConnection(domainUrl: String) async -> DomainTestResult {
        let normalized = StringUtils.normalizeBaseUrl(domainUrl)
        let start = StringUtils.nowMs()
        if isDeadOrigin(normalized) {
            return DomainTestResult(success: false, latencyMs: 0, parsedCount: 0, message: "Tên miền \(normalized) đã ngừng hoạt động. Hãy chọn ln.hako.vn, docln.net hoặc docln.sbs.")
        }
        do {
            let doc = try await fetchSingle(url: "\(normalized)/danh-sach?sapxep=capnhat", referer: "\(normalized)/")
            let items = distinctById(extractListing(doc, baseUrl: normalized))
            let elapsed = StringUtils.nowMs() - start
            return DomainTestResult(
                success: !items.isEmpty, latencyMs: elapsed, parsedCount: items.count,
                message: items.isEmpty ? "Tên miền phản hồi nhưng chưa đọc được danh sách truyện." : "Kết nối Hako thành công (\(elapsed)ms) — \(items.count) Light Novel."
            )
        } catch {
            let elapsed = StringUtils.nowMs() - start
            return DomainTestResult(success: false, latencyMs: elapsed, parsedCount: 0, message: "Lỗi kết nối: \(error.localizedDescription)")
        }
    }

    // MARK: - Failover
    private func fetchWithFailover(pathOrUrl: String) async throws -> Document {
        let pathAndQuery = StringUtils.extractPathAndQuery(pathOrUrl)
        var origins: [String] = []
        func add(_ raw: String?) {
            guard let s = raw?.trimmingCharacters(in: CharacterSet(charactersIn: "/")), s.hasPrefix("http"), !isDeadOrigin(s) else { return }
            if !origins.contains(s) { origins.append(s) }
        }
        add(lastHealthyOrigin)
        add(getBaseUrl())
        if pathOrUrl.hasPrefix("http") { add(StringUtils.extractOrigin(pathOrUrl)) }
        HakoLightNovelCatalog.mirrorDomains.forEach { add($0) }

        var lastErr: Error?
        for origin in origins {
            let target = "\(origin)\(pathAndQuery)"
            do {
                let doc = try await fetchSingle(url: target, referer: "\(origin)/")
                let resolvedOrigin = StringUtils.extractOrigin(doc.location()) ?? origin
                if isDeadOrigin(resolvedOrigin) { throw NetworkError.message("Tên miền đã hết hạn.") }
                lock.lock(); lastHealthyOrigin = resolvedOrigin; lock.unlock()
                return doc
            } catch {
                lastErr = error
            }
        }
        throw lastErr ?? NetworkError.message("Không thể kết nối Hako Light Novel qua các tên miền dự phòng.")
    }

    private func fetchSingle(url: String, referer: String) async throws -> Document {
        let resp = try await http.get(url, referer: referer)
        guard (200...299).contains(resp.statusCode) else {
            throw NetworkError.httpStatus(resp.statusCode, "HTTP \(resp.statusCode) từ Hako.")
        }
        let body = resp.text
        let lower = body.lowercased()
        if body.count < 250 { throw NetworkError.message("Phản hồi quá ngắn.") }
        if Self.parkedMarkers.contains(where: { lower.contains($0) }) && !lower.contains("thumb-item-flow") && !lower.contains("series-name") {
            throw NetworkError.message("Tên miền đã bị rao bán.")
        }
        if !Self.authenticMarkers.contains(where: { lower.contains($0) }) {
            throw NetworkError.message("Nội dung trả về không phải trang Hako hợp lệ.")
        }
        return try SwiftSoup.parse(body, resp.finalURL.isEmpty ? url : resp.finalURL)
    }

    private func isDeadOrigin(_ url: String) -> Bool {
        guard let host = URL(string: url)?.host?.lowercased() else { return false }
        return Self.deadHosts.contains(host)
    }

    // MARK: - Parsers
    private func extractFeatured(_ doc: Document, baseUrl: String) -> [MangaSummary] {
        parseItems(try? doc.select("main .thumb-item-flow, .top-slider .thumb-item-flow, .popular-thumb-item"), baseUrl: baseUrl)
    }

    private func extractListing(_ doc: Document, baseUrl: String) -> [MangaSummary] {
        parseItems(try? doc.select(".thumb-item-flow, .popular-thumb-item, .list-truyen .item"), baseUrl: baseUrl)
    }

    private func parseItems(_ elements: Elements?, baseUrl: String) -> [MangaSummary] {
        guard let elements = elements else { return [] }
        var out: [MangaSummary] = []
        for el in elements.array() {
            guard let a = (try? el.selectFirst(".series-title a[href], .series-name a[href], a[href*='/truyen/'], a[href*='/sang-tac/'], a[href*='/ai-dich/']")) else { continue }
            let href = ((try? a.attr("href")) ?? "").trimmingCharacters(in: .whitespaces)
            guard !href.isEmpty, !href.hasPrefix("#") else { continue }
            let full = StringUtils.resolveUrl(href, baseUrl: baseUrl)
            let title = nonEmpty(try? a.attr("title"), try? a.text())
            guard title.count >= 2 else { continue }
            var cover = ""
            if let imgEl = try? el.selectFirst(".img-in-ratio[data-bg], .content[data-bg], img, .img-in-ratio") {
                cover = extractBgOrImg(imgEl, baseUrl: baseUrl)
            }
            let latest = ((try? el.selectFirst(".chapter-title a, .chapter-title")?.text()) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            out.append(MangaSummary(id: makeNovelId(full), title: title, url: full, coverUrl: cover, latestChapter: latest))
        }
        return out
    }

    private func extractVolumeChapters(_ doc: Document, novelId: String, baseUrl: String) -> [ChapterItem] {
        var chapters: [ChapterItem] = []
        let sections = (try? doc.select("section.volume-list"))?.array() ?? []
        if !sections.isEmpty {
            for (volIdx, section) in sections.enumerated() {
                let volTitle = ((try? section.selectFirst(".sect-title, header .sect-title")?.text()) ?? "Tập \(volIdx + 1)").trimmingCharacters(in: .whitespacesAndNewlines)
                let volCover = (try? section.selectFirst(".volume-cover .content, .volume-cover img")).map { extractBgOrImg($0, baseUrl: baseUrl) } ?? ""
                if let links = try? section.select("ul.list-chapters li .chapter-name a[href], ul.list-chapters li a[href]") {
                    for a in links.array() {
                        let href = ((try? a.attr("href")) ?? "").trimmingCharacters(in: .whitespaces)
                        guard !href.isEmpty, !href.hasPrefix("#") else { continue }
                        let chUrl = StringUtils.resolveUrl(href, baseUrl: baseUrl)
                        let chTitle = nonEmpty(try? a.text(), fallback: "Chương mới")
                        chapters.append(ChapterItem(
                            id: Self.chapPrefix + IdSanitizer.fromUrl(chUrl, fallbackPrefix: "chap"),
                            mangaId: novelId,
                            title: chTitle,
                            url: chUrl,
                            chapterNumber: StringUtils.extractChapterNumber(chTitle),
                            volumeTitle: volTitle,
                            volumeCoverUrl: volCover,
                            volumeIndex: volIdx
                        ))
                    }
                }
            }
        }
        return chapters
    }

    private func findContentContainer(_ doc: Document) -> Element? {
        for sel in ["#chapter-content", ".chapter-content", "#chapter-c", ".long-text"] {
            if let el = try? doc.selectFirst(sel) {
                let textLen = (try? el.text().count) ?? 0
                let imgCount = (try? el.select("img").size()) ?? 0
                if textLen >= 40 || imgCount > 0 { return el }
            }
        }
        return nil
    }

    private func extractMixedBlocks(from container: Element, baseUrl: String) -> ([NovelContentBlock], [String]) {
        var blocks: [NovelContentBlock] = []
        var paragraphs: [String] = []

        func walk(_ node: Node) {
            if let el = node as? Element {
                let tag = el.tagName().lowercased()
                if tag == "img" {
                    let imgUrl = extractBgOrImg(el, baseUrl: baseUrl)
                    if !imgUrl.isEmpty && !imgUrl.contains("chapter-banner") {
                        let alt = ((try? el.attr("alt")) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                        blocks.append(.illustration(imageUrl: imgUrl, localFilePath: "", caption: alt))
                    }
                    return
                }
                if tag == "p" || tag == "div" || tag == "h1" || tag == "h2" || tag == "h3" || tag == "h4" || tag == "blockquote" {
                    let hasChildImg = ((try? el.select("img").size()) ?? 0) > 0
                    if hasChildImg {
                        for child in el.getChildNodes() { walk(child) }
                    } else {
                        let txt = ((try? el.text()) ?? "").replacingOccurrences(of: "\u{00A0}", with: " ").trimmingCharacters(in: .whitespacesAndNewlines)
                        if !txt.isEmpty {
                            blocks.append(.textParagraph(paragraphIndex: paragraphs.count, text: txt))
                            paragraphs.append(txt)
                        }
                    }
                    return
                }
                for child in el.getChildNodes() { walk(child) }
            } else if let tn = node as? TextNode {
                let txt = tn.text().replacingOccurrences(of: "\u{00A0}", with: " ").trimmingCharacters(in: .whitespacesAndNewlines)
                if txt.count > 1 {
                    blocks.append(.textParagraph(paragraphIndex: paragraphs.count, text: txt))
                    paragraphs.append(txt)
                }
            }
        }

        walk(container)
        return (blocks, paragraphs)
    }

    private func extractBgOrImg(_ el: Element, baseUrl: String) -> String {
        for attr in ["data-bg", "data-original", "data-src", "src"] {
            let v = ((try? el.attr(attr)) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if !v.isEmpty && !v.lowercased().hasPrefix("data:image") {
                return StringUtils.resolveUrl(v, baseUrl: baseUrl)
            }
        }
        if let style = try? el.attr("style"),
           let m = StringUtils.firstRegexMatch(in: style, pattern: "(?i)url\\(\\s*['\"]?([^'\")]+)['\"]?\\s*\\)") {
            return StringUtils.resolveUrl(m[1], baseUrl: baseUrl)
        }
        return ""
    }

    private func extractNav(_ doc: Document, isNext: Bool, baseUrl: String) -> String {
        let sel = isNext ? "a.rd-next[href], .rd-side_icon a.next[href], a[rel=next][href]" : "a.rd-pre[href], .rd-side_icon a.prev[href], a[rel=prev][href]"
        guard let href = try? doc.selectFirst(sel)?.attr("href").trimmingCharacters(in: .whitespaces), !href.isEmpty, href != "#" else { return "" }
        return StringUtils.resolveUrl(href, baseUrl: baseUrl)
    }

    private func makeNovelId(_ url: String) -> String {
        let id = IdSanitizer.fromUrl(url, fallbackPrefix: "hako")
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
