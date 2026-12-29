import SwiftUI

struct MiniMusicPlayerBar: View {
    @EnvironmentObject private var music: MusicPlayerService
    @Environment(\.kzTheme) private var theme

    var body: some View {
        if let track = music.state.currentTrack, music.showMiniPlayer {
            VStack(spacing: 0) {
                GeometryReader { geo in
                    Rectangle()
                        .fill(theme.primary)
                        .frame(width: geo.size.width * music.state.progressFraction, height: 2)
                }
                .frame(height: 2)

                HStack(spacing: 10) {
                    RemoteImageView(
                        url: track.artworkUrl,
                        maxPixelSize: 120,
                        contentMode: .fill,
                        placeholderAsset: "MusicDefaultCover"
                    )
                    .frame(width: 40, height: 40)
                    .cornerRadius(8)
                    .clipped()

                    VStack(alignment: .leading, spacing: 2) {
                        Text(track.title)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundColor(theme.onSurface)
                            .lineLimit(1)
                        Text(music.state.isPreparing ? "Đang kết nối…" : track.artist)
                            .font(.system(size: 11))
                            .foregroundColor(theme.onSurfaceVariant)
                            .lineLimit(1)
                    }
                    Spacer()

                    Button { music.togglePlayPause() } label: {
                        Image(systemName: music.state.isPlaying ? "pause.fill" : "play.fill")
                            .font(.system(size: 18))
                            .foregroundColor(theme.primary)
                            .frame(width: 34, height: 34)
                    }
                    Button { music.nextTrack() } label: {
                        Image(systemName: "forward.end.fill")
                            .font(.system(size: 15))
                            .foregroundColor(theme.onSurface)
                            .frame(width: 30, height: 34)
                    }
                    Button { music.dismissMiniPlayer() } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundColor(theme.onSurfaceVariant)
                            .frame(width: 26, height: 34)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .contentShape(Rectangle())
                .onTapGesture {
                    music.showFullPlayer = true
                }
            }
            .background(theme.surface)
            .cornerRadius(14)
            .shadow(color: Color.black.opacity(0.14), radius: 8, x: 0, y: 3)
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(theme.outlineVariant, lineWidth: 1))
            .padding(.horizontal, 10)
            .padding(.bottom, 4)
        }
    }
}

struct FullMusicPlayerSheet: View {
    @EnvironmentObject private var music: MusicPlayerService
    @EnvironmentObject private var library: LocalLibraryStore
    @EnvironmentObject private var preferences: PreferencesStore
    @Environment(\.kzTheme) private var theme
    @Environment(\.dismiss) private var dismiss

    @State private var showSleepMenu = false
    @State private var isDraggingSeek = false
    @State private var seekSliderValue: Double = 0

