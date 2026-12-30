import SwiftUI
import UIKit

struct RemoteImageView: View {
    let urls: [String]
    var referer: String? = nil
    var localPath: String? = nil
    var maxPixelSize: CGFloat = 700
    var preserveWidth: Bool = false
    var contentMode: SwiftUI.ContentMode = .fill
    var enhancement: ReaderEnhancementSettings? = nil
    var placeholderAsset: String? = nil

    @State private var loadedImage: UIImage?
    @State private var isLoading = false
    @State private var failed = false

    init(
        url: String,
        referer: String? = nil,
        localPath: String? = nil,
        maxPixelSize: CGFloat = 700,
        preserveWidth: Bool = false,
        contentMode: SwiftUI.ContentMode = .fill,
        enhancement: ReaderEnhancementSettings? = nil,
        placeholderAsset: String? = nil
    ) {
        self.urls = url.isEmpty ? [] : [url]
        self.referer = referer
        self.localPath = localPath
        self.maxPixelSize = maxPixelSize
        self.preserveWidth = preserveWidth
        self.contentMode = contentMode
        self.enhancement = enhancement
        self.placeholderAsset = placeholderAsset
    }

    init(
        urls: [String],
        referer: String? = nil,
        localPath: String? = nil,
        maxPixelSize: CGFloat = 1400,
        preserveWidth: Bool = false,
        contentMode: SwiftUI.ContentMode = .fit,
        enhancement: ReaderEnhancementSettings? = nil
    ) {
        self.urls = urls
        self.referer = referer
        self.localPath = localPath
        self.maxPixelSize = maxPixelSize
        self.preserveWidth = preserveWidth
        self.contentMode = contentMode
        self.enhancement = enhancement
        self.placeholderAsset = nil
    }

    private var taskKey: String {
        "\(urls.joined(separator: "|"))_\(localPath ?? "")_\(preserveWidth)_\(enhancement?.contrast ?? 1)_\(enhancement?.sharpness ?? 0)_\(enhancement?.inkBoost ?? 0)_\(enhancement?.saturation ?? 1)"
    }

    var body: some View {
        Group {
            if let img = loadedImage {
                if contentMode == .fill {
                    // Layout-neutral fill container prevents images from overflowing
                    // LazyVGrid columns or HStack cards on iOS 15.
                    Color.gray.opacity(0.12)
                        .overlay(
                            Image(uiImage: img)
                                .resizable()
                                .aspectRatio(contentMode: .fill)
                        )
                        .clipped()
                } else {
                    Image(uiImage: img)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                }
            } else if let asset = placeholderAsset, !asset.isEmpty {
                if contentMode == .fill {
                    Color.gray.opacity(0.12)
                        .overlay(
                            Image(asset)
                                .resizable()
                                .aspectRatio(contentMode: .fill)
                        )
                        .clipped()
                } else {
                    Image(asset)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                }
            } else {
                Color.gray.opacity(0.14)
                    .overlay(
                        Group {
                            if isLoading {
                                ProgressView()
                            } else if failed {
                                Image(systemName: "photo")
                                    .foregroundColor(.gray.opacity(0.6))
                            }
                        }
                    )
            }
        }
        .task(id: taskKey) {
            await load()
        }
    }

    private func load() async {
        guard !urls.isEmpty || (localPath?.isEmpty == false) else {
            loadedImage = nil
            failed = true
            return
        }
        isLoading = true
        failed = false
        let raw = await ImageLoader.shared.loadImage(
            urls: urls,
            referer: referer,
            localPath: localPath,
            maxPixelDimension: maxPixelSize,
            preserveWidth: preserveWidth
        )
        if Task.isCancelled { return }
        if let raw = raw {
            let finalImg: UIImage
            if let enh = enhancement, !enh.isDefault {
                finalImg = await Task.detached(priority: .userInitiated) {
                    ReaderEnhancementEngine.apply(to: raw, settings: enh)
                }.value
            } else {
                finalImg = raw
            }
            if !Task.isCancelled {
                loadedImage = finalImg
            }
        } else {
            failed = true
        }
        isLoading = false
    }
}
