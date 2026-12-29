import SwiftUI

struct LibraryScreen: View {
    enum LibTab: String, CaseIterable, Identifiable {
        case following = "Theo dõi"
        case history = "Lịch sử"
        case downloads = "Đã tải về"
        var id: String { rawValue }
    }

    @EnvironmentObject private var library: LocalLibraryStore
    @EnvironmentObject private var downloads: OfflineDownloadManager
    @Environment(\.kzTheme) private var theme

    @State private var tab: LibTab = .following
    @State private var query = ""

    private var cleanQuery: String { query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }

    private var filteredFollowing: [FollowedMangaEntry] {
        cleanQuery.isEmpty ? library.following : library.following.filter { $0.title.lowercased().contains(cleanQuery) }
    }

    private var filteredHistory: [ReadingHistoryEntry] {
        cleanQuery.isEmpty ? library.history : library.history.filter { $0.title.lowercased().contains(cleanQuery) }
    }

    private var groupedDownloads: [(mangaId: String, title: String, coverUrl: String, url: String, source: ComicSourceType, count: Int, bytes: Int64)] {
        let filtered = cleanQuery.isEmpty ? library.downloads : library.downloads.filter { $0.mangaTitle.lowercased().contains(cleanQuery) }
        let grouped = Dictionary(grouping: filtered, by: { $0.mangaId })
        return grouped.values.compactMap { list in
            guard let first = list.first else { return nil }
            let total = list.reduce(0) { $0 + $1.sizeBytes }
            return (first.mangaId, first.mangaTitle, first.mangaCoverUrl, first.mangaUrl, first.sourceType, list.count, total)
        }.sorted { $0.title < $1.title }
    }

    var body: some View {
        NavigationView {
            VStack(spacing: 10) {
                Picker("Tủ truyện", selection: $tab) {
                    ForEach(LibTab.allCases) { t in
                        Text(t.rawValue).tag(t)
                    }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 14)

                TextField("Lọc nhanh tên truyện trong tủ…", text: $query)
                    .font(.system(size: 13))
                    .padding(9)
                    .background(theme.surfaceVariant)
                    .cornerRadius(10)
                    .padding(.horizontal, 14)

                switch tab {
                case .following:
                    if filteredFollowing.isEmpty {
                        emptyView(icon: "heart.slash", text: "Bạn chưa theo dõi bộ truyện nào.")
                    } else {
                        List {
                            ForEach(filteredFollowing) { item in
                                NavigationLink(destination: DetailScreen(
                                    summary: MangaSummary(id: item.mangaId, title: item.title, url: item.url, coverUrl: item.coverUrl, latestChapter: item.latestChapter),
                                    sourceType: item.sourceType
                                )) {
                                    libraryRow(title: item.title, subtitle: item.latestChapter.isEmpty ? item.author : item.latestChapter, cover: item.coverUrl, badge: item.contentMode.label)
                                }
                            }
                            .onDelete { idxs in
                                for i in idxs { library.removeFollowed(filteredFollowing[i].mangaId) }
                            }
                        }
                        .listStyle(.plain)
                    }

                case .history:
                    if filteredHistory.isEmpty {
                        emptyView(icon: "clock", text: "Chưa có lịch sử đọc. Tiến độ sẽ tự động lưu tại đây.")
                    } else {
                        List {
                            ForEach(filteredHistory) { item in
                                NavigationLink(destination: DetailScreen(
                                    summary: MangaSummary(id: item.mangaId, title: item.title, url: item.url, coverUrl: item.coverUrl, latestChapter: item.lastChapterTitle),
                                    sourceType: item.sourceType
                                )) {
                                    VStack(alignment: .leading, spacing: 4) {
                                        libraryRow(title: item.title, subtitle: item.lastChapterTitle, cover: item.coverUrl, badge: item.contentMode.label)
                                        ProgressView(value: item.progressFraction)
                                            .tint(theme.primary)
                                    }
                                }
                            }
                            .onDelete { idxs in
                                for i in idxs { library.removeHistory(filteredHistory[i].mangaId) }
                            }
                        }
                        .listStyle(.plain)
                    }

                case .downloads:
                    if groupedDownloads.isEmpty {
                        emptyView(icon: "arrow.down.circle", text: "Chưa có chương nào được tải về máy.")
                    } else {
                        List {
                            ForEach(groupedDownloads, id: \.mangaId) { g in
                                NavigationLink(destination: DetailScreen(
                                    summary: MangaSummary(id: g.mangaId, title: g.title, url: g.url, coverUrl: g.coverUrl),
                                    sourceType: g.source
                                )) {
                                    libraryRow(
                                        title: g.title,
                                        subtitle: "\(g.count) chương • \(StringUtils.formatBytes(g.bytes))",
                                        cover: g.coverUrl,
                                        badge: g.source.isNovel ? "Truyện chữ" : "Truyện tranh"
                                    )
                                }
                            }
                            .onDelete { idxs in
                                for i in idxs {
                                    let mid = groupedDownloads[i].mangaId
                                    let chIds = library.downloads.filter { $0.mangaId == mid }.map { $0.chapterId }
                                    for cid in chIds { downloads.deleteChapter(mangaId: mid, chapterId: cid) }
                                }
                            }
                        }
                        .listStyle(.plain)
                    }
                }
            }
            .padding(.top, 6)
            .background(theme.background.ignoresSafeArea())
            .navigationTitle("Tủ truyện")
            .navigationBarTitleDisplayMode(.inline)
        }
        .navigationViewStyle(.stack)
    }

    private func libraryRow(title: String, subtitle: String, cover: String, badge: String) -> some View {
        HStack(spacing: 12) {
            RemoteImageView(url: cover, maxPixelSize: 200, contentMode: .fill)
                .frame(width: 48, height: 68)
                .cornerRadius(8)
                .clipped()

            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(theme.onSurface)
                    .lineLimit(2)
                Text(subtitle)
                    .font(.system(size: 12))
                    .foregroundColor(theme.onSurfaceVariant)
                    .lineLimit(1)
                Text(badge)
                    .font(.system(size: 10, weight: .bold))
                    .foregroundColor(theme.primary)
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .background(theme.primaryContainer.opacity(0.6))
                    .cornerRadius(4)
            }
            Spacer()
        }
        .padding(.vertical, 3)
    }

    private func emptyView(icon: String, text: String) -> some View {
        VStack(spacing: 12) {
            Spacer()
            Image(systemName: icon)
                .font(.system(size: 42))
                .foregroundColor(theme.onSurfaceVariant.opacity(0.4))
            Text(text)
                .font(.system(size: 14))
                .foregroundColor(theme.onSurfaceVariant)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 36)
            Spacer()
        }
    }
}
