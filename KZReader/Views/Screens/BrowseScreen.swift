import SwiftUI

struct BrowseScreen: View {
    let onOpenSourceSwitcher: () -> Void

    @EnvironmentObject private var container: AppContainer
    @EnvironmentObject private var preferences: PreferencesStore
    @Environment(\.kzTheme) private var theme

    @State private var filter = BrowseFilter()
    @State private var results: [MangaSummary] = []
    @State private var page = 1
    @State private var isLoading = false
    @State private var errorMessage: String?
    @State private var showFilterSheet = false

    private let columns = [
        GridItem(.flexible(), spacing: 10),
        GridItem(.flexible(), spacing: 10),
        GridItem(.flexible(), spacing: 10)
    ]

    var body: some View {
        NavigationView {
            VStack(spacing: 10) {
                // Search Bar + Filter Button
                HStack(spacing: 8) {
                    HStack {
                        Image(systemName: "magnifyingglass")
                            .foregroundColor(theme.onSurfaceVariant)
                        TextField(
                            preferences.prefs.activeSource.isNovel ? "Tìm truyện chữ, tác giả…" : "Nhập tên truyện cần tìm…",
                            text: $filter.query,
                            onCommit: { Task { await executeSearch(resetPage: true) } }
                        )
                        .font(.system(size: 14))
                        .submitLabel(.search)
                        if !filter.query.isEmpty {
                            Button {
                                filter.query = ""
                                Task { await executeSearch(resetPage: true) }
                            } label: {
                                Image(systemName: "xmark.circle.fill").foregroundColor(.gray)
                            }
                        }
                    }
                    .padding(10)
                    .background(theme.surfaceVariant)
                    .cornerRadius(12)

                    Button {
                        showFilterSheet = true
                    } label: {
                        Image(systemName: filter.hasActiveFilters ? "line.3.horizontal.decrease.circle.fill" : "slider.horizontal.3")
                            .font(.system(size: 20))
                            .foregroundColor(filter.hasActiveFilters ? theme.primary : theme.onSurface)
                            .frame(width: 42, height: 42)
                            .background(filter.hasActiveFilters ? theme.primaryContainer : theme.surfaceVariant)
                            .cornerRadius(12)
                    }
                }
                .padding(.horizontal, 14)

                // Featured Genres Quick Strip
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 7) {
                        let allGenres = SourceGenreCatalog.featuredGenres(for: preferences.prefs.activeSource)
                        Button {
                            filter.genreId = ""
                            filter.genreSlug = ""
                            filter.genreName = ""
                            filter.includeGenres = []
                            Task { await executeSearch(resetPage: true) }
                        } label: {
                            Text("Tất cả")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundColor(filter.effectiveIncludeGenres.isEmpty ? theme.onPrimary : theme.onSurfaceVariant)
                                .padding(.horizontal, 11).padding(.vertical, 6)
                                .background(filter.effectiveIncludeGenres.isEmpty ? theme.primary : theme.surfaceVariant)
                                .cornerRadius(14)
                        }
                        ForEach(allGenres) { g in
                            let selected = filter.effectiveIncludeGenres.contains { $0.slug == g.slug }
                            Button {
                                filter.genreId = g.id
                                filter.genreSlug = g.slug
                                filter.genreName = g.name
                                filter.includeGenres = [g]
                                filter.query = ""
                                Task { await executeSearch(resetPage: true) }
                            } label: {
                                Text(g.name)
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundColor(selected ? theme.onPrimary : theme.onSurfaceVariant)
                                    .padding(.horizontal, 11).padding(.vertical, 6)
                                    .background(selected ? theme.primary : theme.surfaceVariant)
                                    .cornerRadius(14)
                            }
                        }
                    }
                    .padding(.horizontal, 14)
                }

                // Results
                if isLoading && results.isEmpty {
                    Spacer()
                    ProgressView("Đang tìm kiếm…")
                    Spacer()
                } else if let err = errorMessage, results.isEmpty {
                    Spacer()
                    VStack(spacing: 10) {
                        Text(err).font(.system(size: 13)).foregroundColor(theme.error).multilineTextAlignment(.center)
                        Button("Thử lại") { Task { await executeSearch(resetPage: true) } }
                            .buttonStyle(.borderedProminent)
                    }
                    .padding(24)
                    Spacer()
                } else if results.isEmpty {
                    Spacer()
                    Text("Không tìm thấy truyện phù hợp với bộ lọc hiện tại.")
                        .font(.system(size: 14))
                        .foregroundColor(theme.onSurfaceVariant)
                        .multilineTextAlignment(.center)
                        .padding(24)
                    Spacer()
                } else {
                    ScrollView {
                        LazyVGrid(columns: columns, alignment: .leading, spacing: 12) {
                            ForEach(results) { item in
                                NavigationLink(destination: DetailScreen(summary: item, sourceType: preferences.prefs.activeSource)) {
                                    MangaCardView(item: item)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.horizontal, 14)

                        Button {
                            Task { await executeSearch(resetPage: false) }
                        } label: {
                            HStack {
                                if isLoading { ProgressView().scaleEffect(0.8) }
                                Text("Tải thêm trang \(page + 1)")
                                    .font(.system(size: 14, weight: .semibold))
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                            .background(theme.surfaceVariant)
                            .foregroundColor(theme.onSurface)
                            .cornerRadius(12)
                        }
                        .padding(.horizontal, 14)
                        .padding(.top, 8)
                        .padding(.bottom, 96)
                    }
                }
            }
            .padding(.top, 6)
            .background(theme.background.ignoresSafeArea())
            .navigationTitle("Tìm kiếm (\(preferences.prefs.activeSource.shortBadge))")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button(action: onOpenSourceSwitcher) {
                        Image(systemName: "arrow.triangle.2.circlepath")
                    }
                }
            }
            .sheet(isPresented: $showFilterSheet) {
                BrowseFilterSheet(
                    sourceType: preferences.prefs.activeSource,
                    filter: $filter,
                    onApply: { Task { await executeSearch(resetPage: true) } }
                )
                .environment(\.kzTheme, theme)
            }
        }
        .navigationViewStyle(.stack)
        .task(id: preferences.prefs.activeSource.rawValue) {
            filter = BrowseFilter()
            await executeSearch(resetPage: true)
        }
    }

    private func executeSearch(resetPage: Bool) async {
        if resetPage { page = 1; results = [] }
        let targetPage = resetPage ? 1 : page + 1
        isLoading = true
        errorMessage = nil
        do {
            let items = try await container.sourceRouter.searchAndFilter(filter: filter, page: targetPage)
            if resetPage {
                results = items
            } else {
                let seen = Set(results.map { $0.id })
                results.append(contentsOf: items.filter { !seen.contains($0.id) })
                if !items.isEmpty { page = targetPage }
            }
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }
}

