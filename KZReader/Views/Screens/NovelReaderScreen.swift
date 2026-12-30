import SwiftUI
import UniformTypeIdentifiers
import UIKit

struct NovelReaderScreen: View {
    let detail: MangaDetail
    let initialChapter: ChapterItem
    let sourceType: ComicSourceType
    let resume: Bool

    @EnvironmentObject private var container: AppContainer
    @EnvironmentObject private var library: LocalLibraryStore
    @EnvironmentObject private var downloads: OfflineDownloadManager
    @EnvironmentObject private var preferences: PreferencesStore
    @EnvironmentObject private var tts: NovelTtsController
    @EnvironmentObject private var music: MusicPlayerService
    @Environment(\.kzTheme) private var theme
    @Environment(\.dismiss) private var dismiss

    @State private var currentChapter: ChapterItem
    @State private var content: NovelChapterContent?
    @State private var isLoading = true
    @State private var errorMessage: String?
    @State private var showHud = true
    @State private var showSettings = false
    @State private var showChapterPicker = false
    @State private var showMusicSheet = false
    @State private var activeParagraph = 0
    @State private var autoScrollOn = false

    init(detail: MangaDetail, initialChapter: ChapterItem, sourceType: ComicSourceType, resume: Bool) {
        self.detail = detail
        self.initialChapter = initialChapter
        self.sourceType = sourceType
        self.resume = resume
        _currentChapter = State(initialValue: initialChapter)
    }

    private var ns: NovelReaderSettings { preferences.prefs.novelSettings }
    private var bgColor: Color { Color(hex: ns.theme.backgroundColorHex) }
    private var surfaceColor: Color { Color(hex: ns.theme.surfaceColorHex) }
    private var textColor: Color { Color(hex: ns.theme.textColorHex) }
    private var secTextColor: Color { Color(hex: ns.theme.secondaryTextColorHex) }
    private var highlightColor: Color { Color(hex: ns.theme.ttsHighlightHex) }

    private var chapterIndex: Int? { detail.chapters.firstIndex { $0.id == currentChapter.id } }
    private var prevChapter: ChapterItem? {
        guard let i = chapterIndex, i + 1 < detail.chapters.count else { return nil }
        return detail.chapters[i + 1]
    }
    private var nextChapter: ChapterItem? {
        guard let i = chapterIndex, i - 1 >= 0 else { return nil }
        return detail.chapters[i - 1]
    }

