import Foundation
import UIKit
import ImageIO
import CryptoKit

/// Memory-efficient image loader tuned for iPhone 7 (2GB RAM, iOS 15.8.8):
/// - Capped 40MB NSCache + persistent disk cache under Caches/KZImageCache
/// - Automatic Referer injection per domain
/// - Transparent fallback URLs (e.g. TruyenQQ high-res cover -> thumbnail fallback)
/// - Hardware-friendly CGImageSource downsampling to prevent OOM jetsam crashes
final class ImageLoader {
    static let shared = ImageLoader()

    private let memoryCache = NSCache<NSString, UIImage>()
    private let diskCacheDir: URL
    private let session: URLSession
    private let ioQueue = DispatchQueue(label: "com.kzreader.imageloader.disk", qos: .utility)

    private var fallbackMap: [String: [String]] = [:]
    private let fallbackLock = NSLock()

    private init() {
        // 40MB memory limit is gentle on iPhone 7 (2GB RAM)
        memoryCache.totalCostLimit = 40 * 1024 * 1024
        memoryCache.countLimit = 180

        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        diskCacheDir = caches.appendingPathComponent("KZImageCache", isDirectory: true)
        try? FileManager.default.createDirectory(at: diskCacheDir, withIntermediateDirectories: true)

        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 18
        config.timeoutIntervalForResource = 30
        config.httpMaximumConnectionsPerHost = 6
        self.session = URLSession(configuration: config)

        NotificationCenter.default.addObserver(
            forName: UIApplication.didReceiveMemoryWarningNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.memoryCache.removeAllObjects()
        }
    }

    func registerFallbacks(primary: String, fallbacks: [String]) {
        let cleaned = fallbacks.filter { !$0.isEmpty && $0 != primary }
        guard !cleaned.isEmpty else { return }
        fallbackLock.lock()
        if fallbackMap.count > 600 { fallbackMap.removeAll() }
        fallbackMap[primary] = cleaned
        fallbackLock.unlock()
    }

    func fallbacks(for primary: String) -> [String] {
        fallbackLock.lock(); defer { fallbackLock.unlock() }
        return fallbackMap[primary] ?? []
    }

    func loadImage(
        urls: [String],
        referer: String? = nil,
        localPath: String? = nil,
        maxPixelDimension: CGFloat = 1400,
        preserveWidth: Bool = false
    ) async -> UIImage? {
        // 1. Local file path (offline downloaded chapter / novel illustration)
        if let local = localPath, !local.isEmpty, FileManager.default.fileExists(atPath: local) {
            if let img = downsampleImage(atPath: local, maxPixelSize: maxPixelDimension, preserveWidth: preserveWidth) {
                return img
            }
        }

        // Expand candidate URLs with registered fallbacks
        var expanded: [String] = []
        for u in urls where !u.isEmpty {
            if !expanded.contains(u) { expanded.append(u) }
            for fb in fallbacks(for: u) where !expanded.contains(fb) {
                expanded.append(fb)
            }
        }
        guard !expanded.isEmpty else { return nil }

        for candidate in expanded {
            let modeTag = preserveWidth ? "pw" : "fit"
            let cacheKey = "\(candidate)|\(Int(maxPixelDimension))|\(modeTag)|v2" as NSString
            if let mem = memoryCache.object(forKey: cacheKey) {
                return mem
            }

            let diskFile = cacheFileURL(for: candidate)
            if FileManager.default.fileExists(atPath: diskFile.path),
               let diskImg = downsampleImage(atPath: diskFile.path, maxPixelSize: maxPixelDimension, preserveWidth: preserveWidth) {
                memoryCache.setObject(diskImg, forKey: cacheKey, cost: estimateCost(diskImg))
                return diskImg
            }

            if let data = await fetchBytes(urlString: candidate, referer: referer),
               let img = downsampleImage(data: data, maxPixelSize: maxPixelDimension, preserveWidth: preserveWidth) {
                memoryCache.setObject(img, forKey: cacheKey, cost: estimateCost(img))
                ioQueue.async {
                    try? data.write(to: diskFile, options: .atomic)
                }
                return img
            }
        }
        return nil
    }

