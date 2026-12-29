import SwiftUI

struct DetailScreen: View {
    let summary: MangaSummary
    let sourceType: ComicSourceType

    @EnvironmentObject private var container: AppContainer
    @EnvironmentObject private var library: LocalLibraryStore
    @EnvironmentObject private var downloads: OfflineDownloadManager
    @EnvironmentObject private var preferences: PreferencesStore
    @Environment(\.kzTheme) private var theme

    @State private var detail: MangaDetail?
    @State private var isLoading = true
    @State private var errorMessage: String?
    @State private var expandSynopsis = false
    @State private var chapterQuery = ""
    @State private var selectDownloadMode = false
    @State private var selectedDownloadIds = Set<String>()
    private struct ReaderLaunchRequest: Identifiable {
        let id = UUID()
        let detail: MangaDetail
        let chapter: ChapterItem
        let sourceType: ComicSourceType
        let resume: Bool
    }

    @State private var readerLaunch: ReaderLaunchRequest?

    private var effectiveSource: ComicSourceType {
        ComicSourceType.detectFromIdOrUrl(id: summary.id, url: summary.url, fallback: sourceType)
    }

    private var historyEntry: ReadingHistoryEntry? {
        library.historyEntry(for: summary.id)
    }

    private var downloadedIds: Set<String> {
        library.downloadedChapterIds(for: summary.id)
    }

    private var displayedChapters: [ChapterItem] {
        guard let chs = detail?.chapters else { return [] }
        let q = chapterQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if q.isEmpty { return chs }
        return chs.filter { $0.title.lowercased().contains(q) || $0.volumeTitle.lowercased().contains(q) }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                // Header card
                HStack(alignment: .top, spacing: 14) {
                    RemoteImageView(url: detail?.coverUrl ?? summary.coverUrl, maxPixelSize: 500, contentMode: .fill)
                        .frame(width: 112, height: 158)
                        .cornerRadius(12)
                        .clipped()
                        .shadow(color: Color.black.opacity(0.18), radius: 6, x: 0, y: 3)

                    VStack(alignment: .leading, spacing: 6) {
                        Text(detail?.title ?? summary.title)
                            .font(.system(size: 18, weight: .bold))
                            .foregroundColor(theme.onSurface)
                            .lineLimit(3)

                        if let author = detail?.author, !author.isEmpty {
                            Label(author, systemImage: "person.fill")
                                .font(.system(size: 12))
                                .foregroundColor(theme.onSurfaceVariant)
                                .lineLimit(1)
                        }
                        if let status = detail?.status, !status.isEmpty {
                            Label(status, systemImage: "clock.fill")
                                .font(.system(size: 12))
                                .foregroundColor(theme.primary)
                        }
                        Text(effectiveSource.displayName)
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundColor(theme.onPrimaryContainer)
                            .padding(.horizontal, 8).padding(.vertical, 3)
                            .background(theme.primaryContainer)
                            .cornerRadius(6)
                    }
                    Spacer()
                }
                .padding(.horizontal, 16)

                // Action Buttons
                if let det = detail {
                    HStack(spacing: 10) {
                        let isFollowed = library.isFollowed(det.id)
                        Button {
                            library.toggleFollow(detail: det, sourceType: effectiveSource)
                        } label: {
                            Label(isFollowed ? "Đang theo dõi" : "Theo dõi", systemImage: isFollowed ? "heart.fill" : "heart")
                                .font(.system(size: 13, weight: .semibold))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 11)
                                .background(isFollowed ? theme.primaryContainer : theme.surfaceVariant)
                                .foregroundColor(isFollowed ? theme.primary : theme.onSurface)
                                .cornerRadius(12)
                        }

                        Button {
                            if let h = historyEntry, let match = det.chapters.first(where: { $0.id == h.lastChapterId }) {
                                openReader(chapter: match, resume: true)
                            } else if let first = det.chapters.last {
                                openReader(chapter: first, resume: false)
                            }
                        } label: {
                            Label(historyEntry != nil ? "Đọc tiếp" : "Đọc từ đầu", systemImage: "book.fill")
                                .font(.system(size: 13, weight: .bold))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 11)
                                .background(theme.primary)
                                .foregroundColor(theme.onPrimary)
                                .cornerRadius(12)
                        }
                        .disabled(det.chapters.isEmpty)
                    }
                    .padding(.horizontal, 16)

