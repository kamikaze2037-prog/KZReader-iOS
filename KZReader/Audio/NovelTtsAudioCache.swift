import Foundation
import CryptoKit

final class NovelTtsAudioCache {
    static let maxDiskBytes: Int64 = 80 * 1024 * 1024

    private let cacheDir: URL
    private let ioQueue = DispatchQueue(label: "com.kzreader.ttscache.io", qos: .utility)

    init() {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        cacheDir = caches.appendingPathComponent("NovelTtsAudioCache", isDirectory: true)
        try? FileManager.default.createDirectory(at: cacheDir, withIntermediateDirectories: true)
    }

    func buildKey(voiceShortName: String, styleName: String, cleanPacing: Bool, text: String) -> String {
        let payload = "\(voiceShortName)|\(styleName)|\(cleanPacing)|\(text)"
        let digest = SHA256.hash(data: Data(payload.utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    func get(key: String) -> Data? {
        let url = cacheDir.appendingPathComponent("\(key).mp3")
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        return try? Data(contentsOf: url)
    }

    func put(key: String, data: Data) {
        guard !data.isEmpty else { return }
        let dir = cacheDir
        let file = dir.appendingPathComponent("\(key).mp3")
        ioQueue.async {
            try? data.write(to: file, options: .atomic)
            self.pruneIfNeeded()
        }
    }

    func stats() -> TtsAudioCacheStats {
        let fm = FileManager.default
        guard let items = try? fm.contentsOfDirectory(at: cacheDir, includingPropertiesForKeys: [.fileSizeKey]) else {
            return TtsAudioCacheStats()
        }
        var total: Int64 = 0
        for u in items {
            if let s = (try? u.resourceValues(forKeys: [.fileSizeKey]))?.fileSize {
                total += Int64(s)
            }
        }
        return TtsAudioCacheStats(fileCount: items.count, totalBytes: total)
    }

    func clearAll() -> TtsAudioCacheStats {
        let fm = FileManager.default
        try? fm.removeItem(at: cacheDir)
        try? fm.createDirectory(at: cacheDir, withIntermediateDirectories: true)
        return TtsAudioCacheStats()
    }

    private func pruneIfNeeded() {
        let fm = FileManager.default
        guard let items = try? fm.contentsOfDirectory(at: cacheDir, includingPropertiesForKeys: [.fileSizeKey, .contentModificationDateKey]) else { return }
        var infos: [(url: URL, size: Int64, date: Date)] = []
        var total: Int64 = 0
        for u in items {
            let rv = try? u.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey])
            let size = Int64(rv?.fileSize ?? 0)
            let date = rv?.contentModificationDate ?? Date.distantPast
            infos.append((u, size, date))
            total += size
        }
        guard total > Self.maxDiskBytes else { return }
        infos.sort { $0.date < $1.date }
        for info in infos {
            try? fm.removeItem(at: info.url)
            total -= info.size
            if total <= (Self.maxDiskBytes * 3) / 4 { break }
        }
    }
}