private struct BrowseFilterSheet: View {
    let sourceType: ComicSourceType
    @Binding var filter: BrowseFilter
    let onApply: () -> Void

    @Environment(\.kzTheme) private var theme
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationView {
            Form {
                Section("Trạng thái") {
                    Picker("Trạng thái", selection: $filter.statusCode) {
                        ForEach(TruyenQQCatalog.statuses) { s in
                            Text(s.label).tag(s.code)
                        }
                    }
                    .pickerStyle(.segmented)
                }

                if sourceType == .truyenQQ {
                    Section("Quốc gia") {
                        Picker("Quốc gia", selection: $filter.countryCode) {
                            ForEach(TruyenQQCatalog.countries) { c in
                                Text(c.label).tag(c.code)
                            }
                        }
                    }
                }

                Section("Sắp xếp") {
                    Picker("Sắp xếp", selection: $filter.sortCode) {
                        ForEach(TruyenQQCatalog.sorts) { s in
                            Text(s.label).tag(s.code)
                        }
                    }
                }

                Section("Thể loại (\(SourceGenreCatalog.genres(for: sourceType).count))") {
                    ForEach(SourceGenreCatalog.genres(for: sourceType)) { g in
                        let isSelected = filter.includeGenres.contains { $0.slug == g.slug }
                        Button {
                            if isSelected {
                                filter.includeGenres.removeAll { $0.slug == g.slug }
                            } else {
                                filter.includeGenres.append(g)
                            }
                            if let first = filter.includeGenres.first {
                                filter.genreId = first.id
                                filter.genreSlug = first.slug
                                filter.genreName = first.name
                            } else {
                                filter.genreId = ""; filter.genreSlug = ""; filter.genreName = ""
                            }
                        } label: {
                            HStack {
                                Text(g.name).foregroundColor(theme.onSurface)
                                Spacer()
                                if isSelected {
                                    Image(systemName: "checkmark.circle.fill").foregroundColor(theme.primary)
                                }
                            }
                        }
                    }
                }
            }
            .navigationTitle("Bộ lọc nâng cao")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("Đặt lại") {
                        filter = BrowseFilter(query: filter.query)
                    }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Áp dụng") {
                        onApply()
                        dismiss()
                    }
                    .font(.headline)
                }
            }
        }
        .navigationViewStyle(.stack)
    }
}
