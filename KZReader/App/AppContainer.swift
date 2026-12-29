import Foundation
import Combine

@MainActor
final class AppContainer: ObservableObject {
    let preferences: PreferencesStore
    let library: LocalLibraryStore
    let dohResolver: DohDnsResolver
    let sourceRouter: MangaSourceRouter
    let downloadManager: OfflineDownloadManager
    let ttsController: NovelTtsController
    let nctSource: NhacCuaTuiSource
    let lyricsAggregator: MochyLyricsAggregator
    let musicPlayer: MusicPlayerService

    private var cancellables = Set<AnyCancellable>()

    init() {
        let prefs = PreferencesStore()
        let lib = LocalLibraryStore()
        let doh = DohDnsResolver(initialProvider: prefs.prefs.dohProvider)
        let router = MangaSourceRouter(dohResolver: doh, prefs: prefs.prefs)
        let downloads = OfflineDownloadManager(library: lib, sourceRouter: router)
        let tts = NovelTtsController()
        let nct = NhacCuaTuiSource()
        let lyrics = MochyLyricsAggregator(nctSource: nct)
        let music = MusicPlayerService(nctSource: nct, lyricsAggregator: lyrics, library: lib, prefs: prefs)

        self.preferences = prefs
        self.library = lib
        self.dohResolver = doh
        self.sourceRouter = router
        self.downloadManager = downloads
        self.ttsController = tts
        self.nctSource = nct
        self.lyricsAggregator = lyrics
        self.musicPlayer = music

        prefs.$prefs
            .sink { [weak self] updated in
                self?.dohResolver.setProvider(updated.dohProvider)
                self?.sourceRouter.sync(with: updated)
                self?.ttsController.updateSettings(updated.novelSettings)
            }
            .store(in: &cancellables)
    }
}
