import SwiftUI
import UIKit

struct MangaReaderScreen: View {
    let detail: MangaDetail
    let initialChapter: ChapterItem
    let sourceType: ComicSourceType
    let resume: Bool

    @EnvironmentObject private var container: AppContainer
    @EnvironmentObject private var library: LocalLibraryStore
    @EnvironmentObject private var downloads: OfflineDownloadManager
    @EnvironmentObject private var preferences: PreferencesStore
    @EnvironmentObject private var music: MusicPlayerService
    @Environment(\.kzTheme) private var theme
    @Environment(\.dismiss) private var dismiss

    @State private var currentChapter: ChapterItem
    @State private var pages: [ChapterPageSource] = []
    @State private var isLoading = true
    @State private var errorMessage: String?
    @State private var showHud = true
    @State private var currentPageIndex = 0
    @State private var readingMode: ReadingMode = .webtoon
    @State private var showSettings = false
    @State private var showChapterPicker = false
    @State private var showMusicSheet = false
    @State private var originalBrightness: CGFloat = UIScreen.main.brightness

    init(detail: MangaDetail, initialChapter: ChapterItem, sourceType: ComicSourceType, resume: Bool) {
        self.detail = detail
        self.initialChapter = initialChapter
        self.sourceType = sourceType
        self.resume = resume
        _currentChapter = State(initialValue: initialChapter)
    }

    private var chapterIndex: Int? {
        detail.chapters.firstIndex { $0.id == currentChapter.id }
    }

    private var prevChapter: ChapterItem? {
        guard let idx = chapterIndex, idx + 1 < detail.chapters.count else { return nil }
        return detail.chapters[idx + 1]
    }

    private var nextChapter: ChapterItem? {
        guard let idx = chapterIndex, idx - 1 >= 0 else { return nil }
        return detail.chapters[idx - 1]
    }

    private var activeEnhancement: ReaderEnhancementSettings {
        preferences.prefs.enhancement(for: detail.id)
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            if isLoading {
                VStack(spacing: 12) {
                    ProgressView()
                        .progressViewStyle(CircularProgressViewStyle(tint: .white))
                        .scaleEffect(1.2)
                    Text("Đang tải trang truyện…")
                        .font(.system(size: 14))
                        .foregroundColor(.white.opacity(0.85))
                }
            } else if let err = errorMessage {
                VStack(spacing: 14) {
                    Image(systemName: "exclamationmark.triangle")
                        .font(.system(size: 36))
                        .foregroundColor(.orange)
                    Text(err)
                        .font(.system(size: 14))
                        .foregroundColor(.white.opacity(0.9))
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 28)
                    Button("Thử lại") { Task { await loadChapter(currentChapter, shouldResume: false) } }
                        .buttonStyle(.borderedProminent)
                    Button("Đóng") { dismiss() }
                        .foregroundColor(.white.opacity(0.75))
                }
            } else if readingMode == .webtoon {
                webtoonReader
            } else {
                pagedReader
            }

            // Film grain overlay
            FilmGrainOverlay(
                amount: Double(activeEnhancement.photoGrainAmount),
                isColor: activeEnhancement.photoGrainColor
            )
            .ignoresSafeArea()

