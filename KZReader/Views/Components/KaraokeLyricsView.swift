import SwiftUI

struct KaraokeLyricsSheet: View {
    @EnvironmentObject private var music: MusicPlayerService
    @EnvironmentObject private var preferences: PreferencesStore
    @Environment(\.kzTheme) private var theme
    @Environment(\.dismiss) private var dismiss

    private var activeIndex: Int {
        guard let lyrics = music.currentLyrics, lyrics.hasTimestamps else { return -1 }
        let adjustedMs = Int64(Double(music.state.positionMs) * preferences.prefs.karaokeSpeed) + preferences.prefs.karaokeOffsetMs
        var hit = -1
        for (idx, line) in lyrics.lines.enumerated() {
            if let s = line.startTimeMs, s <= adjustedMs {
                hit = idx
            }
        }
        return hit
    }

    var body: some View {
        NavigationView {
            ZStack {
                LinearGradient(
                    gradient: Gradient(colors: [Color(hex: 0x161922), Color(hex: 0x0B0C10)]),
                    startPoint: .top,
                    endPoint: .bottom
                )
                .ignoresSafeArea()

                VStack(spacing: 12) {
                    // Provider switcher strip
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(LyricsProviderType.allCases) { p in
                                let selected = preferences.prefs.karaokeProvider == p
                                Button {
                                    preferences.update { $0.karaokeProvider = p }
                                    if let track = music.state.currentTrack {
                                        Task { await music.loadLyrics(for: track, provider: p, forceRefresh: true) }
                                    }
                                } label: {
                                    Text(p.displayName)
                                        .font(.system(size: 12, weight: .semibold))
                                        .foregroundColor(selected ? .black : .white.opacity(0.8))
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 6)
                                        .background(selected ? Color.white : Color.white.opacity(0.12))
                                        .cornerRadius(14)
                                }
                            }
                        }
                        .padding(.horizontal, 16)
                    }

                    // Animation & Alignment quick controls
                    HStack(spacing: 10) {
                        Menu {
                            ForEach(KaraokeAnimationStyle.allCases) { s in
                                Button(s.label) { preferences.update { $0.karaokeAnimationStyle = s } }
                            }
                        } label: {
                            Label(preferences.prefs.karaokeAnimationStyle.label, systemImage: "sparkles")
                                .font(.system(size: 12))
                                .foregroundColor(.white.opacity(0.85))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(Color.white.opacity(0.12))
                                .cornerRadius(8)
                        }

                        Menu {
                            ForEach(KaraokeTextAlignment.allCases) { a in
                                Button(a.label) { preferences.update { $0.karaokeAlignment = a } }
                            }
                        } label: {
                            Label(preferences.prefs.karaokeAlignment.label, systemImage: "text.alignleft")
                                .font(.system(size: 12))
                                .foregroundColor(.white.opacity(0.85))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(Color.white.opacity(0.12))
                                .cornerRadius(8)
                        }

                        Spacer()
                        HStack(spacing: 6) {
                            Button("-0.5s") { preferences.update { $0.karaokeOffsetMs -= 500 } }
                                .font(.system(size: 11, weight: .bold))
                                .foregroundColor(.white)
                            Text("\(String(format: "%+.1fs", Double(preferences.prefs.karaokeOffsetMs) / 1000.0))")
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundColor(.white.opacity(0.8))
                            Button("+0.5s") { preferences.update { $0.karaokeOffsetMs += 500 } }
                                .font(.system(size: 11, weight: .bold))
                                .foregroundColor(.white)
                        }
                    }
                    .padding(.horizontal, 16)

                    // Synced lyrics body
                    if music.isLoadingLyrics {
                        Spacer()
                        ProgressView("Đang đồng bộ lời bài hát…")
                            .foregroundColor(.white)
                        Spacer()
                    } else if let lyrics = music.currentLyrics, !lyrics.isEmpty {
                        ScrollViewReader { proxy in
                            ScrollView {
                                LazyVStack(spacing: 14) {
                                    if !lyrics.contributor.isEmpty {
                                        Text("Nguồn lời: \(lyrics.contributor) • \(badgeText(lyrics.syncSource))")
                                            .font(.system(size: 11))
                                            .foregroundColor(.white.opacity(0.55))
                                            .padding(.bottom, 6)
                                    }
                                    ForEach(Array(lyrics.lines.enumerated()), id: \.offset) { idx, line in
                                        let isActive = idx == activeIndex
                                        Button {
                                            if let s = line.startTimeMs {
                                                music.seek(toMs: s)
                                            }
                                        } label: {
                                            Text(line.text)
                                                .font(.system(size: isActive ? 22 : 17, weight: isActive ? .bold : .medium))
                                                .foregroundColor(isActive ? .white : .white.opacity(0.42))
                                                .shadow(color: isActive && preferences.prefs.karaokeAnimationStyle == .appleGlow ? theme.primary.opacity(0.8) : .clear, radius: 10)
                                                .scaleEffect(isActive ? 1.03 : 1.0)
                                                .multilineTextAlignment(lineAlignment(for: line))
                                                .frame(maxWidth: .infinity, alignment: frameAlignment(for: line))
                                                .padding(.horizontal, 20)
                                                .animation(.easeOut(duration: 0.22), value: isActive)
                                        }
                                        .id(idx)
                                    }
                                }
                                .padding(.vertical, 36)
                            }
                            .onChange(of: activeIndex) { newIdx in
                                if newIdx >= 0 {
                                    withAnimation(.easeInOut(duration: 0.35)) {
                                        proxy.scrollTo(newIdx, anchor: .center)
                                    }
                                }
                            }
                        }
                    } else {
                        Spacer()
                        VStack(spacing: 10) {
                            Image(systemName: "text.bubble")
                                .font(.system(size: 38))
                                .foregroundColor(.white.opacity(0.35))
                            Text("Chưa tìm thấy lời cho bài hát này hoặc đây là nhạc không lời.")
                                .font(.system(size: 14))
                                .foregroundColor(.white.opacity(0.65))
                                .multilineTextAlignment(.center)
                                .padding(.horizontal, 30)
                        }
                        Spacer()
                    }
                }
                .padding(.top, 8)
            }
            .navigationTitle("Lời Karaoke")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Đóng") { dismiss() }
                        .foregroundColor(.white)
                }
            }
        }
        .navigationViewStyle(.stack)
    }

    private func badgeText(_ src: LyricsSyncSource) -> String {
        switch src {
        case .wordSynced: return "Từng từ"
        case .syncedLrc: return "Đồng bộ LRC"
        case .estimatedTiming: return "Nhịp thông minh"
        case .plainText: return "Lời tĩnh"
        }
    }

    private func lineAlignment(for line: LyricLine) -> TextAlignment {
        switch preferences.prefs.karaokeAlignment {
        case .left: return .leading
        case .center: return .center
        case .autoDuet: return line.vocalAgent == "v2" ? .trailing : .leading
        }
    }

    private func frameAlignment(for line: LyricLine) -> Alignment {
        switch preferences.prefs.karaokeAlignment {
        case .left: return .leading
        case .center: return .center
        case .autoDuet: return line.vocalAgent == "v2" ? .trailing : .leading
        }
    }
}