    var body: some View {
        ZStack {
            bgColor.ignoresSafeArea()

            if isLoading {
                VStack(spacing: 12) {
                    ProgressView()
                    Text("Đang tải nội dung chương truyện chữ…")
                        .font(.system(size: 14))
                        .foregroundColor(secTextColor)
                }
            } else if let err = errorMessage {
                VStack(spacing: 12) {
                    Text(err)
                        .font(.system(size: 14))
                        .foregroundColor(textColor)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 28)
                    Button("Thử lại") { Task { await loadChapter(currentChapter, shouldResume: false) } }
                        .buttonStyle(.borderedProminent)
                    Button("Đóng") { dismiss() }
                        .foregroundColor(secTextColor)
                }
            } else if let chContent = content {
                ScrollViewReader { proxy in
                    ScrollView(.vertical, showsIndicators: true) {
                        LazyVStack(alignment: .leading, spacing: CGFloat(ns.paragraphSpacingDp)) {
                            VStack(alignment: .leading, spacing: 6) {
                                Text(chContent.chapterTitle)
                                    .font(VietnameseFontManager.shared.font(for: ns, size: ns.fontSizeSp + 4))
                                    .foregroundColor(textColor)
                                let minutes = max(1, chContent.wordCount / 220)
                                Text("\(chContent.wordCount) từ • ~\(minutes) phút đọc")
                                    .font(.system(size: 12))
                                    .foregroundColor(secTextColor)
                                Divider().padding(.vertical, 6)
                            }
                            .padding(.top, 56)

                            ForEach(chContent.blocks) { block in
                                switch block {
                                case .textParagraph(let idx, let txt):
                                    let isTtsLine = tts.isSpeaking && tts.activeParagraphIndex == idx
                                    Text(txt)
                                        .font(VietnameseFontManager.shared.font(for: ns, size: ns.fontSizeSp))
                                        .tracking(CGFloat(ns.letterSpacingSp))
                                        .lineSpacing(CGFloat(ns.fontSizeSp * (ns.lineHeightMultiplier - 1.15)))
                                        .foregroundColor(textColor)
                                        .multilineTextAlignment(.leading)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .padding(.horizontal, isTtsLine ? 8 : 0)
                                        .padding(.vertical, isTtsLine ? 4 : 0)
                                        .background(isTtsLine ? highlightColor.opacity(0.22) : Color.clear)
                                        .cornerRadius(6)
                                        .id("p_\(idx)")
                                        .onAppear { activeParagraph = idx }
                                        .contextMenu {
                                            Button {
                                                tts.start(paragraphs: chContent.paragraphs, from: idx, settings: ns)
                                            } label: {
                                                Label("Đọc giọng nói từ đoạn này", systemImage: "speaker.wave.2")
                                            }
                                            Button {
                                                UIPasteboard.general.string = txt
                                            } label: {
                                                Label("Sao chép đoạn văn", systemImage: "doc.on.doc")
                                            }
                                        }

                                case .illustration(let imgUrl, let localPath, let caption):
                                    VStack(spacing: 6) {
                                        RemoteImageView(
                                            url: imgUrl,
                                            referer: StringUtils.extractOrigin(currentChapter.url).map { "\($0)/" },
                                            localPath: localPath,
                                            maxPixelSize: 1600,
                                            preserveWidth: true,
                                            contentMode: .fit
                                        )
                                        .frame(maxWidth: .infinity, minHeight: 160)
                                        .cornerRadius(10)
                                        if !caption.isEmpty {
                                            Text(caption)
                                                .font(.system(size: 12))
                                                .foregroundColor(secTextColor)
                                                .multilineTextAlignment(.center)
                                        }
                                    }
                                    .padding(.vertical, 6)
                                }
                            }

                            VStack(spacing: 12) {
                                Divider().padding(.vertical, 10)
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
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 32)
                        }
                        .padding(.horizontal, CGFloat(ns.marginPreset.horizontalPt))
                        .padding(.bottom, 120)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                        .onTapGesture {
                            withAnimation(.easeInOut(duration: 0.2)) { showHud.toggle() }
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .onChange(of: tts.activeParagraphIndex) { newIdx in
                        if newIdx >= 0 {
                            withAnimation(.easeInOut(duration: 0.25)) {
                                proxy.scrollTo("p_\(newIdx)", anchor: .center)
                            }
                        }
                    }
                }
            }

            // Floating TTS Control Bar when speaking
            if tts.isSpeaking {
                VStack {
                    Spacer()
                    ttsControlBar
                        .padding(.horizontal, 12)
                        .padding(.bottom, showHud ? 88 : 18)
                }
            }

            if showHud {
                VStack(spacing: 0) {
                    topBar
                    Spacer()
                    bottomBar
                }
                .transition(.opacity)
            }
        }
        .statusBar(hidden: !showHud && preferences.prefs.hideSystemBarsInReader)
        .onAppear {
            if preferences.prefs.keepScreenOn { UIApplication.shared.isIdleTimerDisabled = true }
            tts.onChapterFinished = {
                if let next = nextChapter {
                    Task {
                        await loadChapter(next, shouldResume: false)
                        if let c = content {
                            tts.start(paragraphs: c.paragraphs, from: 0, settings: ns)
                        }
                    }
                }
            }
        }
        .onDisappear {
            UIApplication.shared.isIdleTimerDisabled = false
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
                onSelect: { ch in Task { await loadChapter(ch, shouldResume: false) } }
            )
            .environment(\.kzTheme, theme)
        }
        .sheet(isPresented: $showSettings) {
            NovelSettingsStudioSheet()
                .environmentObject(preferences)
                .environmentObject(tts)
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

    private var topBar: some View {
        HStack(spacing: 10) {
            Button { dismiss() } label: {
                Image(systemName: "chevron.left")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundColor(textColor)
                    .frame(width: 34, height: 34)
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(detail.title)
                    .font(.system(size: 14, weight: .bold))
                    .foregroundColor(textColor)
                    .lineLimit(1)
                Text(currentChapter.title)
                    .font(.system(size: 11))
                    .foregroundColor(secTextColor)
                    .lineLimit(1)
            }
            Spacer()
            Button { showMusicSheet = true } label: {
                Image(systemName: music.state.isPlaying ? "music.note" : "headphones")
                    .foregroundColor(music.state.isPlaying ? theme.primary : textColor)
            }
            Button {
                if let c = content {
                    if tts.isSpeaking { tts.stop() }
                    else { tts.start(paragraphs: c.paragraphs, from: activeParagraph, settings: ns) }
                }
            } label: {
                Image(systemName: tts.isSpeaking ? "waveform.circle.fill" : "speaker.wave.2")
                    .foregroundColor(tts.isSpeaking ? theme.primary : textColor)
            }
            .padding(.horizontal, 6)
            Button { showSettings = true } label: {
                Image(systemName: "textformat.size")
                    .foregroundColor(textColor)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(surfaceColor.opacity(0.96))
    }

    private var bottomBar: some View {
        HStack(spacing: 14) {
            Button {
                if let p = prevChapter { Task { await loadChapter(p, shouldResume: false) } }
            } label: {
                Label("Trước", systemImage: "backward.end.fill")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(prevChapter == nil ? secTextColor.opacity(0.4) : textColor)
            }
            .disabled(prevChapter == nil)

            Spacer()

            Button { showChapterPicker = true } label: {
                Label("Chương", systemImage: "list.bullet")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(textColor)
                    .padding(.horizontal, 12).padding(.vertical, 6)
                    .background(bgColor.opacity(0.75))
                    .cornerRadius(10)
            }

            Spacer()

            Button {
                if let n = nextChapter { Task { await loadChapter(n, shouldResume: false) } }
            } label: {
                Label("Sau", systemImage: "forward.end.fill")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(nextChapter == nil ? secTextColor.opacity(0.4) : textColor)
            }
            .disabled(nextChapter == nil)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(surfaceColor.opacity(0.96))
    }

    private var ttsControlBar: some View {
        VStack(spacing: 6) {
            if let banner = tts.statusBanner {
                Text(banner)
                    .font(.system(size: 10))
                    .foregroundColor(.orange)
                    .lineLimit(1)
            }
            HStack(spacing: 14) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(tts.runningEngine == .edgeNeural ? "Edge AI • \(ns.ttsEdgeVoice.displayName)" : "Offline iOS")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundColor(theme.onSurface)
                    Text(tts.isSynthesizing ? "Đang tạo giọng…" : "Đoạn \(max(1, tts.activeParagraphIndex + 1)) / \(content?.paragraphs.count ?? 0)")
                        .font(.system(size: 10))
                        .foregroundColor(theme.onSurfaceVariant)
                }
                Spacer()
                Button { tts.prevParagraph() } label: {
                    Image(systemName: "backward.fill").foregroundColor(theme.onSurface)
                }
                Button { tts.togglePauseResume() } label: {
                    Image(systemName: tts.isPaused ? "play.circle.fill" : "pause.circle.fill")
                        .font(.system(size: 28))
                        .foregroundColor(theme.primary)
                }
                Button { tts.nextParagraph() } label: {
                    Image(systemName: "forward.fill").foregroundColor(theme.onSurface)
                }
                Button { tts.cycleSleepTimer() } label: {
                    Text(tts.sleepTimerMode == .off ? "Hẹn giờ" : tts.sleepTimerMode.shortLabel)
                        .font(.system(size: 10, weight: .bold))
                        .foregroundColor(tts.sleepTimerMode.isEnabled ? theme.primary : theme.onSurfaceVariant)
                }
                Button { tts.stop() } label: {
                    Image(systemName: "xmark.circle").foregroundColor(theme.error)
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(theme.surface)
        .cornerRadius(16)
        .shadow(color: Color.black.opacity(0.22), radius: 10, x: 0, y: 4)
    }

    private func loadChapter(_ chapter: ChapterItem, shouldResume: Bool) async {
        saveProgress()
        currentChapter = chapter
        isLoading = true
        errorMessage = nil
        content = nil
        activeParagraph = 0

        if let offline = downloads.loadOfflineNovelContent(mangaId: detail.id, chapterId: chapter.id) {
            content = offline
            if shouldResume, let h = library.historyEntry(for: detail.id), h.lastChapterId == chapter.id {
                activeParagraph = min(max(0, h.lastParagraphIndex), max(0, offline.paragraphs.count - 1))
            }
            isLoading = false
            return
        }

        do {
            let loaded = try await container.sourceRouter.fetchNovelChapterContent(chapterUrl: chapter.url, sourceType: sourceType)
            content = loaded
            if shouldResume, let h = library.historyEntry(for: detail.id), h.lastChapterId == chapter.id {
                activeParagraph = min(max(0, h.lastParagraphIndex), max(0, loaded.paragraphs.count - 1))
            }
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }

    private func saveProgress() {
        guard let c = content, !c.paragraphs.isEmpty else { return }
        library.saveNovelProgress(
            mangaId: detail.id,
            title: detail.title,
            url: detail.url,
            coverUrl: detail.coverUrl,
            chapter: currentChapter,
            paragraphIndex: activeParagraph,
            totalParagraphs: c.paragraphs.count,
            sourceType: sourceType
        )
    }
}

private struct NovelSettingsStudioSheet: View {
    enum StudioTab: String, CaseIterable, Identifiable {
        case display = "Hiển thị"
        case font = "Phông chữ"
        case voice = "Giọng đọc"
        var id: String { rawValue }
    }

    @EnvironmentObject private var preferences: PreferencesStore
    @EnvironmentObject private var tts: NovelTtsController
    @Environment(\.kzTheme) private var theme
    @Environment(\.dismiss) private var dismiss

    @State private var tab: StudioTab = .display
    @State private var showFontImporter = false
    @State private var importError: String?

    private var nsBinding: Binding<NovelReaderSettings> {
        Binding(
            get: { preferences.prefs.novelSettings },
            set: { val in preferences.update { $0.novelSettings = val } }
        )
    }

    var body: some View {
        NavigationView {
            VStack(spacing: 0) {
                Picker("Studio", selection: $tab) {
                    ForEach(StudioTab.allCases) { t in Text(t.rawValue).tag(t) }
                }
                .pickerStyle(.segmented)
                .padding(12)

                Form {
                    if tab == .display {
                        Section("Màu nền đọc") {
                            HStack(spacing: 10) {
                                ForEach(NovelReadingTheme.allCases) { rt in
                                    Button {
                                        nsBinding.wrappedValue.theme = rt
                                    } label: {
                                        VStack(spacing: 4) {
                                            RoundedRectangle(cornerRadius: 10)
                                                .fill(Color(hex: rt.backgroundColorHex))
                                                .frame(height: 44)
                                                .overlay(
                                                    RoundedRectangle(cornerRadius: 10)
                                                        .stroke(nsBinding.wrappedValue.theme == rt ? theme.primary : Color.gray.opacity(0.4), lineWidth: nsBinding.wrappedValue.theme == rt ? 2.5 : 1)
                                                )
                                                .overlay(Text("Aa").foregroundColor(Color(hex: rt.textColorHex)).font(.system(size: 14, weight: .bold)))
                                            Text(rt.label).font(.system(size: 10)).foregroundColor(theme.onSurface)
                                        }
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                        Section("Cỡ chữ & Bố cục") {
                            sliderRow("Cỡ chữ", value: nsBinding.fontSizeSp, range: 14...28, format: "%.1f pt")
                            sliderRow("Giãn dòng", value: nsBinding.lineHeightMultiplier, range: 1.25...2.2, format: "%.2fx")
                            sliderRow("Khoảng cách đoạn", value: nsBinding.paragraphSpacingDp, range: 6...28, format: "%.0f pt")
                            Picker("Lề hai bên", selection: nsBinding.marginPreset) {
                                ForEach(NovelMarginPreset.allCases) { m in Text(m.label).tag(m) }
                            }.pickerStyle(.segmented)
                        }
                    } else if tab == .font {
                        Section("Xem thử dấu Tiếng Việt") {
                            Text("\"Trăng sáng trên đỉnh núi, gió thu khẽ lay tán trúc.\" — Ắ Ặ Ế Ệ Ố Ộ Ớ Ợ Ứ Ự Đ đ")
                                .font(VietnameseFontManager.shared.font(for: nsBinding.wrappedValue, size: 17))
                                .padding(.vertical, 6)
                        }
                        Section("Phông chữ tích hợp (9 phông chuẩn Việt)") {
                            ForEach(NovelFontChoice.builtInChoices) { choice in
                                Button {
                                    nsBinding.wrappedValue.fontChoice = choice
                                } label: {
                                    HStack {
                                        VStack(alignment: .leading) {
                                            Text(choice.label)
                                                .font(VietnameseFontManager.shared.previewFont(choice: choice, size: 16))
                                                .foregroundColor(theme.onSurface)
                                            Text(choice.styleTag)
                                                .font(.system(size: 11))
                                                .foregroundColor(theme.onSurfaceVariant)
                                        }
                                        Spacer()
                                        if nsBinding.wrappedValue.fontChoice == choice {
                                            Image(systemName: "checkmark.circle.fill").foregroundColor(theme.primary)
                                        }
                                    }
                                }
                            }
                        }
                        Section("Phông tự nhập (.ttf, .otf)") {
                            Button {
                                showFontImporter = true
                            } label: {
                                Label("Nhập tệp phông chữ từ Tệp", systemImage: "plus.circle.fill")
                            }
                            if let err = importError {
                                Text(err).font(.system(size: 12)).foregroundColor(.red)
                            }
                            ForEach(nsBinding.wrappedValue.customFonts) { cf in
                                HStack {
                                    VStack(alignment: .leading) {
                                        Text(cf.displayName).font(.system(size: 14, weight: .semibold))
                                        Text("Chuẩn Tiếng Việt \(cf.vietnameseCoveragePercent)%")
                                            .font(.system(size: 11))
                                            .foregroundColor(cf.isFullyVietnameseSafe ? KZColorScheme.successGreen : .orange)
                                    }
                                    Spacer()
                                    if nsBinding.wrappedValue.fontChoice == .custom && nsBinding.wrappedValue.customFontId == cf.id {
                                        Image(systemName: "checkmark.circle.fill").foregroundColor(theme.primary)
                                    }
                                }
                                .contentShape(Rectangle())
                                .onTapGesture {
                                    nsBinding.wrappedValue.fontChoice = .custom
                                    nsBinding.wrappedValue.customFontId = cf.id
                                }
                            }
                        }
                    } else {
                        Section("Công cụ giọng đọc") {
                            Picker("Chế độ TTS", selection: nsBinding.ttsEngineMode) {
                                ForEach(NovelTtsEngineMode.allCases) { mode in
                                    Text(mode.label).tag(mode)
                                }
                            }.pickerStyle(.segmented)

                            if nsBinding.wrappedValue.ttsEngineMode == .edgeNeural {
                                Picker("Giọng Edge Neural", selection: nsBinding.ttsEdgeVoice) {
                                    ForEach(EdgeVietnameseVoicePreset.allCases) { v in
                                        Text("\(v.displayName) (\(v.genderLabel))").tag(v)
                                    }
                                }
                            } else if !tts.deviceVoices.isEmpty {
                                Picker("Giọng Offline iOS", selection: nsBinding.ttsDeviceVoiceId) {
                                    Text("Tự động chọn").tag("")
                                    ForEach(tts.deviceVoices) { v in
                                        Text("\(v.displayName) (\(v.isHighQuality ? "HD" : v.localeLabel))").tag(v.identifier)
                                    }
                                }
                            }

                            Picker("Phong cách kể", selection: nsBinding.ttsStorytellingStyle) {
                                ForEach(NovelStorytellingStyle.allCases) { s in
                                    Text(s.label).tag(s)
                                }
                            }
                        }

                        Section("Tùy chỉnh & Tự động") {
                            VStack(alignment: .leading) {
                                Text("Tốc độ đọc: \(String(format: "%.2fx", nsBinding.wrappedValue.ttsSpeed))")
                                    .font(.system(size: 13))
                                Slider(value: Binding(
                                    get: { Double(nsBinding.wrappedValue.ttsSpeed) },
                                    set: { nsBinding.wrappedValue.ttsSpeed = Float($0) }
                                ), in: 0.65...1.9, step: 0.05)
                            }
                            Toggle("Lọc ký tự rác & ngắt nghỉ lời thoại", isOn: nsBinding.ttsCleanAndDialoguePacing)
                            Toggle("Tự chuyển giọng Offline khi lỗi mạng", isOn: nsBinding.ttsAutoFallbackOffline)
                            Toggle("Tự động chuyển chương khi đọc hết", isOn: nsBinding.ttsAutoNextChapter)

                            Button {
                                Task { await tts.testVoicePreview(settings: nsBinding.wrappedValue) }
                            } label: {
                                Label("Kiểm tra & Nghe thử giọng đọc", systemImage: "play.circle")
                            }
                            if let diag = tts.diagnostic {
                                Text(diag.message)
                                    .font(.system(size: 12))
                                    .foregroundColor(diag.isSuccess ? KZColorScheme.successGreen : .orange)
                            }
                        }

                        Section("Bộ nhớ đệm âm thanh") {
                            HStack {
                                Text("Đã lưu (\(tts.cacheStats.fileCount) tệp)")
                                Spacer()
                                Text(tts.cacheStats.formattedSize).foregroundColor(.secondary)
                            }
                            Button("Xóa bộ nhớ đệm âm thanh") {
                                tts.clearAudioCache()
                            }
                            .foregroundColor(.red)
                        }
                    }
                }
            }
            .navigationTitle("Giao diện & Giọng đọc")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Xong") { dismiss() }
                }
            }
            .fileImporter(
                isPresented: $showFontImporter,
                allowedContentTypes: [UTType(filenameExtension: "ttf") ?? .font, UTType(filenameExtension: "otf") ?? .font],
                allowsMultipleSelection: false
            ) { result in
                switch result {
                case .success(let urls):
                    if let url = urls.first {
                        do {
                            let item = try VietnameseFontManager.shared.importFont(from: url)
                            nsBinding.wrappedValue.customFonts.append(item)
                            nsBinding.wrappedValue.customFontId = item.id
                            nsBinding.wrappedValue.fontChoice = .custom
                            importError = nil
                        } catch {
                            importError = error.localizedDescription
                        }
                    }
                case .failure(let err):
                    importError = err.localizedDescription
                }
            }
        }
        .navigationViewStyle(.stack)
    }

    private func sliderRow(_ title: String, value: Binding<Double>, range: ClosedRange<Double>, format: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(title).font(.system(size: 13))
                Spacer()
                Text(String(format: format, value.wrappedValue)).font(.system(size: 11, design: .monospaced)).foregroundColor(.secondary)
            }
            Slider(value: value, in: range)
        }
    }
}
