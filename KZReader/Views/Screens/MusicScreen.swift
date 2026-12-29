import SwiftUI
import UniformTypeIdentifiers

struct MusicScreen: View {
    enum MusicTab: String, CaseIterable, Identifiable {
        case online = "Nhạc Online"
        case local = "Trên máy"
        case favorites = "Yêu thích"
        var id: String { rawValue }
    }

    @EnvironmentObject private var container: AppContainer
    @EnvironmentObject private var music: MusicPlayerService
    @EnvironmentObject private var library: LocalLibraryStore
    @Environment(\.kzTheme) private var theme

    @State private var tab: MusicTab = .online
    @State private var feed: NctHomeFeed?
    @State private var chartRegion: NctChartRegion = .vn
    @State private var chartSongs: [LocalAudioTrack] = []
    @State private var searchQuery = ""
    @State private var searchResult: OnlineSearchResult?
    @State private var isLoading = false
    @State private var errorMessage: String?
    @State private var showFileImporter = false
    @State private var selectedPlaylist: OnlineMusicPlaylist?
    @State private var playlistSongs: [LocalAudioTrack] = []
    @State private var showPlaylistSheet = false

    var body: some View {
        NavigationView {
            VStack(spacing: 10) {
                Picker("Nhạc", selection: $tab) {
                    ForEach(MusicTab.allCases) { t in Text(t.rawValue).tag(t) }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 14)

                // Now Playing banner when active
                if music.state.currentTrack != nil {
                    MiniMusicPlayerBar()
                }

                switch tab {
                case .online:
                    onlineContent
                case .local:
                    localContent
                case .favorites:
                    favoritesContent
                }
            }
            .padding(.top, 6)
            .background(theme.background.ignoresSafeArea())
            .navigationTitle("Trình nghe nhạc")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    if tab == .local {
                        Button { showFileImporter = true } label: {
                            Image(systemName: "plus")
                        }
                    } else if tab == .online {
                        Button { Task { await loadOnlineFeed(force: true) } } label: {
                            Image(systemName: "arrow.clockwise")
                        }
                    }
                }
            }
            .fileImporter(
                isPresented: $showFileImporter,
                allowedContentTypes: [.audio, .mp3, .mpeg4Audio, .wav],
                allowsMultipleSelection: true
            ) { result in
                if case .success(let urls) = result {
                    music.addLocalFiles(urls: urls)
                }
            }
            .sheet(isPresented: $showPlaylistSheet) {
                NavigationView {
                    List(playlistSongs) { track in
                        trackRow(track, queue: playlistSongs, isOnline: true)
                    }
                    .listStyle(.plain)
                    .navigationTitle(selectedPlaylist?.title ?? "Playlist")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .navigationBarTrailing) {
                            Button("Đóng") { showPlaylistSheet = false }
                        }
                    }
                }
                .navigationViewStyle(.stack)
            }
        }
        .navigationViewStyle(.stack)
        .task {
            if feed == nil {
                await loadOnlineFeed(force: false)
            }
        }
    }

    private var onlineContent: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                // Search bar
                HStack {
                    Image(systemName: "magnifyingglass").foregroundColor(theme.onSurfaceVariant)
                    TextField("Tìm bài hát, ca sĩ, playlist…", text: $searchQuery, onCommit: {
                        Task { await runSearch() }
                    })
                    .font(.system(size: 14))
                    .submitLabel(.search)
                    if !searchQuery.isEmpty {
                        Button {
                            searchQuery = ""
                            searchResult = nil
                        } label: {
                            Image(systemName: "xmark.circle.fill").foregroundColor(.gray)
                        }
                    }
                }
                .padding(10)
                .background(theme.surfaceVariant)
                .cornerRadius(12)
                .padding(.horizontal, 14)

                if let sr = searchResult {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Kết quả cho \"\(sr.query)\"")
                            .font(.system(size: 16, weight: .bold))
                            .padding(.horizontal, 14)
                        ForEach(sr.songs) { track in
                            trackRow(track, queue: sr.songs, isOnline: true)
                                .padding(.horizontal, 14)
                        }
                    }
                } else if isLoading && feed == nil {
                    ProgressView("Đang tải từ NhacCuaTui…")
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 50)
                } else if let err = errorMessage, feed == nil {
                    VStack(spacing: 10) {
                        Text(err).font(.system(size: 13)).foregroundColor(theme.error).multilineTextAlignment(.center)
                        Button("Thử lại") { Task { await loadOnlineFeed(force: true) } }.buttonStyle(.borderedProminent)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(24)
                } else if let feed = feed {
                    if !feed.readingPlaylists.isEmpty {
                        playlistSection(title: "Nhạc nền đọc truyện", items: feed.readingPlaylists)
                    }
                    if !feed.featuredPlaylists.isEmpty {
                        playlistSection(title: "Playlist nổi bật", items: feed.featuredPlaylists)
                    }

                    // Charts
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Bảng xếp hạng")
                            .font(.system(size: 17, weight: .bold))
                            .foregroundColor(theme.onSurface)
                            .padding(.horizontal, 14)
                        Picker("Khu vực", selection: $chartRegion) {
                            ForEach(NctChartRegion.allCases) { r in Text(r.label).tag(r) }
                        }
                        .pickerStyle(.segmented)
                        .padding(.horizontal, 14)
                        .onChange(of: chartRegion) { region in
                            Task { await loadChart(region) }
                        }
                        ForEach(Array(chartSongs.prefix(20).enumerated()), id: \.element.uri) { idx, track in
                            HStack(spacing: 8) {
                                Text("\(idx + 1)")
                                    .font(.system(size: 13, weight: .bold, design: .monospaced))
                                    .foregroundColor(idx < 3 ? theme.primary : theme.onSurfaceVariant)
                                    .frame(width: 24)
                                trackRow(track, queue: chartSongs, isOnline: true)
                            }
                            .padding(.horizontal, 14)
                        }
                    }

                    if !feed.newReleaseSongs.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("Bài hát mới nổi bật")
                                .font(.system(size: 17, weight: .bold))
                                .padding(.horizontal, 14)
                            ForEach(feed.newReleaseSongs) { track in
                                trackRow(track, queue: feed.newReleaseSongs, isOnline: true)
                                    .padding(.horizontal, 14)
                            }
                        }
                    }
                }
            }
            .padding(.bottom, 30)
        }
    }

    private var localContent: some View {
        VStack {
            if music.state.localQueue.isEmpty {
                Spacer()
                VStack(spacing: 12) {
                    Image(systemName: "music.note")
                        .font(.system(size: 42))
                        .foregroundColor(theme.onSurfaceVariant.opacity(0.45))
                    Text("Chọn tệp MP3, M4A, FLAC hoặc WAV từ thiết bị để phát nền xuyên suốt khi đọc truyện.")
                        .font(.system(size: 13))
                        .foregroundColor(theme.onSurfaceVariant)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 36)
                    Button("Chọn nhạc từ thiết bị") { showFileImporter = true }
                        .buttonStyle(.borderedProminent)
                }
                Spacer()
            } else {
                List {
                    ForEach(music.state.localQueue) { track in
                        trackRow(track, queue: music.state.localQueue, isOnline: false)
                    }
                    .onDelete { idxs in
                        for i in idxs { music.removeTrack(at: i, channel: .local) }
                    }
                }
                .listStyle(.plain)
            }
        }
    }

    private var favoritesContent: some View {
        VStack {
            if library.favoriteTracks.isEmpty {
                Spacer()
                Text("Chưa có bài hát yêu thích nào. Nhấn biểu tượng trái tim trong trình phát để lưu tại đây.")
                    .font(.system(size: 13))
                    .foregroundColor(theme.onSurfaceVariant)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 36)
                Spacer()
            } else {
                List {
                    ForEach(library.favoriteTracks) { track in
                        trackRow(track, queue: library.favoriteTracks, isOnline: track.isOnline)
                    }
                }
                .listStyle(.plain)
            }
        }
    }

    private func playlistSection(title: String, items: [OnlineMusicPlaylist]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.system(size: 17, weight: .bold))
                .foregroundColor(theme.onSurface)
                .padding(.horizontal, 14)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 12) {
                    ForEach(items) { pl in
                        Button {
                            selectedPlaylist = pl
                            Task {
                                playlistSongs = await container.nctSource.fetchPlaylistSongs(pl)
                                showPlaylistSheet = true
                            }
                        } label: {
                            VStack(alignment: .leading, spacing: 5) {
                                RemoteImageView(url: pl.artworkUrl, maxPixelSize: 280, contentMode: .fill, placeholderAsset: "MusicDefaultCover")
                                    .frame(width: 126, height: 126)
                                    .cornerRadius(12)
                                    .clipped()
                                Text(pl.title)
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundColor(theme.onSurface)
                                    .lineLimit(2)
                                    .frame(width: 126, alignment: .leading)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 14)
            }
        }
    }

    private func trackRow(_ track: LocalAudioTrack, queue: [LocalAudioTrack], isOnline: Bool) -> some View {
        let isCurrent = music.state.currentTrack?.uri == track.uri
        return HStack(spacing: 10) {
            RemoteImageView(url: track.artworkUrl, maxPixelSize: 120, contentMode: .fill, placeholderAsset: "MusicDefaultCover")
                .frame(width: 44, height: 44)
                .cornerRadius(8)
                .clipped()

            VStack(alignment: .leading, spacing: 2) {
                Text(track.title)
                    .font(.system(size: 14, weight: isCurrent ? .bold : .medium))
                    .foregroundColor(isCurrent ? theme.primary : theme.onSurface)
                    .lineLimit(1)
                Text(track.artist)
                    .font(.system(size: 12))
                    .foregroundColor(theme.onSurfaceVariant)
                    .lineLimit(1)
            }
            Spacer()
            if isCurrent && music.state.isPlaying {
                Image(systemName: "waveform")
                    .foregroundColor(theme.primary)
            }
            Button { library.toggleFavoriteTrack(track) } label: {
                Image(systemName: library.isFavoriteTrack(track) ? "heart.fill" : "heart")
                    .foregroundColor(library.isFavoriteTrack(track) ? .red : theme.onSurfaceVariant)
            }
            .buttonStyle(.plain)
        }
        .contentShape(Rectangle())
        .onTapGesture {
            if isOnline { music.playOnlineTrack(track, queue: queue) }
            else { music.playLocalTrack(track, queue: queue) }
        }
    }

    private func loadOnlineFeed(force: Bool) async {
        isLoading = true; errorMessage = nil
        do {
            let f = try await container.nctSource.fetchHomeFeed(forceRefresh: force)
            feed = f
            await loadChart(chartRegion, force: force)
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }

    private func loadChart(_ region: NctChartRegion, force: Bool = false) async {
        if let songs = try? await container.nctSource.fetchChart(region: region, forceRefresh: force) {
            chartSongs = songs
        }
    }

    private func runSearch() async {
        let q = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { searchResult = nil; return }
        if let sr = try? await container.nctSource.search(q) {
            searchResult = sr
        }
    }
}
