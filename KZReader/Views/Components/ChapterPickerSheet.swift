import SwiftUI

struct ChapterPickerSheet: View {
    let chapters: [ChapterItem]
    let currentChapterId: String
    let downloadedIds: Set<String>
    let onSelect: (ChapterItem) -> Void

    @State private var query = ""
    @State private var newestFirst = true
    @Environment(\.kzTheme) private var theme
    @Environment(\.dismiss) private var dismiss

    private var filtered: [ChapterItem] {
        let base = newestFirst ? chapters : Array(chapters.reversed())
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if q.isEmpty { return base }
        return base.filter {
            $0.title.lowercased().contains(q) || $0.volumeTitle.lowercased().contains(q)
        }
    }

    var body: some View {
        NavigationView {
            VStack(spacing: 8) {
                HStack(spacing: 8) {
                    HStack {
                        Image(systemName: "magnifyingglass")
                            .foregroundColor(theme.onSurfaceVariant)
                        TextField("Tìm số chương, tên chương, tập…", text: $query)
                            .font(.system(size: 14))
                        if !query.isEmpty {
                            Button { query = "" } label: {
                                Image(systemName: "xmark.circle.fill").foregroundColor(.gray)
                            }
                        }
                    }
                    .padding(9)
                    .background(theme.surfaceVariant)
                    .cornerRadius(10)

                    Button {
                        newestFirst.toggle()
                    } label: {
                        Image(systemName: newestFirst ? "arrow.down" : "arrow.up")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundColor(theme.primary)
                            .frame(width: 36, height: 36)
                            .background(theme.primaryContainer)
                            .cornerRadius(10)
                    }
                }
                .padding(.horizontal, 14)
                .padding(.top, 8)

                ScrollViewReader { proxy in
                    List(filtered) { ch in
                        let isCurrent = ch.id == currentChapterId
                        let isOffline = downloadedIds.contains(ch.id)
                        Button {
                            onSelect(ch)
                            dismiss()
                        } label: {
                            HStack(spacing: 8) {
                                VStack(alignment: .leading, spacing: 2) {
                                    if !ch.volumeTitle.isEmpty {
                                        Text(ch.volumeTitle)
                                            .font(.system(size: 10, weight: .semibold))
                                            .foregroundColor(theme.primary)
                                    }
                                    Text(ch.title)
                                        .font(.system(size: 14, weight: isCurrent ? .bold : .regular))
                                        .foregroundColor(isCurrent ? theme.primary : theme.onSurface)
                                        .lineLimit(2)
                                }
                                Spacer()
                                if isOffline {
                                    Image(systemName: "arrow.down.circle.fill")
                                        .font(.system(size: 13))
                                        .foregroundColor(KZColorScheme.successGreen)
                                }
                                if isCurrent {
                                    Text("Đang đọc")
                                        .font(.system(size: 10, weight: .bold))
                                        .foregroundColor(theme.onPrimary)
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 2)
                                        .background(theme.primary)
                                        .cornerRadius(5)
                                }
                            }
                            .padding(.vertical, 3)
                        }
                        .id(ch.id)
                    }
                    .listStyle(.plain)
                    .toolbar {
                        ToolbarItem(placement: .navigationBarLeading) {
                            Button("Đang đọc") {
                                withAnimation { proxy.scrollTo(currentChapterId, anchor: .center) }
                            }
                        }
                    }
                }
            }
            .navigationTitle("Chọn chương (\(chapters.count))")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Đóng") { dismiss() }
                }
            }
        }
        .navigationViewStyle(.stack)
    }
}
