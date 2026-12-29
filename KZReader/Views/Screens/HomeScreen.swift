import SwiftUI

struct HomeScreen: View {
    let onOpenSourceSwitcher: () -> Void

    @EnvironmentObject private var container: AppContainer
    @EnvironmentObject private var preferences: PreferencesStore
    @Environment(\.kzTheme) private var theme

    @State private var featured: [MangaSummary] = []
    @State private var latest: [MangaSummary] = []
    @State private var rankings: [MangaSummary] = []
    @State private var selectedPeriod: RankingPeriod = .day
    @State private var latestPage = 1
    @State private var isLoading = false
    @State private var isLoadingMore = false
    @State private var errorMessage: String?
    @State private var isPickingRandom = false
    @State private var randomTarget: MangaSummary?
    @State private var showRandomDetail = false

    private let gridColumns = [
        GridItem(.flexible(), spacing: 10),
        GridItem(.flexible(), spacing: 10),
        GridItem(.flexible(), spacing: 10)
    ]

    var body: some View {
        NavigationView {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    // Source badge & Random picker bar
                    HStack(spacing: 8) {
                        Button(action: onOpenSourceSwitcher) {
                            HStack(spacing: 6) {
                                Image(systemName: preferences.prefs.activeSource.isNovel ? "book.closed.fill" : "photo.stack.fill")
                                    .font(.system(size: 12))
                                Text(preferences.prefs.activeSource.shortBadge)
                                    .font(.system(size: 12, weight: .bold))
                                Image(systemName: "chevron.down")
                                    .font(.system(size: 10, weight: .bold))
                            }
                            .foregroundColor(theme.onPrimaryContainer)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                            .background(theme.primaryContainer)
                            .cornerRadius(16)
                        }

                        if preferences.prefs.activeSource.isNovel {
                            Text("Truyện chữ")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundColor(theme.primary)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 5)
                                .background(theme.surfaceVariant)
                                .cornerRadius(10)
                        }

                        Spacer()

                        Button {
                            Task { await pickRandom() }
                        } label: {
                            HStack(spacing: 5) {
                                if isPickingRandom {
                                    ProgressView().scaleEffect(0.7)
                                } else {
                                    Image(systemName: "dice.fill")
                                        .font(.system(size: 13))
                                }
                                Text(isPickingRandom ? "Đang chọn…" : "Ngẫu nhiên")
                                    .font(.system(size: 12, weight: .semibold))
                            }
                            .foregroundColor(theme.primary)
                            .padding(.horizontal, 11)
                            .padding(.vertical, 7)
                            .background(theme.surface)
                            .cornerRadius(16)
                            .overlay(RoundedRectangle(cornerRadius: 16).stroke(theme.outlineVariant, lineWidth: 1))
                        }
                        .disabled(isPickingRandom)
                    }
                    .padding(.horizontal, 14)

                    if isLoading && latest.isEmpty {
                        VStack(spacing: 12) {
                            ProgressView()
                            Text("Đang tải dữ liệu từ \(preferences.prefs.activeSource.displayName)…")
                                .font(.system(size: 13))
                                .foregroundColor(theme.onSurfaceVariant)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 60)
                    } else if let err = errorMessage, latest.isEmpty {
                        VStack(spacing: 12) {
                            Image(systemName: "wifi.exclamationmark")
                                .font(.system(size: 38))
                                .foregroundColor(theme.error)
                            Text(err)
                                .font(.system(size: 14))
                                .foregroundColor(theme.onSurfaceVariant)
                                .multilineTextAlignment(.center)
                                .padding(.horizontal, 24)
                            HStack(spacing: 12) {
                                Button("Thử lại") { Task { await loadFeed() } }
                                    .buttonStyle(.borderedProminent)
                                Button("Đổi nguồn", action: onOpenSourceSwitcher)
                                    .buttonStyle(.bordered)
                            }
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 50)
                    } else {
                        // Featured Carousel
                        if !featured.isEmpty {
                            VStack(alignment: .leading, spacing: 10) {
                                Text("Truyện Đề Cử")
                                    .font(.system(size: 18, weight: .bold))
                                    .foregroundColor(theme.onSurface)
                                    .padding(.horizontal, 14)

                                ScrollView(.horizontal, showsIndicators: false) {
                                    HStack(spacing: 12) {
                                        ForEach(featured) { item in
                                            NavigationLink(destination: DetailScreen(summary: item, sourceType: preferences.prefs.activeSource)) {
                                                FeaturedBannerCard(item: item)
                                            }
                                            .buttonStyle(.plain)
                                        }
                                    }
                                    .padding(.horizontal, 14)
                                }
                            }
                        }

                        // Rankings Strip
                        VStack(alignment: .leading, spacing: 10) {
                            HStack {
                                Text("Bảng Xếp Hạng")
                                    .font(.system(size: 18, weight: .bold))
                                    .foregroundColor(theme.onSurface)
                                Spacer()
                            }
                            .padding(.horizontal, 14)

                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 8) {
                                    ForEach(RankingPeriod.allCases) { p in
                                        let active = selectedPeriod == p
                                        Button {
                                            selectedPeriod = p
                                            Task { await loadRanking(p) }
                                        } label: {
                                            Text(p.label)
                                                .font(.system(size: 12, weight: .semibold))
                                                .lineLimit(1)
                                                .fixedSize(horizontal: true, vertical: false)
                                                .foregroundColor(active ? theme.onPrimary : theme.onSurfaceVariant)
                                                .padding(.horizontal, 12)
                                                .padding(.vertical, 6)
                                                .background(active ? theme.primary : theme.surfaceVariant)
                                                .cornerRadius(14)
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                                .padding(.horizontal, 14)
                            }

                            if !rankings.isEmpty {
                                ScrollView(.horizontal, showsIndicators: false) {
                                    HStack(alignment: .top, spacing: 10) {
                                        ForEach(Array(rankings.prefix(12).enumerated()), id: \.element.id) { idx, item in
                                            NavigationLink(destination: DetailScreen(summary: item, sourceType: preferences.prefs.activeSource)) {
                                                MangaCardView(item: item, rankNumber: idx + 1)
                                                    .frame(width: 110)
                                            }
                                            .buttonStyle(.plain)
                                        }
                                    }
                                    .padding(.horizontal, 14)
                                }
                            }
                        }

                        // Latest Updates Grid
                        VStack(alignment: .leading, spacing: 12) {
                            Text("Mới Cập Nhật")
                                .font(.system(size: 18, weight: .bold))
                                .foregroundColor(theme.onSurface)
                                .padding(.horizontal, 14)

                            LazyVGrid(columns: gridColumns, alignment: .leading, spacing: 12) {
                                ForEach(latest) { item in
                                    NavigationLink(destination: DetailScreen(summary: item, sourceType: preferences.prefs.activeSource)) {
                                        MangaCardView(item: item)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                            .padding(.horizontal, 14)

                            Button {
                                Task { await loadMore() }
                            } label: {
                                HStack {
                                    if isLoadingMore {
                                        ProgressView().scaleEffect(0.8)
                                    }
                                    Text(isLoadingMore ? "Đang tải thêm…" : "Tải thêm truyện")
                                        .font(.system(size: 14, weight: .semibold))
                                }
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 12)
                                .background(theme.surfaceVariant)
                                .foregroundColor(theme.onSurface)
                                .cornerRadius(12)
                            }
                            .disabled(isLoadingMore)
                            .padding(.horizontal, 14)
                        }
                    }

                    // Always-mounted hidden link for reliable iOS 15 random navigation
                    NavigationLink(
                        destination: Group {
                            if let target = randomTarget {
                                DetailScreen(summary: target, sourceType: preferences.prefs.activeSource)
                            } else {
                                EmptyView()
                            }
                        },
                        isActive: $showRandomDetail
                    ) { EmptyView() }
                    .hidden()
                }
                .padding(.top, 8)
                .padding(.bottom, 96)
            }
            .background(theme.background.ignoresSafeArea())
            .navigationTitle("KZReader")
            .navigationBarTitleDisplayMode(.inline)
            .refreshable {
                await loadFeed()
            }
        }
        .navigationViewStyle(.stack)
        .task(id: "\(preferences.prefs.activeSource.rawValue)_\(preferences.prefs.baseUrl(for: preferences.prefs.activeSource))") {
            await loadFeed()
        }
    }

    private func loadFeed() async {
        isLoading = true
        errorMessage = nil
        latestPage = 1
        do {
            let feed = try await container.sourceRouter.fetchHomeFeed()
            featured = feed.featured
            latest = feed.latest
            await loadRanking(selectedPeriod)
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }

    private func loadRanking(_ period: RankingPeriod) async {
        if let items = try? await container.sourceRouter.fetchRanking(period: period, page: 1) {
            rankings = items
        }
    }

    private func loadMore() async {
        guard !isLoadingMore else { return }
        isLoadingMore = true
        let nextPage = latestPage + 1
        if let more = try? await container.sourceRouter.fetchLatestUpdates(page: nextPage), !more.isEmpty {
            let existing = Set(latest.map { $0.id })
            latest.append(contentsOf: more.filter { !existing.contains($0.id) })
            latestPage = nextPage
        }
        isLoadingMore = false
    }

    private func pickRandom() async {
        isPickingRandom = true
        if let picked = try? await container.sourceRouter.fetchRandomManga(fallbackPool: latest + featured) {
            randomTarget = picked
            showRandomDetail = true
        }
        isPickingRandom = false
    }
}
