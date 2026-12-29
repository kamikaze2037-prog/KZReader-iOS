import Foundation
import AVFoundation
import MediaPlayer
import Combine

@MainActor
final class MusicPlayerService: ObservableObject {
    @Published var state = MusicPlaybackState()
    @Published var showMiniPlayer = true
    @Published var showFullPlayer = false
    @Published var showKaraokeOverlay = false
    @Published var showQueueSheet = false
    @Published var currentLyrics: SongLyrics?
    @Published var isLoadingLyrics = false

    private let nctSource: NhacCuaTuiSource
    private let lyricsAggregator: MochyLyricsAggregator
    private let library: LocalLibraryStore
    private let prefs: PreferencesStore

    private var player: AVPlayer?
    private var timeObserver: Any?
    private var endObserver: NSObjectProtocol?
    private var sleepTimerTask: Task<Void, Never>?
    private var sleepDeadline: Date?

    init(
        nctSource: NhacCuaTuiSource,
        lyricsAggregator: MochyLyricsAggregator,
        library: LocalLibraryStore,
        prefs: PreferencesStore
    ) {
        self.nctSource = nctSource
        self.lyricsAggregator = lyricsAggregator
        self.library = library
        self.prefs = prefs

        state.onlineQueue = library.onlineMusicQueue
        state.localQueue = library.localMusicTracks
        state.volume = prefs.prefs.musicVolume
        state.repeatMode = prefs.prefs.musicRepeatMode
        state.isShuffleEnabled = prefs.prefs.musicShuffleEnabled

        configureAudioSession()
        configureRemoteCommands()
    }

    private func configureAudioSession() {
        do {
            try AVAudioSession.sharedInstance().setCategory(.playback, mode: .default, options: [])
            try AVAudioSession.sharedInstance().setActive(true)
        } catch {
            // Best effort
        }
    }

