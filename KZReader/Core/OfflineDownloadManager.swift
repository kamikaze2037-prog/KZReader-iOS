import Foundation
import Combine

@MainActor
final class OfflineDownloadManager: ObservableObject {
    @Published private(set) var activeDownloads: [String: Double] = [:] // chapterId -> 0..1
    @Published private(set) var lastMessage: String?

    private let baseDir: URL
    private let library: LocalLibraryStore
    private let sourceRouter: MangaSourceRouter

    init(library: LocalLibraryStore, sourceRouter: MangaSourceRouter) {
        self.library = library
        self.sourceRouter = sourceRouter
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        self.baseDir = docs.appendingPathComponent("OfflineChapters", isDirectory: true)
        try? FileManager.default.createDirectory(at: baseDir, withIntermediateDirectories: true)
    }

    func chapterDirectory(mangaId: String, chapterId: String) -> URL {
        baseDir
            .appendingPathComponent(IdSanitizer.sanitizeId(mangaId), isDirectory: true)
            .appendingPathComponent(IdSanitizer.sanitizeId(chapterId), isDirectory: true)
    }

    func loadOfflineComicPages(mangaId: String, chapterId: String) -> [ChapterPageSource]? {
        let dir = chapterDirectory(mangaId: mangaId, chapterId: chapterId)
        let manifestURL = dir.appendingPathComponent("pages.json")
        guard let data = try? Data(contentsOf: manifestURL),
              let paths = try? JSONDecoder().decode([String].self, from: data),
              !paths.isEmpty else {
            return nil
        }
        let valid = paths.compactMap { rel -> ChapterPageSource? in
            let full = dir.appendingPathComponent(rel).path
            guard FileManager.default.fileExists(atPath: full) else { return nil }
            return ChapterPageSource(urls: [full], referer: "", chapterUrl: "")
        }
        return valid.isEmpty ? nil : valid
    }

    func loadOfflineNovelContent(mangaId: String, chapterId: String) -> NovelChapterContent? {
        let dir = chapterDirectory(mangaId: mangaId, chapterId: chapterId)
        let file = dir.appendingPathComponent("content.json")
        guard let data = try? Data(contentsOf: file) else { return nil }
        return try? JSONDecoder().decode(NovelChapterContent.self, from: data)
    }

    func downloadChapters(detail: MangaDetail, chapters: [ChapterItem], sourceType: ComicSourceType) async {
        library.cacheDetail(detail)
        for chapter in chapters {
            if sourceType.isNovel {
                await downloadNovelChapter(detail: detail, chapter: chapter, sourceType: sourceType)
            } else {
                await downloadComicChapter(detail: detail, chapter: chapter, sourceType: sourceType)
            }
        }
        lastMessage = "Đã tải xong \(chapters.count) chương"
    }

    func downloadComicChapter(detail: MangaDetail, chapter: ChapterItem, sourceType: ComicSourceType) async {
        let key = chapter.id
        activeDownloads[key] = 0.05
        defer { activeDownloads.removeValue(forKey: key) }

        do {
            let pages = try await sourceRouter.fetchChapterPages(chapterUrl: chapter.url, sourceType: sourceType)
            guard !pages.isEmpty else { return }

            let dir = chapterDirectory(mangaId: detail.id, chapterId: chapter.id)
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

            var relativeFiles: [String] = []
            var totalBytes: Int64 = 0

            for (idx, page) in pages.enumerated() {
                var savedData: Data?
                for candidate in page.urls {
                    if let d = await ImageLoader.shared.fetchBytes(urlString: candidate, referer: page.referer) {
                        savedData = d
                        break
                    }
                }
                if let data = savedData {
                    let filename = String(format: "page_%04d.jpg", idx)
                    let fileURL = dir.appendingPathComponent(filename)
                    try data.write(to: fileURL, options: .atomic)
                    relativeFiles.append(filename)
                    totalBytes += Int64(data.count)
                }
                activeDownloads[key] = Double(idx + 1) / Double(pages.count)
            }

            guard !relativeFiles.isEmpty else { return }
            let manifestData = try JSONEncoder().encode(relativeFiles)
            try manifestData.write(to: dir.appendingPathComponent("pages.json"), options: .atomic)

            let entry = DownloadedChapterEntry(
                chapterId: chapter.id,
                mangaId: detail.id,
                mangaTitle: detail.title,
                mangaUrl: detail.url,
                mangaCoverUrl: detail.coverUrl,
                chapterTitle: chapter.title,
                chapterUrl: chapter.url,
                contentMode: .comic,
                sourceType: sourceType,
                pageCount: relativeFiles.count,
                sizeBytes: totalBytes,
                downloadedAt: StringUtils.nowMs()
            )
            library.recordDownload(entry)
        } catch {
            lastMessage = "Lỗi tải \(chapter.title): \(error.localizedDescription)"
        }
    }