    func fetchBytes(urlString: String, referer: String? = nil) async -> Data? {
        guard let url = URL(string: urlString) else { return nil }
        var req = URLRequest(url: url)
        req.setValue(HTTPClient.mobileUserAgent, forHTTPHeaderField: "User-Agent")
        req.setValue("image/avif,image/webp,image/apng,image/*,*/*;q=0.8", forHTTPHeaderField: "Accept")
        let effectiveReferer = (referer?.isEmpty == false ? referer : nil) ?? defaultReferer(for: url)
        if let ref = effectiveReferer {
            req.setValue(ref, forHTTPHeaderField: "Referer")
        }
        do {
            let (data, response) = try await session.data(for: req)
            guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode), data.count > 128 else {
                return nil
            }
            return data
        } catch {
            return nil
        }
    }

    private func defaultReferer(for url: URL) -> String? {
        guard let host = url.host?.lowercased() else { return nil }
        if host.contains("zetimage") || host.contains("zettruyen") { return "https://www.zettruyen6.com/" }
        if host.contains("hako") || host.contains("docln") { return "https://ln.hako.vn/" }
        if host.contains("webnovel") { return "https://webnovel.vn/" }
        if host.contains("truyenqq") || host.contains("hinhhinh") || host.contains("tintruyen") || host.contains("qqt") {
            return "https://truyenqqko.com/"
        }
        if let origin = StringUtils.extractOrigin(url.absoluteString) {
            return "\(origin)/"
        }
        return nil
    }

    private func cacheFileURL(for urlString: String) -> URL {
        let digest = SHA256.hash(data: Data(urlString.utf8))
        let name = digest.map { String(format: "%02x", $0) }.joined()
        return diskCacheDir.appendingPathComponent(name)
    }

    private func downsampleImage(data: Data, maxPixelSize: CGFloat, preserveWidth: Bool) -> UIImage? {
        let options: [CFString: Any] = [kCGImageSourceShouldCache: false]
        guard let source = CGImageSourceCreateWithData(data as CFData, options as CFDictionary) else {
            return UIImage(data: data)
        }
        return decodePreservingQuality(source: source, maxPixelSize: maxPixelSize, preserveWidth: preserveWidth) ?? UIImage(data: data)
    }

    private func downsampleImage(atPath path: String, maxPixelSize: CGFloat, preserveWidth: Bool) -> UIImage? {
        let url = URL(fileURLWithPath: path)
        let options: [CFString: Any] = [kCGImageSourceShouldCache: false]
        guard let source = CGImageSourceCreateWithURL(url as CFURL, options as CFDictionary) else {
            return UIImage(contentsOfFile: path)
        }
        return decodePreservingQuality(source: source, maxPixelSize: maxPixelSize, preserveWidth: preserveWidth) ?? UIImage(contentsOfFile: path)
    }

    private func decodePreservingQuality(source: CGImageSource, maxPixelSize: CGFloat, preserveWidth: Bool) -> UIImage? {
        if preserveWidth,
           let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
           let wNum = props[kCGImagePropertyPixelWidth] as? NSNumber,
           let hNum = props[kCGImagePropertyPixelHeight] as? NSNumber {
            let rawW = CGFloat(wNum.doubleValue)
            let rawH = CGFloat(hNum.doubleValue)
            guard rawW > 0, rawH > 0 else {
                return createThumbnail(source: source, maxPixelSize: maxPixelSize)
            }
            let maxWidth: CGFloat = 1080
            let maxTotalPixels: CGFloat = 10_000_000 // ~40MB RGBA max, safe for iPhone 7 (2GB RAM)
            let totalPixels = rawW * rawH

            // Tall webtoon strips (e.g. 720x6000) stay at 100% native width instead of shrinking to ~150px wide!
            if rawW <= maxWidth && totalPixels <= maxTotalPixels {
                let fullOpts: [CFString: Any] = [
                    kCGImageSourceShouldCacheImmediately: true,
                    kCGImageSourceCreateThumbnailFromImageAlways: true,
                    kCGImageSourceCreateThumbnailWithTransform: true,
                    kCGImageSourceThumbnailMaxPixelSize: max(rawW, rawH)
                ]
                if let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, fullOpts as CFDictionary) {
                    return UIImage(cgImage: cg)
                }
            }

            let widthScale = min(1.0, maxWidth / rawW)
            let areaScale = totalPixels > maxTotalPixels ? sqrt(maxTotalPixels / totalPixels) : 1.0
            let scale = min(widthScale, areaScale)
            let computedMaxEdge = max(maxPixelSize, ceil(max(rawW, rawH) * scale))
            return createThumbnail(source: source, maxPixelSize: computedMaxEdge)
        }
        return createThumbnail(source: source, maxPixelSize: maxPixelSize)
    }

    private func createThumbnail(source: CGImageSource, maxPixelSize: CGFloat) -> UIImage? {
        let downsampleOptions: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize
        ]
        guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, downsampleOptions as CFDictionary) else {
            return nil
        }
        return UIImage(cgImage: cgImage)
    }

    private func estimateCost(_ image: UIImage) -> Int {
        let w = Int(image.size.width * image.scale)
        let h = Int(image.size.height * image.scale)
        return max(1, w * h * 4)
    }

    func diskCacheSizeBytes() -> Int64 {
        let fm = FileManager.default
        guard let enumerator = fm.enumerator(at: diskCacheDir, includingPropertiesForKeys: [.fileSizeKey]) else { return 0 }
        var total: Int64 = 0
        for case let fileURL as URL in enumerator {
            if let size = (try? fileURL.resourceValues(forKeys: [.fileSizeKey]))?.fileSize {
                total += Int64(size)
            }
        }
        return total
    }

    func clearCache() {
        memoryCache.removeAllObjects()
        let fm = FileManager.default
        try? fm.removeItem(at: diskCacheDir)
        try? fm.createDirectory(at: diskCacheDir, withIntermediateDirectories: true)
    }
}