    private func configureRemoteCommands() {
        let cc = MPRemoteCommandCenter.shared()
        cc.playCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.resume() }
            return .success
        }
        cc.pauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.pause() }
            return .success
        }
        cc.togglePlayPauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.togglePlayPause() }
            return .success
        }
        cc.nextTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.nextTrack() }
            return .success
        }
        cc.previousTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.prevTrack() }
            return .success
        }
        cc.changePlaybackPositionCommand.addTarget { [weak self] event in
            if let e = event as? MPChangePlaybackPositionCommandEvent {
                Task { @MainActor in self?.seek(toMs: Int64(e.positionTime * 1000)) }
                return .success
            }
            return .commandFailed
        }
    }

    // MARK: - Playback
    func playOnlineTrack(_ track: LocalAudioTrack, queue: [LocalAudioTrack]) {
        let list = queue.isEmpty ? [track] : queue
        state.activeChannel = .online
        state.onlineQueue = list
        state.onlineIndex = list.firstIndex(where: { $0.uri == track.uri }) ?? 0
        library.saveOnlineMusicQueue(list)
        showMiniPlayer = true
        loadAndPlay(track)
    }

    func playLocalTrack(_ track: LocalAudioTrack, queue: [LocalAudioTrack]) {
        let list = queue.isEmpty ? [track] : queue
        state.activeChannel = .local
        state.localQueue = list
        state.localIndex = list.firstIndex(where: { $0.uri == track.uri }) ?? 0
        library.saveLocalMusicTracks(list)
        showMiniPlayer = true
        loadAndPlay(track)
    }

    func enqueueOnlineTrack(_ track: LocalAudioTrack) {
        if !state.onlineQueue.contains(where: { $0.uri == track.uri }) {
            state.onlineQueue.append(track)
            library.saveOnlineMusicQueue(state.onlineQueue)
        }
    }

    func addLocalFiles(urls: [URL]) {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let musicDir = docs.appendingPathComponent("LocalMusic", isDirectory: true)
        try? FileManager.default.createDirectory(at: musicDir, withIntermediateDirectories: true)

        var added: [LocalAudioTrack] = []
        for src in urls {
            let scoped = src.startAccessingSecurityScopedResource()
            defer { if scoped { src.stopAccessingSecurityScopedResource() } }
            let fname = src.lastPathComponent
            let dest = musicDir.appendingPathComponent(fname)
            if !FileManager.default.fileExists(atPath: dest.path) {
                try? FileManager.default.copyItem(at: src, to: dest)
            }
            let asset = AVURLAsset(url: dest)
            let durSec = CMTimeGetSeconds(asset.duration)
            let durMs = durSec.isFinite && durSec > 0 ? Int64(durSec * 1000) : 0
            let title = dest.deletingPathExtension().lastPathComponent
            let track = LocalAudioTrack(uri: dest.absoluteString, title: title, artist: "Tệp trên máy", durationMs: durMs, addedAt: StringUtils.nowMs(), sourceType: .local)
            if !state.localQueue.contains(where: { $0.uri == track.uri }) {
                added.append(track)
            }
        }
        if !added.isEmpty {
            state.localQueue.append(contentsOf: added)
            library.saveLocalMusicTracks(state.localQueue)
            if state.currentTrack == nil, let first = added.first {
                playLocalTrack(first, queue: state.localQueue)
            }
        }
    }

    func removeTrack(at index: Int, channel: MusicPlaybackChannel) {
        if channel == .online {
            guard state.onlineQueue.indices.contains(index) else { return }
            state.onlineQueue.remove(at: index)
            if state.onlineIndex >= state.onlineQueue.count { state.onlineIndex = state.onlineQueue.count - 1 }
            library.saveOnlineMusicQueue(state.onlineQueue)
        } else {
            guard state.localQueue.indices.contains(index) else { return }
            state.localQueue.remove(at: index)
            if state.localIndex >= state.localQueue.count { state.localIndex = state.localQueue.count - 1 }
            library.saveLocalMusicTracks(state.localQueue)
        }
    }

    func clearQueue(channel: MusicPlaybackChannel) {
        if channel == .online {
            state.onlineQueue.removeAll(); state.onlineIndex = -1
            library.saveOnlineMusicQueue([])
        } else {
            state.localQueue.removeAll(); state.localIndex = -1
            library.saveLocalMusicTracks([])
        }
        if state.activeChannel == channel {
            stopPlayer()
        }
    }

    private func loadAndPlay(_ track: LocalAudioTrack) {
        stopPlayer()
        state.isPreparing = true
        state.errorMessage = nil
        state.positionMs = 0
        state.durationMs = track.durationMs
        currentLyrics = nil

        Task { [weak self] in
            guard let self = self else { return }
            let item: AVPlayerItem
            if track.isOnline {
                let resolved = await self.nctSource.resolveStreamUrl(songKey: track.effectiveRemoteKey, pageUrl: track.pageUrl)
                guard !resolved.streamUrl.isEmpty, let streamURL = URL(string: resolved.streamUrl) else {
                    self.state.isPreparing = false
                    self.state.isPlaying = false
                    self.state.errorMessage = resolved.errorReason ?? "Không phát được bài hát này."
                    return
                }
                if resolved.durationMs > 0 { self.state.durationMs = resolved.durationMs }
                let asset = AVURLAsset(url: streamURL, options: ["AVURLAssetHTTPHeaderFieldsKey": resolved.headers])
                item = AVPlayerItem(asset: asset)
            } else {
                guard let fileURL = URL(string: track.uri) else {
                    self.state.isPreparing = false
                    self.state.errorMessage = "Không mở được tệp nhạc."
                    return
                }
                item = AVPlayerItem(url: fileURL)
            }

            let avPlayer = AVPlayer(playerItem: item)
            avPlayer.volume = self.state.volume
            self.player = avPlayer
            self.attachObservers(to: avPlayer, item: item)
            avPlayer.play()
            self.state.isPreparing = false
            self.state.isPlaying = true
            self.updateNowPlaying(track: track)
            await self.loadLyrics(for: track, provider: self.prefs.prefs.karaokeProvider)
        }
    }

    private func attachObservers(to avPlayer: AVPlayer, item: AVPlayerItem) {
        let interval = CMTime(seconds: 0.25, preferredTimescale: 600)
        timeObserver = avPlayer.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak self] time in
            guard let self = self else { return }
            let sec = CMTimeGetSeconds(time)
            if sec.isFinite && sec >= 0 {
                self.state.positionMs = Int64(sec * 1000)
            }
            let dur = item.asset.duration.seconds
            if dur.isFinite && dur > 0 {
                self.state.durationMs = Int64(dur * 1000)
            }
            if let track = self.state.currentTrack {
                self.updateNowPlaying(track: track)
            }
        }
        endObserver = NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: item, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.handleTrackEnded() }
        }
    }

    private func handleTrackEnded() {
        switch state.repeatMode {
        case .one:
            seek(toMs: 0)
            player?.play()
        case .all:
            nextTrack()
        case .off:
            let idx = state.currentIndex
            if idx + 1 < state.playlist.count { nextTrack() }
            else { pause() }
        }
    }

    func togglePlayPause() {
        if state.isPlaying { pause() } else { resume() }
    }

    func pause() {
        player?.pause()
        state.isPlaying = false
        if let t = state.currentTrack { updateNowPlaying(track: t) }
    }

    func resume() {
        if player == nil, let t = state.currentTrack {
            loadAndPlay(t)
            return
        }
        player?.play()
        state.isPlaying = true
        if let t = state.currentTrack { updateNowPlaying(track: t) }
    }

    func nextTrack() {
        let list = state.playlist
        guard !list.isEmpty else { return }
        let nextIdx: Int
        if state.isShuffleEnabled && list.count > 1 {
            var r = Int.random(in: 0..<list.count)
            if r == state.currentIndex { r = (r + 1) % list.count }
            nextIdx = r
        } else {
            nextIdx = (state.currentIndex + 1) % list.count
        }
        if state.activeChannel == .online { state.onlineIndex = nextIdx } else { state.localIndex = nextIdx }
        loadAndPlay(list[nextIdx])
    }

    func prevTrack() {
        if state.positionMs > 4000 {
            seek(toMs: 0); return
        }
        let list = state.playlist
        guard !list.isEmpty else { return }
        let prevIdx = (state.currentIndex - 1 + list.count) % list.count
        if state.activeChannel == .online { state.onlineIndex = prevIdx } else { state.localIndex = prevIdx }
        loadAndPlay(list[prevIdx])
    }

    func seek(toMs ms: Int64) {
        let clamped = max(0, min(max(state.durationMs, ms), ms))
        let cm = CMTime(seconds: Double(clamped) / 1000.0, preferredTimescale: 600)
        player?.seek(to: cm)
        state.positionMs = clamped
    }

    func setVolume(_ vol: Float) {
        let v = max(0, min(1, vol))
        state.volume = v
        player?.volume = v
        prefs.update { $0.musicVolume = v }
    }

    func cycleRepeatMode() {
        state.repeatMode = state.repeatMode.next()
        prefs.update { $0.musicRepeatMode = state.repeatMode }
    }

    func toggleShuffle() {
        state.isShuffleEnabled.toggle()
        prefs.update { $0.musicShuffleEnabled = state.isShuffleEnabled }
    }

    func setSleepTimer(minutes: Int?) {
        sleepTimerTask?.cancel(); sleepTimerTask = nil
        guard let mins = minutes, mins > 0 else {
            sleepDeadline = nil; state.sleepTimerRemainingMs = nil; return
        }
        sleepDeadline = Date().addingTimeInterval(Double(mins * 60))
        sleepTimerTask = Task { [weak self] in
            while let self = self, !Task.isCancelled, let dl = self.sleepDeadline {
                let rem = dl.timeIntervalSinceNow
                if rem <= 0 {
                    self.pause()
                    self.sleepDeadline = nil
                    self.state.sleepTimerRemainingMs = nil
                    return
                }
                self.state.sleepTimerRemainingMs = Int64(rem * 1000)
                try? await Task.sleep(nanoseconds: 1_000_000_000)
            }
        }
    }

    func loadLyrics(for track: LocalAudioTrack, provider: LyricsProviderType, forceRefresh: Bool = false) async {
        isLoadingLyrics = true
        let result = await lyricsAggregator.fetchLyrics(track: track, provider: provider, fallbackDurationMs: state.durationMs, forceRefresh: forceRefresh)
        if state.currentTrack?.uri == track.uri {
            currentLyrics = result
        }
        isLoadingLyrics = false
    }

    func dismissMiniPlayer() {
        showMiniPlayer = false
        pause()
    }

    private func stopPlayer() {
        if let obs = timeObserver {
            player?.removeTimeObserver(obs)
            timeObserver = nil
        }
        if let end = endObserver {
            NotificationCenter.default.removeObserver(end)
            endObserver = nil
        }
        player?.pause()
        player = nil
        state.isPlaying = false
    }

    private func updateNowPlaying(track: LocalAudioTrack) {
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: track.title,
            MPMediaItemPropertyArtist: track.artist,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: Double(state.positionMs) / 1000.0,
            MPMediaItemPropertyPlaybackDuration: Double(max(state.durationMs, 1000)) / 1000.0,
            MPNowPlayingInfoPropertyPlaybackRate: state.isPlaying ? 1.0 : 0.0
        ]
        if let img = UIImage(named: "MusicDefaultCover") {
            info[MPMediaItemPropertyArtwork] = MPMediaItemArtwork(boundsSize: img.size) { _ in img }
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }
}
