import SwiftUI

struct MangaCardView: View {
    let item: MangaSummary
    var rankNumber: Int? = nil
    @Environment(\.kzTheme) private var theme

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ZStack(alignment: .topLeading) {
                RemoteImageView(url: item.coverUrl, maxPixelSize: 420, contentMode: .fill)
                    .frame(height: 168)
                    .frame(maxWidth: .infinity)
                    .clipped()
                    .cornerRadius(12)

                if let rank = rankNumber {
                    Text("#\(rank)")
                        .font(.system(size: 11, weight: .heavy))
                        .foregroundColor(.white)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(rankColor(rank))
                        .cornerRadius(8)
                        .padding(6)
                } else if !item.badge.isEmpty {
                    Text(item.badge)
                        .font(.system(size: 10, weight: .bold))
                        .foregroundColor(.white)
                        .lineLimit(1)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 3)
                        .background(theme.primary.opacity(0.92))
                        .cornerRadius(6)
                        .padding(6)
                }

                if !item.latestChapter.isEmpty {
                    VStack {
                        Spacer()
                        HStack {
                            Text(item.latestChapter)
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundColor(.white)
                                .lineLimit(1)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 3)
                                .background(Color.black.opacity(0.66))
                                .cornerRadius(6)
                            Spacer()
                        }
                        .padding(6)
                    }
                }
            }
            .frame(height: 168)

            Text(item.title)
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(theme.onSurface)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
                .frame(height: 36, alignment: .topLeading)
        }
    }

    private func rankColor(_ r: Int) -> Color {
        switch r {
        case 1: return KZColorScheme.rankGold
        case 2: return KZColorScheme.rankSilver
        case 3: return KZColorScheme.rankBronze
        default: return Color.black.opacity(0.65)
        }
    }
}

struct FeaturedBannerCard: View {
    let item: MangaSummary
    @Environment(\.kzTheme) private var theme

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            RemoteImageView(url: item.coverUrl, maxPixelSize: 600, contentMode: .fill)
                .frame(width: 240, height: 145)
                .clipped()

            LinearGradient(
                gradient: Gradient(colors: [Color.clear, Color.black.opacity(0.82)]),
                startPoint: .top,
                endPoint: .bottom
            )

            VStack(alignment: .leading, spacing: 3) {
                if !item.latestChapter.isEmpty {
                    Text(item.latestChapter)
                        .font(.system(size: 10, weight: .bold))
                        .foregroundColor(.white)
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
        .frame(width: 240, height: 145)
        .cornerRadius(14)
        .shadow(color: Color.black.opacity(0.15), radius: 5, x: 0, y: 3)
    }
}