            // Top & Bottom HUD
            if showHud {
                VStack {
                    topBar
                    Spacer()
                    bottomBar
                }
                .transition(.opacity)
            }
        }
        .statusBar(hidden: !showHud && preferences.prefs.hideSystemBarsInReader)
        .onAppear {
            readingMode = preferences.prefs.defaultReadingMode
            originalBrightness = UIScreen.main.brightness
            if preferences.prefs.keepScreenOn {
                UIApplication.shared.isIdleTimerDisabled = true
            }
            if preferences.prefs.readerBrightness >= 0 {
                UIScreen.main.brightness = CGFloat(preferences.prefs.readerBrightness)
            }
        }
        .onDisappear {
            UIApplication.shared.isIdleTimerDisabled = false
            UIScreen.main.brightness = originalBrightness
            saveProgress()
        }
        .task {
            await loadChapter(currentChapter, shouldResume: resume)
        }
        .sheet(isPresented: $showChapterPicker) {
            ChapterPickerSheet(
                chapters: detail.chapters,
                currentChapterId: currentChapter.id,
                downloadedIds: library.downloadedChapterIds(for: detail.id),
                onSelect: { ch in
                    Task { await loadChapter(ch, shouldResume: false) }
                }
            )
            .environment(\.kzTheme, theme)
        }
        .sheet(isPresented: $showSettings) {
            MangaReaderSettingsSheet(
                mangaId: detail.id,
                readingMode: $readingMode
            )
            .environmentObject(preferences)
            .environment(\.kzTheme, theme)
        }
        .sheet(isPresented: $showMusicSheet) {
            FullMusicPlayerSheet()
                .environmentObject(music)
                .environmentObject(library)
                .environmentObject(preferences)
                .environment(\.kzTheme, theme)
        }
    }

    private var webtoonReader: some View {
        GeometryReader { geo in
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(Array(pages.enumerated()), id: \.offset) { idx, page in
                            let isLocal = page.referer.isEmpty && (page.urls.first?.hasPrefix("/") == true)
                            RemoteImageView(
                                urls: isLocal ? [] : page.urls,
                                referer: page.referer,
                                localPath: isLocal ? page.urls.first : nil,
                                maxPixelSize: 1600,
                                preserveWidth: true,
                                contentMode: .fit,
                                enhancement: activeEnhancement
                            )
                            .frame(width: geo.size.width * preferences.prefs.comicPageWidthFraction)
                            .frame(minHeight: 180)
                            .id(idx)
                            .onAppear {
                                currentPageIndex = idx
                            }
                        }

                        // End-of-chapter actions
                        VStack(spacing: 12) {
                            Text("Đã hết \(currentChapter.title)")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundColor(.white.opacity(0.85))
                            HStack(spacing: 12) {
                                if let prev = prevChapter {
                                    Button("Chương trước") { Task { await loadChapter(prev, shouldResume: false) } }
                                        .buttonStyle(.bordered)
                                }
                                if let next = nextChapter {
                                    Button("Chương sau") { Task { await loadChapter(next, shouldResume: false) } }
                                        .buttonStyle(.borderedProminent)
                                }
                            }
                        }
                        .padding(.vertical, 40)
                    }
                    .frame(maxWidth: .infinity)
                    .contentShape(Rectangle())
                    .onTapGesture {
                        withAnimation(.easeInOut(duration: 0.2)) { showHud.toggle() }
                    }
                }
                .onAppear {
                    if currentPageIndex > 0 && currentPageIndex < pages.count {
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
                            proxy.scrollTo(currentPageIndex, anchor: .top)
                        }
                    }
                }
            }
        }
    }

    private var pagedReader: some View {
        let orderedIndices = readingMode == .pagedRTL ? Array((0..<pages.count).reversed()) : Array(0..<pages.count)
        return TabView(selection: $currentPageIndex) {
            ForEach(orderedIndices, id: \.self) { idx in
                let page = pages[idx]
                let isLocal = page.referer.isEmpty && (page.urls.first?.hasPrefix("/") == true)
                RemoteImageView(
                    urls: isLocal ? [] : page.urls,
                    referer: page.referer,
                    localPath: isLocal ? page.urls.first : nil,
                    maxPixelSize: 1600,
                    preserveWidth: true,
                    contentMode: .fit,
                    enhancement: activeEnhancement
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .tag(idx)
                .onTapGesture {
                    withAnimation(.easeInOut(duration: 0.2)) { showHud.toggle() }
                }
            }
        }
        .tabViewStyle(.page(indexDisplayMode: .never))
    }

    private var topBar: some View {
        HStack(spacing: 10) {
            Button { dismiss() } label: {
                Image(systemName: "chevron.left")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundColor(.white)
                    .frame(width: 36, height: 36)
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(detail.title)
                    .font(.system(size: 14, weight: .bold))
                    .foregroundColor(.white)
                    .lineLimit(1)
                Text(currentChapter.title)
                    .font(.system(size: 12))
                    .foregroundColor(.white.opacity(0.75))
                    .lineLimit(1)
            }
            Spacer()
            Button { showMusicSheet = true } label: {
                Image(systemName: music.state.isPlaying ? "music.note" : "headphones")
                    .font(.system(size: 17))
                    .foregroundColor(music.state.isPlaying ? theme.primary : .white)
                    .frame(width: 34, height: 34)
            }
            Button { showSettings = true } label: {
                Image(systemName: "slider.horizontal.3")
                    .font(.system(size: 17))
                    .foregroundColor(.white)
                    .frame(width: 34, height: 34)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Color.black.opacity(0.78))
    }

    private var bottomBar: some View {
        VStack(spacing: 8) {
            if !pages.isEmpty {
                HStack {
                    Text("Trang \(min(pages.count, currentPageIndex + 1)) / \(pages.count)")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundColor(.white.opacity(0.85))
                    Spacer()
                    Text(readingMode.label)
                        .font(.system(size: 11))
                        .foregroundColor(.white.opacity(0.65))
                }
            }
            HStack(spacing: 16) {
                Button {
                    if let prev = prevChapter { Task { await loadChapter(prev, shouldResume: false) } }
                } label: {
                    Label("Trước", systemImage: "backward.end.fill")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(prevChapter == nil ? .gray : .white)
                }
                .disabled(prevChapter == nil)

                Spacer()

                Button { showChapterPicker = true } label: {
                    Label("Chọn chương", systemImage: "list.bullet")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(.white)
                        .padding(.horizontal, 14).padding(.vertical, 6)
                        .background(Color.white.opacity(0.18))
                        .cornerRadius(12)
                }

                Spacer()

                Button {
                    if let next = nextChapter { Task { await loadChapter(next, shouldResume: false) } }
                } label: {
                    Label("Sau", systemImage: "forward.end.fill")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(nextChapter == nil ? .gray : .white)
                }
                .disabled(nextChapter == nil)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(Color.black.opacity(0.82))
    }

    private func loadChapter(_ chapter: ChapterItem, shouldResume: Bool) async {
        saveProgress()
        currentChapter = chapter
        isLoading = true
        errorMessage = nil
        pages = []
        currentPageIndex = 0

        if let offline = downloads.loadOfflineComicPages(mangaId: detail.id, chapterId: chapter.id) {
            pages = offline
            if shouldResume, let h = library.historyEntry(for: detail.id), h.lastChapterId == chapter.id {
                currentPageIndex = min(max(0, h.lastPageIndex), max(0, offline.count - 1))
            }
            isLoading = false
            return
        }

        do {
            let loaded = try await container.sourceRouter.fetchChapterPages(chapterUrl: chapter.url, sourceType: sourceType)
            pages = loaded
            if shouldResume, let h = library.historyEntry(for: detail.id), h.lastChapterId == chapter.id {
                currentPageIndex = min(max(0, h.lastPageIndex), max(0, loaded.count - 1))
            }
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }

    private func saveProgress() {
        guard !pages.isEmpty else { return }
        library.saveComicProgress(
            mangaId: detail.id,
            title: detail.title,
            url: detail.url,
            coverUrl: detail.coverUrl,
            chapter: currentChapter,
            pageIndex: currentPageIndex,
            totalPages: pages.count,
            sourceType: sourceType
        )
    }
}

private struct MangaReaderSettingsSheet: View {
    let mangaId: String
    @Binding var readingMode: ReadingMode
    @EnvironmentObject private var preferences: PreferencesStore
    @Environment(\.dismiss) private var dismiss

    @State private var scopePerManga = false

    private var currentEnhBinding: Binding<ReaderEnhancementSettings> {
        Binding(
            get: {
                scopePerManga
                    ? (preferences.prefs.perMangaEnhancement[mangaId] ?? preferences.prefs.globalEnhancement)
                    : preferences.prefs.globalEnhancement
            },
            set: { newVal in
                preferences.update { p in
                    if scopePerManga { p.perMangaEnhancement[mangaId] = newVal }
                    else { p.globalEnhancement = newVal }
                }
            }
        )
    }

    var body: some View {
        NavigationView {
            Form {
                Section("Chế độ đọc") {
                    Picker("Chế độ đọc", selection: $readingMode) {
                        ForEach(ReadingMode.allCases) { m in
                            Text(m.label).tag(m)
                        }
                    }
                    VStack(alignment: .leading) {
                        Text("Kích cỡ trang truyện: \(Int(preferences.prefs.comicPageWidthFraction * 100))%")
                            .font(.system(size: 13))
                        Slider(value: Binding(
                            get: { preferences.prefs.comicPageWidthFraction },
                            set: { v in preferences.update { $0.comicPageWidthFraction = v } }
                        ), in: 0.65...1.0, step: 0.05)
                    }
                }

                Section("Màn hình") {
                    Toggle("Giữ màn hình luôn sáng", isOn: Binding(
                        get: { preferences.prefs.keepScreenOn },
                        set: { v in
                            preferences.update { $0.keepScreenOn = v }
                            UIApplication.shared.isIdleTimerDisabled = v
                        }
                    ))
                    Toggle("Bộ lọc ánh sáng xanh màu đỏ", isOn: Binding(
                        get: { preferences.prefs.nightBlueLightFilterEnabled },
                        set: { v in preferences.update { $0.nightBlueLightFilterEnabled = v } }
                    ))
                    if preferences.prefs.nightBlueLightFilterEnabled {
                        Slider(value: Binding(
                            get: { preferences.prefs.nightBlueLightFilterIntensity },
                            set: { v in preferences.update { $0.nightBlueLightFilterIntensity = v } }
                        ), in: 0.08...0.75)
                    }
                }

                Section("Tăng cường độ nét ảnh") {
                    Picker("Phạm vi áp dụng", selection: $scopePerManga) {
                        Text("Mặc định chung").tag(false)
                        Text("Riêng truyện này").tag(true)
                    }
                    .pickerStyle(.segmented)

                    sliderRow("Làm nét chi tiết", value: Binding(
                        get: { Double(currentEnhBinding.wrappedValue.sharpness) },
                        set: { currentEnhBinding.wrappedValue.sharpness = Float($0) }
                    ), range: 0...1)
                    sliderRow("Độ tương phản", value: Binding(
                        get: { Double(currentEnhBinding.wrappedValue.contrast) },
                        set: { currentEnhBinding.wrappedValue.contrast = Float($0) }
                    ), range: 0.7...1.5)
                    sliderRow("Làm đậm nét mực", value: Binding(
                        get: { Double(currentEnhBinding.wrappedValue.inkBoost) },
                        set: { currentEnhBinding.wrappedValue.inkBoost = Float($0) }
                    ), range: 0...1)
                    sliderRow("Độ rực màu", value: Binding(
                        get: { Double(currentEnhBinding.wrappedValue.saturation) },
                        set: { currentEnhBinding.wrappedValue.saturation = Float($0) }
                    ), range: 0.5...1.6)
                    sliderRow("Film Grain", value: Binding(
                        get: { Double(currentEnhBinding.wrappedValue.photoGrainAmount) },
                        set: { currentEnhBinding.wrappedValue.photoGrainAmount = Float($0) }
                    ), range: 0...1)

                    Button("Đặt lại mặc định") {
                        currentEnhBinding.wrappedValue = .init()
                    }
                    .foregroundColor(.red)
                }
            }
            .navigationTitle("Cài đặt trình đọc")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Xong") { dismiss() }
                }
            }
        }
        .navigationViewStyle(.stack)
    }

    private func sliderRow(_ label: String, value: Binding<Double>, range: ClosedRange<Double>) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(label).font(.system(size: 13))
                Spacer()
                Text(String(format: "%.2f", value.wrappedValue)).font(.system(size: 11, design: .monospaced)).foregroundColor(.secondary)
            }
            Slider(value: value, in: range)
        }
    }
}
