import Foundation

final class DohDnsResolver {
    private struct CachedEntry {
        let ips: [String]
        let expiresAt: Date
    }

    private let lock = NSLock()
    private var provider: DnsOverHttpsProvider
    private var cache: [String: CachedEntry] = [:]
    private let session: URLSession

    init(initialProvider: DnsOverHttpsProvider = .cloudflare) {
        self.provider = initialProvider
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 5
        config.timeoutIntervalForResource = 6
        self.session = URLSession(configuration: config)
    }

    func getProvider() -> DnsOverHttpsProvider {
        lock.lock(); defer { lock.unlock() }
        return provider
    }

    func setProvider(_ newProvider: DnsOverHttpsProvider) {
        lock.lock()
        if provider != newProvider {
            provider = newProvider
            cache.removeAll()
        }
        lock.unlock()
    }

    func clearCache() {
        lock.lock(); cache.removeAll(); lock.unlock()
    }

    func resolve(hostname: String) async -> [String] {
        let cleanHost = hostname.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !cleanHost.isEmpty else { return [] }
        let current = getProvider()
        guard current.isEnabled else { return [] }

        lock.lock()
        if let hit = cache[cleanHost], hit.expiresAt > Date(), !hit.ips.isEmpty {
            lock.unlock()
            return hit.ips
        }
        lock.unlock()

        var ordered: [DnsOverHttpsProvider] = [current]
        if current != .cloudflare { ordered.append(.cloudflare) }
        if current != .google { ordered.append(.google) }

        for p in ordered {
            for endpoint in p.dohUrls {
                if let entry = await queryDohJson(endpoint: endpoint, hostname: cleanHost, type: "A") {
                    lock.lock(); cache[cleanHost] = entry; lock.unlock()
                    return entry.ips
                }
            }
        }
        return []
    }

    private func queryDohJson(endpoint: String, hostname: String, type: String) async -> CachedEntry? {
        guard var comps = URLComponents(string: endpoint) else { return nil }
        comps.queryItems = [
            URLQueryItem(name: "name", value: hostname),
            URLQueryItem(name: "type", value: type)
        ]
        guard let url = comps.url else { return nil }

        var req = URLRequest(url: url)
        req.setValue("application/dns-json", forHTTPHeaderField: "Accept")
        req.setValue(HTTPClient.mobileUserAgent, forHTTPHeaderField: "User-Agent")

        do {
            let (data, response) = try await session.data(for: req)
            guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else { return nil }
            guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  (json["Status"] as? Int) == 0,
                  let answers = json["Answer"] as? [[String: Any]] else { return nil }

            var ips: [String] = []
            var minTtl: Double = 1800
            for item in answers {
                let recType = item["type"] as? Int ?? -1
                guard recType == 1 || recType == 28 else { continue }
                if let ip = (item["data"] as? String)?.trimmingCharacters(in: .whitespaces), !ip.isEmpty {
                    if !ips.contains(ip) { ips.append(ip) }
                }
                if let ttl = item["TTL"] as? Double {
                    minTtl = min(minTtl, max(60, min(1800, ttl)))
                }
            }
            guard !ips.isEmpty else { return nil }
            return CachedEntry(ips: ips, expiresAt: Date().addingTimeInterval(minTtl))
        } catch {
            return nil
        }
    }
}
