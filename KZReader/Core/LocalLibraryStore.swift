import Foundation
import Combine

private struct PersistedLibraryBlob: Codable {
    var following: [FollowedMangaEntry] = []
    var history: [ReadingHistoryEntry] = []
    var downloads: [DownloadedChapterEntry] = []
    var favoriteTracks: [LocalAudioTrack] = []
    var localMusicTracks: [LocalAudioTrack] = []
    var onlineMusicQueue: [LocalAudioTrack] = []
    var cachedMangaDetails: [String: MangaDetail] = [:]
}

final class LocalLibraryStore: ObservableObject {
    @Published private(set) var following: [FollowedMangaEntry] = []
    @Published private(set) var history: [ReadingHistoryEntry] = []
    @Published private(set) var downloads: [DownloadedChapterEntry] = []
    @Published private(set) var favoriteTracks: [LocalAudioTrack] = []
    @Published private(set) var localMusicTracks: [LocalAudioTrack] = []
    @Published private(set) var onlineMusicQueue: [LocalAudioTrack] = []

    private var cachedMangaDetails: [String: MangaDetail] = [:]
    private let fileURL: URL
    private let ioQueue = DispatchQueue(label: "com.kzreader.library.io", qos: .utility)

    init() {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let dir = docs.appendingPathComponent("KZReaderData", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        self.fileURL = dir.appendingPathComponent("library_v1.json")
        load()
    }

    private func load() {
        guard let data = try? Data(contentsOf: fileURL),
              let blob = try? JSONDecoder().decode(PersistedLibraryBlob.self, from: data) else {
            return
        }
        following = blob.following.sorted { $0.followedAt > $1.followedAt }
        history = blob.history.sorted { $0.updatedAt > $1.updatedAt }
        downloads = blob.downloads.sorted { $0.downloadedAt > $1.downloadedAt }
        favoriteTracks = blob.favoriteTracks
        localMusicTracks = blob.localMusicTracks
        onlineMusicQueue = blob.onlineMusicQueue
        cachedMangaDetails = blob.cachedMangaDetails
    }

    private func persist() {
        let blob = PersistedLibraryBlob(
            following: following,
            history: history,
            downloads: downloads,
            favoriteTracks: favoriteTracks,
            localMusicTracks: localMusicTracks,
            onlineMusicQueue: onlineMusicQueue,
            cachedMangaDetails: cachedMangaDetails
        )
        let url = fileURL
        ioQueue.async {
            if let data = try? JSONEncoder().encode(blob) {
                try? data.write(to: url, options: .atomic)
            }
        }
    }

    // MARK: - Detail cache (enables instant offline open + navigation)
    func cacheDetail(_ detail: MangaDetail) {
        cachedMangaDetails[detail.id] = detail
        // Cap cache size to keep memory/disk tidy on iPhone 7
        if cachedMangaDetails.count > 120 {
            let activeIds = Set(following.map { $0.mangaId }).union(history.prefix(30).map { $0.mangaId })
            for key in cachedMangaDetails.keys where !activeIds.contains(key) {
                cachedMangaDetails.removeValue(forKey: key)
                if cachedMangaDetails.count <= 90 { break }
            }
        }
        persist()
    }

    func cachedDetail(for mangaId: String) -> MangaDetail? {
        cachedMangaDetails[mangaId]
    }

    func findSummary(mangaId: String) -> (url: String, title: String, coverUrl: String, sourceType: ComicSourceType)? {
        if let d = cachedMangaDetails[mangaId] {
            return (d.url, d.title, d.coverUrl, ComicSourceType.detectFromIdOrUrl(id: d.id, url: d.url))
        }
        if let f = following.first(where: { $0.mangaId == mangaId }) {
            return (f.url, f.title, f.coverUrl, f.sourceType)
        }
        if let h = history.first(where: { $0.mangaId == mangaId }) {
            return (h.url, h.title, h.coverUrl, h.sourceType)
        }
        if let dl = downloads.first(where: { $0.mangaId == mangaId }) {
            return (dl.mangaUrl, dl.mangaTitle, dl.mangaCoverUrl, dl.sourceType)
        }
        return nil
    }

    // MARK: - Following
    func isFollowed(_ mangaId: String) -> Bool {
        following.contains { $0.mangaId == mangaId }
    }

    func toggleFollow(detail: MangaDetail, sourceType: ComicSourceType) {
        if let idx = following.firstIndex(where: { $0.mangaId == detail.id }) {
            following.remove(at: idx)
        } else {
            let entry = FollowedMangaEntry(
                mangaId: detail.id,
                title: detail.title,
                url: detail.url,
                coverUrl: detail.coverUrl,
                latestChapter: detail.chapters.first?.title ?? "",
                author: detail.author,
                status: detail.status,
                contentMode: sourceType.contentMode,
                sourceType: sourceType,
                followedAt: StringUtils.nowMs()
            )
            following.insert(entry, at: 0)
        }
        cacheDetail(detail)
        persist()
    }

    func removeFollowed(_ mangaId: String) {
        following.removeAll { $0.mangaId == mangaId }
        persist()
    }

    // MARK: - History
    func historyEntry(for mangaId: String) -> ReadingHistoryEntry? {
        history.first { $0.mangaId == mangaId }
    }

    func saveComicProgress(
        mangaId: String,
        title: String,
        url: String,
        coverUrl: String,
        chapter: ChapterItem,
        pageIndex: Int,
        totalPages: Int,
        sourceType: ComicSourceType
    ) {
        let existing = history.first { $0.mangaId == mangaId }
        let entry = ReadingHistoryEntry(
            mangaId: mangaId,
            title: title,
            url: url,
            coverUrl: coverUrl,
            lastChapterId: chapter.id,
            lastChapterTitle: chapter.title,
            lastChapterUrl: chapter.url,
            lastPageIndex: max(0, pageIndex),
            totalPages: max(0, totalPages),
            lastParagraphIndex: existing?.lastParagraphIndex ?? 0,
            totalParagraphs: existing?.totalParagraphs ?? 0,
            contentMode: .comic,
            sourceType: sourceType,
            updatedAt: StringUtils.nowMs()
        )
        history.removeAll { $0.mangaId == mangaId }
        history.insert(entry, at: 0)
        if history.count > 200 { history = Array(history.prefix(200)) }
        persist()
    }

    func saveNovelProgress(
        mangaId: String,
        title: String,
        url: String,
        coverUrl: String,
        chapter: ChapterItem,
        paragraphIndex: Int,
        totalParagraphs: Int,
        sourceType: ComicSourceType
    ) {
        let existing = history.first { $0.mangaId == mangaId }
        let entry = ReadingHistoryEntry(
            mangaId: mangaId,
            title: title,
            url: url,
            coverUrl: coverUrl,
            lastChapterId: chapter.id,
            lastChapterTitle: chapter.title,
            lastChapterUrl: chapter.url,
            lastPageIndex: existing?.lastPageIndex ?? 0,
            totalPages: existing?.totalPages ?? 0,
            lastParagraphIndex: max(0, paragraphIndex),
            totalParagraphs: max(0, totalParagraphs),
            contentMode: .novel,
            sourceType: sourceType,
            updatedAt: StringUtils.nowMs()
        )
        history.removeAll { $0.mangaId == mangaId }
        history.insert(entry, at: 0)
        if history.count > 200 { history = Array(history.prefix(200)) }
        persist()
    }

    func removeHistory(_ mangaId: String) {
        history.removeAll { $0.mangaId == mangaId }
        persist()
    }

    // MARK: - Downloads metadata
    func isChapterDownloaded(mangaId: String, chapterId: String) -> Bool {
        downloads.contains { $0.mangaId == mangaId && $0.chapterId == chapterId }
    }

    func downloadedChapterIds(for mangaId: String) -> Set<String> {
        Set(downloads.filter { $0.mangaId == mangaId }.map { $0.chapterId })
    }

    func recordDownload(_ entry: DownloadedChapterEntry) {
        downloads.removeAll { $0.mangaId == entry.mangaId && $0.chapterId == entry.chapterId }
        downloads.insert(entry, at: 0)
        persist()
    }

    func removeDownload(mangaId: String, chapterId: String) {
        downloads.removeAll { $0.mangaId == mangaId && $0.chapterId == chapterId }
        persist()
    }

    func clearAllDownloadRecords() {
        downloads.removeAll()
        persist()
    }

    // MARK: - Music Favorites & Queues
    func isFavoriteTrack(_ track: LocalAudioTrack) -> Bool {
        favoriteTracks.contains { $0.uri == track.uri }
    }

    func toggleFavoriteTrack(_ track: LocalAudioTrack) {
        if let idx = favoriteTracks.firstIndex(where: { $0.uri == track.uri }) {
            favoriteTracks.remove(at: idx)
        } else {
            favoriteTracks.insert(track, at: 0)
        }
        persist()
    }

    func saveLocalMusicTracks(_ tracks: [LocalAudioTrack]) {
        localMusicTracks = tracks
        persist()
    }

    func saveOnlineMusicQueue(_ tracks: [LocalAudioTrack]) {
        onlineMusicQueue = Array(tracks.prefix(120))
        persist()
    }
}