    var body: some View {
        NavigationView {
            ScrollView {
                VStack(spacing: 20) {
                    if let track = music.state.currentTrack {
                        RemoteImageView(
                            url: track.artworkUrl,
                            maxPixelSize: 600,
                            contentMode: .fill,
                            placeholderAsset: "MusicDefaultCover"
                        )
                        .frame(width: 230, height: 230)
                        .cornerRadius(20)
                        .shadow(color: Color.black.opacity(0.22), radius: 14, x: 0, y: 8)
                        .padding(.top, 12)

                        VStack(spacing: 4) {
                            Text(track.title)
                                .font(.system(size: 20, weight: .bold))
                                .foregroundColor(theme.onSurface)
                                .multilineTextAlignment(.center)
                            Text(track.artist)
                                .font(.system(size: 14))
                                .foregroundColor(theme.onSurfaceVariant)
                            if let err = music.state.errorMessage {
                                Text(err)
                                    .font(.system(size: 12))
                                    .foregroundColor(theme.error)
                                    .padding(.top, 4)
                            }
                        }
                        .padding(.horizontal, 20)

                        // Progress scrubber
                        VStack(spacing: 4) {
                            Slider(
                                value: Binding(
                                    get: { isDraggingSeek ? seekSliderValue : music.state.progressFraction },
                                    set: { val in
                                        isDraggingSeek = true
                                        seekSliderValue = val
                                    }
                                ),
                                in: 0...1,
                                onEditingChanged: { editing in
                                    if !editing {
                                        let target = Int64(seekSliderValue * Double(max(1, music.state.durationMs)))
                                        music.seek(toMs: target)
                                        isDraggingSeek = false
                                    }
                                }
                            )
                            HStack {
                                Text(formatDurationMs(music.state.positionMs))
                                Spacer()
                                Text(formatDurationMs(music.state.durationMs))
                            }
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundColor(theme.onSurfaceVariant)
                        }
                        .padding(.horizontal, 24)

                        // Primary controls
                        HStack(spacing: 26) {
                            Button { music.toggleShuffle() } label: {
                                Image(systemName: "shuffle")
                                    .font(.system(size: 18))
                                    .foregroundColor(music.state.isShuffleEnabled ? theme.primary : theme.onSurfaceVariant)
                            }
                            Button { music.prevTrack() } label: {
                                Image(systemName: "backward.fill")
                                    .font(.system(size: 26))
                                    .foregroundColor(theme.onSurface)
                            }
                            Button { music.togglePlayPause() } label: {
                                Image(systemName: music.state.isPlaying ? "pause.circle.fill" : "play.circle.fill")
                                    .font(.system(size: 62))
                                    .foregroundColor(theme.primary)
                            }
                            Button { music.nextTrack() } label: {
                                Image(systemName: "forward.fill")
                                    .font(.system(size: 26))
                                    .foregroundColor(theme.onSurface)
                            }
                            Button { music.cycleRepeatMode() } label: {
                                Image(systemName: music.state.repeatMode == .one ? "repeat.1" : "repeat")
                                    .font(.system(size: 18))
                                    .foregroundColor(music.state.repeatMode == .off ? theme.onSurfaceVariant : theme.primary)
                            }
                        }

                        // Volume
                        HStack(spacing: 10) {
                            Image(systemName: "speaker.fill").foregroundColor(theme.onSurfaceVariant)
                            Slider(value: Binding(
                                get: { Double(music.state.volume) },
                                set: { music.setVolume(Float($0)) }
                            ), in: 0...1)
                            Image(systemName: "speaker.wave.3.fill").foregroundColor(theme.onSurfaceVariant)
                        }
                        .padding(.horizontal, 24)

                        // Quick action pills
                        HStack(spacing: 14) {
                            Button {
                                library.toggleFavoriteTrack(track)
                            } label: {
                                let fav = library.isFavoriteTrack(track)
                                Label(fav ? "Đã thích" : "Thích", systemImage: fav ? "heart.fill" : "heart")
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundColor(fav ? .red : theme.onSurface)
                                    .padding(.horizontal, 12).padding(.vertical, 8)
                                    .background(theme.surfaceVariant).cornerRadius(12)
                            }
                            Button {
                                music.showKaraokeOverlay = true
                            } label: {
                                Label("Karaoke", systemImage: "music.mic")
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundColor(theme.onSurface)
                                    .padding(.horizontal, 12).padding(.vertical, 8)
                                    .background(theme.surfaceVariant).cornerRadius(12)
                            }
                            Button {
                                showSleepMenu = true
                            } label: {
                                let label = music.state.sleepTimerRemainingMs.map { "\(max(1, Int($0 / 60000)))p" } ?? "Hẹn giờ"
                                Label(label, systemImage: "timer")
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundColor(music.state.sleepTimerRemainingMs != nil ? theme.primary : theme.onSurface)
                                    .padding(.horizontal, 12).padding(.vertical, 8)
                                    .background(theme.surfaceVariant).cornerRadius(12)
                            }
                            .confirmationDialog("Hẹn giờ dừng nhạc", isPresented: $showSleepMenu, titleVisibility: .visible) {
                                Button("Tắt") { music.setSleepTimer(minutes: nil) }
                                Button("15 phút") { music.setSleepTimer(minutes: 15) }
                                Button("30 phút") { music.setSleepTimer(minutes: 30) }
                                Button("45 phút") { music.setSleepTimer(minutes: 45) }
                                Button("60 phút") { music.setSleepTimer(minutes: 60) }
                                Button("Hủy", role: .cancel) {}
                            }
                        }
                        .padding(.bottom, 24)
                    } else {
                        Text("Chưa chọn bài hát nào.")
                            .foregroundColor(theme.onSurfaceVariant)
                            .padding(.top, 80)
                    }
                }
            }
            .background(theme.background.ignoresSafeArea())
            .navigationTitle(music.state.activeChannel == .online ? "NhacCuaTui" : "Nhạc trên máy")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Thu gọn") { dismiss() }
                }
            }
            .sheet(isPresented: $music.showKaraokeOverlay) {
                KaraokeLyricsSheet()
                    .environmentObject(music)
                    .environmentObject(preferences)
                    .environment(\.kzTheme, theme)
            }
        }
        .navigationViewStyle(.stack)
    }
}
