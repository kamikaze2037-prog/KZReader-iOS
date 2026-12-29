import SwiftUI

enum MainTab: Int, CaseIterable {
    case home = 0
    case browse = 1
    case music = 2
    case library = 3
    case settings = 4

    var title: String {
        switch self {
        case .home: return "Khám phá"
        case .browse: return "Tìm kiếm"
        case .music: return "Nhạc"
        case .library: return "Tủ truyện"
        case .settings: return "Cài đặt"
        }
    }

    var icon: String {
        switch self {
        case .home: return "books.vertical"
        case .browse: return "magnifyingglass"
        case .music: return "music.note.list"
        case .library: return "bookmark"
        case .settings: return "gearshape"
        }
    }
}

struct MainTabView: View {
    @EnvironmentObject private var preferences: PreferencesStore
    @EnvironmentObject private var library: LocalLibraryStore
    @EnvironmentObject private var music: MusicPlayerService
    @Environment(\.kzTheme) private var theme

    @State private var selectedTab: MainTab = .home
    @State private var showSourceSwitcher = false

    var body: some View {
        ZStack(alignment: .bottom) {
            TabView(selection: $selectedTab) {
                HomeScreen(onOpenSourceSwitcher: { showSourceSwitcher = true })
                    .tabItem {
                        Label(MainTab.home.title, systemImage: MainTab.home.icon)
                    }
                    .tag(MainTab.home)

                BrowseScreen(onOpenSourceSwitcher: { showSourceSwitcher = true })
                    .tabItem {
                        Label(MainTab.browse.title, systemImage: MainTab.browse.icon)
                    }
                    .tag(MainTab.browse)

                MusicScreen()
                    .tabItem {
                        Label(MainTab.music.title, systemImage: MainTab.music.icon)
                    }
                    .tag(MainTab.music)

                LibraryScreen()
                    .tabItem {
                        Label(MainTab.library.title, systemImage: MainTab.library.icon)
                    }
                    .tag(MainTab.library)

                SettingsScreen()
                    .tabItem {
                        Label(MainTab.settings.title, systemImage: MainTab.settings.icon)
                    }
                    .tag(MainTab.settings)
            }

            if music.state.currentTrack != nil && music.showMiniPlayer && selectedTab != .music {
                MiniMusicPlayerBar()
                    .padding(.bottom, 52)
            }
        }
        .sheet(isPresented: $showSourceSwitcher) {
            SourceSwitcherSheet()
                .environmentObject(preferences)
                .environment(\.kzTheme, theme)
        }
        .sheet(isPresented: $music.showFullPlayer) {
            FullMusicPlayerSheet()
                .environmentObject(music)
                .environmentObject(library)
                .environmentObject(preferences)
                .environment(\.kzTheme, theme)
        }
    }
}
