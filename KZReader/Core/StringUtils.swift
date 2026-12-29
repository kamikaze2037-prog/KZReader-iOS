import Foundation

enum StringUtils {
    static func stripVietnameseAccents(_ input: String) -> String {
        let folded = input.folding(options: [.diacriticInsensitive, .widthInsensitive], locale: Locale(identifier: "vi_VN"))
        return folded
            .replacingOccurrences(of: "đ", with: "d")
            .replacingOccurrences(of: "Đ", with: "D")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func urlEncode(_ input: String) -> String {
        var allowed = CharacterSet.urlQueryAllowed
        allowed.remove(charactersIn: "&+=?#/")
        return input.addingPercentEncoding(withAllowedCharacters: allowed) ?? input
    }

    static func normalizeBaseUrl(_ raw: String) -> String {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.isEmpty { return TruyenQQCatalog.defaultDomain }
        if !s.lowercased().hasPrefix("http://") && !s.lowercased().hasPrefix("https://") {
            s = "https://\(s)"
        }
        while s.hasSuffix("/") { s.removeLast() }
        return s
    }

    static func sanitizeHakoBaseUrl(_ raw: String) -> String {
        let normalized = normalizeBaseUrl(raw)
        let lower = normalized.lowercased()
        if lower.contains("ln.hako.re") || lower.contains("hako.re") {
            return HakoLightNovelCatalog.defaultDomain
        }
        return normalized
    }

    static func resolveUrl(_ rawUrl: String, baseUrl: String) -> String {
        let trimmed = rawUrl.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return "" }
        if trimmed.hasPrefix("http://") || trimmed.hasPrefix("https://") { return trimmed }
        if trimmed.hasPrefix("//") { return "https:\(trimmed)" }
        let base = baseUrl.hasSuffix("/") ? String(baseUrl.dropLast()) : baseUrl
        if trimmed.hasPrefix("/") { return "\(base)\(trimmed)" }
        return "\(base)/\(trimmed)"
    }

    static func extractOrigin(_ url: String) -> String? {
        guard let u = URL(string: url), let scheme = u.scheme, let host = u.host else { return nil }
        if let port = u.port {
            return "\(scheme)://\(host):\(port)"
        }
        return "\(scheme)://\(host)"
    }

    static func extractPathAndQuery(_ urlOrPath: String) -> String {
        if urlOrPath.hasPrefix("/") { return urlOrPath }
        guard let u = URL(string: urlOrPath) else { return "/" }
        let path = u.path.isEmpty ? "/" : u.path
        if let q = u.query, !q.isEmpty {
            return "\(path)?\(q)"
        }
        return path
    }

    static func extractChapterNumber(_ title: String) -> Float {
        guard let match = firstRegexMatch(in: title, pattern: "(\\d+(?:\\.\\d+)?)") else { return 0 }
        return Float(match[1]) ?? 0
    }

    /// Returns capture groups array `[fullMatch, group1, ...]` using NSRegularExpression (iOS 15 safe).
    static func firstRegexMatch(in text: String, pattern: String, options: NSRegularExpression.Options = []) -> [String]? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: options) else { return nil }
        let nsRange = NSRange(text.startIndex..<text.endIndex, in: text)
        guard let m = regex.firstMatch(in: text, options: [], range: nsRange) else { return nil }
        var groups: [String] = []
        for idx in 0..<m.numberOfRanges {
            let r = m.range(at: idx)
            if r.location != NSNotFound, let sr = Range(r, in: text) {
                groups.append(String(text[sr]))
            } else {
                groups.append("")
            }
        }
        return groups
    }

    static func allRegexMatches(in text: String, pattern: String, options: NSRegularExpression.Options = []) -> [[String]] {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: options) else { return [] }
        let nsRange = NSRange(text.startIndex..<text.endIndex, in: text)
        return regex.matches(in: text, options: [], range: nsRange).map { m in
            (0..<m.numberOfRanges).map { idx in
                let r = m.range(at: idx)
                if r.location != NSNotFound, let sr = Range(r, in: text) {
                    return String(text[sr])
                }
                return ""
            }
        }
    }

    static func replacingRegex(in text: String, pattern: String, with template: String, options: NSRegularExpression.Options = []) -> String {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: options) else { return text }
        let nsRange = NSRange(text.startIndex..<text.endIndex, in: text)
        return regex.stringByReplacingMatches(in: text, options: [], range: nsRange, withTemplate: template)
    }

    static func nowMs() -> Int64 {
        Int64(Date().timeIntervalSince1970 * 1000.0)
    }

    static func formatBytes(_ bytes: Int64) -> String {
        if bytes <= 0 { return "0 KB" }
        if bytes < 1024 * 1024 {
            return "\(max(1, bytes / 1024)) KB"
        }
        if bytes < 1024 * 1024 * 1024 {
            return String(format: "%.1f MB", Double(bytes) / (1024.0 * 1024.0))
        }
        return String(format: "%.2f GB", Double(bytes) / (1024.0 * 1024.0 * 1024.0))
    }
}