                    // Genre tags
                    if !det.genres.isEmpty {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 6) {
                                ForEach(det.genres) { g in
                                    Text(g.name)
                                        .font(.system(size: 11, weight: .medium))
                                        .foregroundColor(theme.onSurfaceVariant)
                                        .padding(.horizontal, 9).padding(.vertical, 4)
                                        .background(theme.surfaceVariant)
                                        .cornerRadius(8)
                                }
                            }
                            .padding(.horizontal, 16)
                        }
                    }

                    // Synopsis
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Giới thiệu")
                            .font(.system(size: 16, weight: .bold))
                            .foregroundColor(theme.onSurface)
                        Text(det.description)
                            .font(.system(size: 13.5))
                            .foregroundColor(theme.onSurfaceVariant)
                            .lineLimit(expandSynopsis ? nil : 4)
                        Button(expandSynopsis ? "Thu gọn" : "Xem thêm") {
                            withAnimation { expandSynopsis.toggle() }
                        }
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(theme.primary)
                    }
                    .padding(.horizontal, 16)

                    // Chapters Header & Search
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text("Danh sách chương (\(det.chapters.count))")
                                .font(.system(size: 16, weight: .bold))
                                .foregroundColor(theme.onSurface)
                            Spacer()
                            Button {
                                selectDownloadMode.toggle()
                                if !selectDownloadMode { selectedDownloadIds.removeAll() }
                            } label: {
                                Text(selectDownloadMode ? "Hủy chọn" : "Tải offline")
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundColor(theme.primary)
                            }
                        }

                        if selectDownloadMode && !selectedDownloadIds.isEmpty {
                            Button {
                                let picked = det.chapters.filter { selectedDownloadIds.contains($0.id) }
                                selectDownloadMode = false
                                selectedDownloadIds.removeAll()
                                Task { await downloads.downloadChapters(detail: det, chapters: picked, sourceType: effectiveSource) }
                            } label: {
                                Label("Tải \(selectedDownloadIds.count) chương đã chọn", systemImage: "arrow.down.circle.fill")
                                    .font(.system(size: 13, weight: .bold))
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 10)
                                    .background(theme.primary)
                                    .foregroundColor(theme.onPrimary)
                                    .cornerRadius(10)
                            }
                        }

                        TextField("Tìm số chương…", text: $chapterQuery)
                            .font(.system(size: 13))
                            .padding(9)
                            .background(theme.surfaceVariant)
                            .cornerRadius(10)

                        LazyVStack(spacing: 6) {
                            ForEach(displayedChapters) { ch in
                                let isOffline = downloadedIds.contains(ch.id)
                                let isLastRead = historyEntry?.lastChapterId == ch.id
                                let progress = downloads.activeDownloads[ch.id]
                                let isChecked = selectedDownloadIds.contains(ch.id)

                                Button {
                                    if selectDownloadMode {
                                        if isChecked { selectedDownloadIds.remove(ch.id) }
                                        else { selectedDownloadIds.insert(ch.id) }
                                    } else {
                                        openReader(chapter: ch, resume: isLastRead)
                                    }
                                } label: {
                                    HStack(spacing: 10) {
                                        if selectDownloadMode {
                                            Image(systemName: isChecked ? "checkmark.circle.fill" : "circle")
                                                .foregroundColor(isChecked ? theme.primary : .gray)
                                        }
                                        VStack(alignment: .leading, spacing: 2) {
                                            if !ch.volumeTitle.isEmpty {
                                                Text(ch.volumeTitle)
                                                    .font(.system(size: 10, weight: .semibold))
                                                    .foregroundColor(theme.primary)
                                            }
                                            Text(ch.title)
                                                .font(.system(size: 14, weight: isLastRead ? .bold : .regular))
                                                .foregroundColor(isLastRead ? theme.primary : theme.onSurface)
                                                .lineLimit(1)
                                            if !ch.updatedAt.isEmpty {
                                                Text(ch.updatedAt)
                                                    .font(.system(size: 11))
                                                    .foregroundColor(theme.onSurfaceVariant)
                                            }
                                        }
                                        Spacer()
                                        if let p = progress {
                                            Text("\(Int(p * 100))%")
                                                .font(.system(size: 11, weight: .bold))
                                                .foregroundColor(theme.primary)
                                        } else if isOffline {
                                            Image(systemName: "arrow.down.circle.fill")
                                                .foregroundColor(KZColorScheme.successGreen)
                                        } else if isLastRead {
                                            Text("Vừa đọc")
                                                .font(.system(size: 10, weight: .bold))
                                                .foregroundColor(theme.primary)
                                        }
                                    }
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 9)
                                    .background(isLastRead ? theme.primaryContainer.opacity(0.45) : theme.surface)
                                    .cornerRadius(10)
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 16)
                } else if isLoading {
                    ProgressView("Đang tải thông tin truyện…")
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 50)
                } else if let err = errorMessage {
                    VStack(spacing: 10) {
                        Text(err).font(.system(size: 13)).foregroundColor(theme.error).multilineTextAlignment(.center)
                        Button("Thử lại") { Task { await loadDetail() } }.buttonStyle(.borderedProminent)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(24)
                }
            }
            .padding(.top, 10)
            .padding(.bottom, 96)
        }
        .background(theme.background.ignoresSafeArea())
        .navigationBarTitleDisplayMode(.inline)
        .fullScreenCover(item: $readerLaunch) { req in
            if req.sourceType.isNovel {
                NovelReaderScreen(detail: req.detail, initialChapter: req.chapter, sourceType: req.sourceType, resume: req.resume)
                    .environmentObject(container)
                    .environmentObject(library)
                    .environmentObject(downloads)
                    .environmentObject(preferences)
                    .environmentObject(container.ttsController)
                    .environmentObject(container.musicPlayer)
                    .environment(\.kzTheme, theme)
            } else {
                MangaReaderScreen(detail: req.detail, initialChapter: req.chapter, sourceType: req.sourceType, resume: req.resume)
                    .environmentObject(container)
                    .environmentObject(library)
                    .environmentObject(downloads)
                    .environmentObject(preferences)
                    .environmentObject(container.musicPlayer)
                    .environment(\.kzTheme, theme)
            }
        }
        .task {
            await loadDetail()
        }
    }

    private func openReader(chapter: ChapterItem, resume: Bool) {
        guard let det = detail else { return }
        readerLaunch = ReaderLaunchRequest(
            detail: det,
            chapter: chapter,
            sourceType: effectiveSource,
            resume: resume
        )
    }

    private func loadDetail() async {
        isLoading = true
        errorMessage = nil
        if let cached = library.cachedDetail(for: summary.id) {
            self.detail = cached
        }
        do {
            let fetched = try await container.sourceRouter.fetchMangaDetail(mangaUrl: summary.url, sourceType: effectiveSource)
            self.detail = fetched
            library.cacheDetail(fetched)
        } catch {
            if detail == nil {
                errorMessage = error.localizedDescription
            }
        }
        isLoading = false
    }
}
