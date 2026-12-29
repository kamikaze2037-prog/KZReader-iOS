import SwiftUI

struct SettingsScreen: View {
    @EnvironmentObject private var container: AppContainer
    @EnvironmentObject private var preferences: PreferencesStore
    @EnvironmentObject private var downloads: OfflineDownloadManager
    @EnvironmentObject private var tts: NovelTtsController
    @Environment(\.kzTheme) private var theme

    @State private var domainInputs: [ComicSourceType: String] = [:]
    @State private var testResults: [ComicSourceType: DomainTestResult] = [:]
    @State private var testingSource: ComicSourceType?
    @State private var cacheSizeText = "0 KB"
    @State private var downloadsSizeText = "0 KB"
    @State private var confirmClearDownloads = false

    var body: some View {
        NavigationView {
            Form {
                // Appearance
                Section("Giao diện") {
                    Picker("Chế độ màu", selection: Binding(
                        get: { preferences.prefs.themeMode },
                        set: { v in preferences.update { $0.themeMode = v } }
                    )) {
                        ForEach(ThemeMode.allCases) { m in Text(m.label).tag(m) }
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        Text("Màu nhấn (Accent)")
                            .font(.system(size: 13))
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 10) {
                                ForEach(AccentPalette.presets) { p in
                                    let tok = resolveAccentTokens(palette: p, customHue: preferences.prefs.customAccentHue, dark: theme.isDark)
                                    let selected = preferences.prefs.accentPalette == p
                                    Button {
                                        preferences.update { $0.accentPalette = p }
                                    } label: {
                                        Circle()
                                            .fill(tok.primary)
                                            .frame(width: 30, height: 30)
                                            .overlay(Circle().stroke(selected ? theme.onSurface : Color.clear, lineWidth: 2.5))
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                            .padding(.vertical, 2)
                        }
                        Toggle("Tự chọn tông màu (Hue)", isOn: Binding(
                            get: { preferences.prefs.accentPalette == .custom },
                            set: { on in preferences.update { $0.accentPalette = on ? .custom : .coral } }
                        ))
                        if preferences.prefs.accentPalette == .custom {
                            Slider(value: Binding(
                                get: { preferences.prefs.customAccentHue },
                                set: { v in preferences.update { $0.customAccentHue = v } }
                            ), in: 0...360)
                        }
                    }

                    Toggle("Bộ lọc ánh sáng xanh màu đỏ", isOn: Binding(
                        get: { preferences.prefs.nightBlueLightFilterEnabled },
                        set: { v in preferences.update { $0.nightBlueLightFilterEnabled = v } }
                    ))
                    if preferences.prefs.nightBlueLightFilterEnabled {
                        VStack(alignment: .leading) {
                            Text("Độ đậm lọc đỏ: \(Int(preferences.prefs.nightBlueLightFilterIntensity * 100))%")
                                .font(.system(size: 12)).foregroundColor(.secondary)
                            Slider(value: Binding(
                                get: { preferences.prefs.nightBlueLightFilterIntensity },
                                set: { v in preferences.update { $0.nightBlueLightFilterIntensity = v } }
                            ), in: 0.08...0.75)
                        }
                    }
                }

                // Reader Defaults
                Section("Trình đọc mặc định") {
                    Picker("Chế độ đọc", selection: Binding(
                        get: { preferences.prefs.defaultReadingMode },
                        set: { v in preferences.update { $0.defaultReadingMode = v } }
                    )) {
                        ForEach(ReadingMode.allCases) { m in Text(m.label).tag(m) }
                    }
                    Toggle("Giữ màn hình luôn sáng khi đọc", isOn: Binding(
                        get: { preferences.prefs.keepScreenOn },
                        set: { v in preferences.update { $0.keepScreenOn = v } }
                    ))
                }

                // Anti-block DoH
                Section("Vượt chặn nhà mạng (DNS-over-HTTPS)") {
                    Picker("Nhà cung cấp DoH", selection: Binding(
                        get: { preferences.prefs.dohProvider },
                        set: { v in preferences.update { $0.dohProvider = v } }
                    )) {
                        ForEach(DnsOverHttpsProvider.allCases) { p in Text(p.label).tag(p) }
                    }
                    Text(preferences.prefs.dohProvider.descriptionText)
                        .font(.system(size: 12))
                        .foregroundColor(.secondary)
                }

                // Sources & Domains
                Section("Nguồn truyện & Tên miền dự phòng") {
                    ForEach(ComicSourceType.allCases) { src in
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Text(src.displayName).font(.system(size: 14, weight: .bold))
                                Spacer()
                                if preferences.prefs.activeSource == src {
                                    Text("Đang dùng")
                                        .font(.system(size: 10, weight: .bold))
                                        .foregroundColor(theme.onPrimary)
                                        .padding(.horizontal, 6).padding(.vertical, 2)
                                        .background(theme.primary)
                                        .cornerRadius(5)
                                } else {
                                    Button("Chọn dùng") {
                                        preferences.switchSource(src)
                                    }
                                    .font(.system(size: 12, weight: .semibold))
                                }
                            }

                            TextField("https://...", text: Binding(
                                get: { domainInputs[src] ?? preferences.prefs.baseUrl(for: src) },
                                set: { domainInputs[src] = $0 }
                            ))
                            .font(.system(size: 12, design: .monospaced))
                            .textInputAutocapitalization(.never)
                            .disableAutocorrection(true)

                            HStack(spacing: 10) {
                                Button("Lưu tên miền") {
                                    let val = domainInputs[src] ?? preferences.prefs.baseUrl(for: src)
                                    preferences.update { $0.setBaseUrl(val, for: src) }
                                    domainInputs[src] = preferences.prefs.baseUrl(for: src)
                                }
                                .buttonStyle(.bordered)
                                .font(.system(size: 12))

                                Button {
                                    Task { await testDomain(src) }
                                } label: {
                                    if testingSource == src {
                                        ProgressView().scaleEffect(0.75)
                                    } else {
                                        Text("Kiểm tra")
                                    }
                                }
                                .buttonStyle(.borderedProminent)
                                .font(.system(size: 12))
                            }

                            if let res = testResults[src] {
                                Text(res.message)
                                    .font(.system(size: 11))
                                    .foregroundColor(res.success ? KZColorScheme.successGreen : theme.error)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                }

                // Storage
                Section("Bộ nhớ & Dữ liệu") {
                    HStack {
                        Text("Bộ nhớ đệm ảnh")
                        Spacer()
                        Text(cacheSizeText).foregroundColor(.secondary)
                    }
                    Button("Xóa bộ nhớ đệm ảnh") {
                        ImageLoader.shared.clearCache()
                        refreshSizes()
                    }
                    .foregroundColor(.orange)

                    HStack {
                        Text("Truyện đã tải ngoại tuyến")
                        Spacer()
                        Text(downloadsSizeText).foregroundColor(.secondary)
                    }
                    Button("Xóa toàn bộ truyện đã tải") {
                        confirmClearDownloads = true
                    }
                    .foregroundColor(.red)
                    .confirmationDialog("Xóa toàn bộ chương đã tải?", isPresented: $confirmClearDownloads, titleVisibility: .visible) {
                        Button("Xóa tất cả", role: .destructive) {
                            downloads.clearAllDownloads()
                            refreshSizes()
                        }
                        Button("Hủy", role: .cancel) {}
                    }

                    Button("Xóa bộ nhớ đệm giọng đọc TTS (\(tts.cacheStats.formattedSize))") {
                        tts.clearAudioCache()
                    }
                    .foregroundColor(.orange)
                }

                // About
                Section("Thông tin ứng dụng") {
                    HStack {
                        Text("Phiên bản")
                        Spacer()
                        Text("1.0.0 (iOS 15.0+ / iPhone 7)").foregroundColor(.secondary)
                    }
                    HStack {
                        Text("Phát triển bởi")
                        Spacer()
                        Text("Kamikaze Aizen aka KZ").fontWeight(.semibold)
                    }
                    Link(destination: URL(string: "https://t.me/kamikazeaizenontop")!) {
                        HStack {
                            Text("Liên hệ qua Telegram")
                            Spacer()
                            Text("@kamikazeaizenontop").foregroundColor(theme.primary)
                        }
                    }
                }
            }
            .navigationTitle("Cài đặt")
            .navigationBarTitleDisplayMode(.inline)
            .onAppear {
                refreshSizes()
                for src in ComicSourceType.allCases {
                    domainInputs[src] = preferences.prefs.baseUrl(for: src)
                }
            }
        }
        .navigationViewStyle(.stack)
    }

    private func testDomain(_ src: ComicSourceType) async {
        testingSource = src
        let url = domainInputs[src] ?? preferences.prefs.baseUrl(for: src)
        let res = await container.sourceRouter.testDomain(sourceType: src, domainUrl: url)
        testResults[src] = res
        testingSource = nil
    }

    private func refreshSizes() {
        cacheSizeText = StringUtils.formatBytes(ImageLoader.shared.diskCacheSizeBytes())
        downloadsSizeText = StringUtils.formatBytes(downloads.totalDownloadsSizeBytes())
    }
}
