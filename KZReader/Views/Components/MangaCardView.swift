import SwiftUI

struct MangaCardView: View {
    let item: MangaSummary
    var rankNumber: Int? = nil
    @Environment(\.kzTheme) private var theme

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Color.gray.opacity(0.12)
                .aspectRatio(0.72, contentMode: .fit)
                .overlay(
                    ZStack {
                        RemoteImageView(url: item.coverUrl, maxPixelSize: 420, contentMode: .fill)

                        LinearGradient(
                            gradient: Gradient(colors: [Color.clear, Color.clear, Color.black.opacity(0.68)]),
                            startPoint: .top,
                            endPoint: .bottom
                        )

                        VStack(alignment: .leading, spacing: 0) {
                            HStack {
                                if let rank = rankNumber {
                                    Text("#\(rank)")
                                        .font(.system(size: 11, weight: .heavy))
                                        .foregroundColor(.white)
                                        .padding(.horizontal, 7)
                                        .padding(.vertical, 3)
                                        .background(rankColor(rank))
                                        .cornerRadius(7)
                                } else if !item.badge.isEmpty {
                                    Text(item.badge)
                                        .font(.system(size: 10, weight: .bold))
                                        .foregroundColor(.white)
                                        .lineLimit(1)
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 3)
                                        .background(theme.primary.opacity(0.94))
                                        .cornerRadius(6)
                                }
                                Spacer(minLength: 0)
                            }
                            .padding(6)

                            Spacer(minLength: 0)

                            if !item.latestChapter.isEmpty {
                                HStack {
                                    Text(item.latestChapter)
                                        .font(.system(size: 10, weight: .semibold))
                                        .foregroundColor(.white)
                                        .lineLimit(1)
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 3)
                                        .background(Color.black.opacity(0.58))
                                        .cornerRadius(6)
                                    Spacer(minLength: 0)
                                }
                                .padding(6)
                            }
                        }
                    }
                )
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .stroke(theme.outlineVariant.opacity(0.6), lineWidth: 0.5)
                )

            Text(item.title)
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundColor(theme.onSurface)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, minHeight: 34, alignment: .topLeading)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
    }

    private func rankColor(_ r: Int) -> Color {
        switch r {
        case 1: return KZColorScheme.rankGold
        case 2: return KZColorScheme.rankSilver
        case 3: return KZColorScheme.rankBronze
        default: return Color.black.opacity(0.68)
        }
    }
}

struct FeaturedBannerCard: View {
    let item: MangaSummary
    @Environment(\.kzTheme) private var theme

    var body: some View {
        Color.gray.opacity(0.14)
            .frame(width: 240, height: 145)
            .overlay(
                ZStack(alignment: .bottomLeading) {
                    RemoteImageView(url: item.coverUrl, maxPixelSize: 600, contentMode: .fill)

                    LinearGradient(
                        gradient: Gradient(colors: [Color.clear, Color.black.opacity(0.84)]),
                        startPoint: .top,
                        endPoint: .bottom
                    )

                    VStack(alignment: .leading, spacing: 3) {
                        if !item.latestChapter.isEmpty {
                            Text(item.latestChapter)
                                .font(.system(size: 10, weight: .bold))
                                .foregroundColor(.white)
                                .lineLimit(1)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(theme.primary)
                                .cornerRadius(5)
                        }
                        Text(item.title)
                            .font(.system(size: 14, weight: .bold))
                            .foregroundColor(.white)
                            .lineLimit(2)
                    }
                    .padding(10)
                }
            )
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .shadow(color: Color.black.opacity(0.15), radius: 5, x: 0, y: 3)
            .contentShape(Rectangle())
    }
}
