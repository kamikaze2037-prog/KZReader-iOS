import SwiftUI

@main
struct KZReaderApp: App {
    @StateObject private var container = AppContainer()
    @Environment(\.colorScheme) private var systemColorScheme

    var body: some Scene {
        WindowGroup {
            RootContainerView()
                .environmentObject(container)
                .environmentObject(container.preferences)
                .environmentObject(container.library)
                .environmentObject(container.downloadManager)
                .environmentObject(container.ttsController)
                .environmentObject(container.musicPlayer)
        }
    }
}

private struct RootContainerView: View {
    @EnvironmentObject private var preferences: PreferencesStore
    @Environment(\.colorScheme) private var systemScheme

    private var effectiveDark: Bool {
        switch preferences.prefs.themeMode {
        case .system: return systemScheme == .dark
        case .light: return false
        case .dark: return true
        }
    }

    private var resolvedScheme: KZColorScheme {
        KZColorScheme.resolve(
            palette: preferences.prefs.accentPalette,
            customHue: preferences.prefs.customAccentHue,
            isDark: effectiveDark
        )
    }

    private var preferredColorScheme: ColorScheme? {
        switch preferences.prefs.themeMode {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }

    var body: some View {
        ZStack {
            MainTabView()
                .environment(\.kzTheme, resolvedScheme)
                .accentColor(resolvedScheme.primary)
                .preferredColorScheme(preferredColorScheme)

            if preferences.prefs.nightBlueLightFilterEnabled {
                Color(hex: 0xFF3B10)
                    .opacity(min(0.65, max(0.05, preferences.prefs.nightBlueLightFilterIntensity * 0.55)))
                    .blendMode(.multiply)
                    .ignoresSafeArea()
                    .allowsHitTesting(false)
            }
        }
    }
}
