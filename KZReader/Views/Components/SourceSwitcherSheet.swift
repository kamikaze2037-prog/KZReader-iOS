import SwiftUI

struct SourceSwitcherSheet: View {
    @EnvironmentObject private var preferences: PreferencesStore
    @Environment(\.kzTheme) private var theme
    @Environment(\.dismiss) private var dismiss
    var onSwitched: ((ComicSourceType) -> Void)? = nil

    var body: some View {
        NavigationView {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    Text("Chọn nguồn truyện tranh hoặc truyện chữ. Nhấn giữ tab Khám phá bất cứ lúc nào để chuyển nhanh.")
                        .font(.system(size: 13))
                        .foregroundColor(theme.onSurfaceVariant)

                    sourceSection(
                        title: "Truyện tranh",
                        subtitle: "Manga, Manhwa, Manhua hình ảnh",
                        sources: ComicSourceType.comicSources
                    )

                    sourceSection(
                        title: "Truyện chữ",
                        subtitle: "Tiểu thuyết mạng • Đọc văn bản & Giọng đọc TTS",
                        sources: ComicSourceType.novelSources
                    )
                }
                .padding(16)
            }
            .background(theme.background.ignoresSafeArea())
            .navigationTitle("Chọn chế độ & nguồn")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Đóng") { dismiss() }
                }
            }
        }
        .navigationViewStyle(.stack)
    }

    private func sourceSection(title: String, subtitle: String, sources: [ComicSourceType]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 16, weight: .bold))
                    .foregroundColor(theme.onSurface)
                Text(subtitle)
                    .font(.system(size: 12))
                    .foregroundColor(theme.onSurfaceVariant)
            }
            ForEach(sources) { src in
                let isActive = preferences.prefs.activeSource == src
                Button {
                    preferences.switchSource(src)
                    onSwitched?(src)
                    dismiss()
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: src.isNovel ? "book.closed.fill" : "photo.on.rectangle.angled")
                            .font(.system(size: 20))
                            .foregroundColor(isActive ? theme.primary : theme.onSurfaceVariant)
                            .frame(width: 40, height: 40)
                            .background(isActive ? theme.primaryContainer : theme.surfaceVariant)
                            .cornerRadius(10)

                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 6) {
                                Text(src.displayName)
                                    .font(.system(size: 15, weight: .semibold))
                                    .foregroundColor(theme.onSurface)
                                if isActive {
                                    Text("Đang dùng")
                                        .font(.system(size: 10, weight: .bold))
                                        .foregroundColor(theme.onPrimary)
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 2)
                                        .background(theme.primary)
                                        .cornerRadius(5)
                                }
                            }
                            Text("\(src.roleLabel) • \(preferences.prefs.baseUrl(for: src).replacingOccurrences(of: "https://", with: ""))")
                                .font(.system(size: 12))
                                .foregroundColor(theme.onSurfaceVariant)
                                .lineLimit(1)
                        }
                        Spacer()
                        if isActive {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundColor(theme.primary)
                        }
                    }
                    .padding(12)
                    .background(theme.surface)
                    .cornerRadius(14)
                    .overlay(
                        RoundedRectangle(cornerRadius: 14)
                            .stroke(isActive ? theme.primary : theme.outlineVariant, lineWidth: isActive ? 1.5 : 1)
                    )
                }
            }
        }
    }
}