    func downloadNovelChapter(detail: MangaDetail, chapter: ChapterItem, sourceType: ComicSourceType) async {
        let key = chapter.id
        activeDownloads[key] = 0.1
        defer { activeDownloads.removeValue(forKey: key) }

        do {
            let content = try await sourceRouter.fetchNovelChapterContent(chapterUrl: chapter.url, sourceType: sourceType)
            let dir = chapterDirectory(mangaId: detail.id, chapterId: chapter.id)
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

            var updatedBlocks: [NovelContentBlock] = []
            var totalBytes: Int64 = 0
            var imgIdx = 0

            for block in content.blocks {
                switch block {
                case .textParagraph:
                    updatedBlocks.append(block)
                case .illustration(let imgUrl, _, let caption):
                    let referer = StringUtils.extractOrigin(chapter.url).map { "\($0)/" }
                    if let data = await ImageLoader.shared.fetchBytes(urlString: imgUrl, referer: referer) {
                        let fname = String(format: "illus_%03d.jpg", imgIdx)
                        imgIdx += 1
                        let full = dir.appendingPathComponent(fname)
                        try? data.write(to: full, options: .atomic)
                        totalBytes += Int64(data.count)
                        updatedBlocks.append(.illustration(imageUrl: imgUrl, localFilePath: full.path, caption: caption))
                    } else {
                        updatedBlocks.append(block)
                    }
                }
            }

            let saved = NovelChapterContent(
                chapterTitle: content.chapterTitle,
                paragraphs: content.paragraphs,
                blocks: updatedBlocks,
                prevChapterUrl: content.prevChapterUrl,
                nextChapterUrl: content.nextChapterUrl
            )
            let jsonData = try JSONEncoder().encode(saved)
            try jsonData.write(to: dir.appendingPathComponent("content.json"), options: .atomic)
            totalBytes += Int64(jsonData.count)

            let entry = DownloadedChapterEntry(
                chapterId: chapter.id,
                mangaId: detail.id,
                mangaTitle: detail.title,
                mangaUrl: detail.url,
                mangaCoverUrl: detail.coverUrl,
                chapterTitle: chapter.title,
                chapterUrl: chapter.url,
                contentMode: .novel,
                sourceType: sourceType,
                pageCount: content.paragraphs.count,
                sizeBytes: totalBytes,
                downloadedAt: StringUtils.nowMs()
            )
            library.recordDownload(entry)
            activeDownloads[key] = 1.0
        } catch {
            lastMessage = "Lỗi tải \(chapter.title): \(error.localizedDescription)"
        }
    }

    func deleteChapter(mangaId: String, chapterId: String) {
        let dir = chapterDirectory(mangaId: mangaId, chapterId: chapterId)
        try? FileManager.default.removeItem(at: dir)
        library.removeDownload(mangaId: mangaId, chapterId: chapterId)
    }

    func totalDownloadsSizeBytes() -> Int64 {
        let fm = FileManager.default
        guard let enumerator = fm.enumerator(at: baseDir, includingPropertiesForKeys: [.fileSizeKey]) else { return 0 }
        var total: Int64 = 0
        for case let fileURL as URL in enumerator {
            if let size = (try? fileURL.resourceValues(forKeys: [.fileSizeKey]))?.fileSize {
                total += Int64(size)
            }
        }
        return total
    }

    func clearAllDownloads() {
        let fm = FileManager.default
        try? fm.removeItem(at: baseDir)
        try? fm.createDirectory(at: baseDir, withIntermediateDirectories: true)
        library.clearAllDownloadRecords()
    }
}
