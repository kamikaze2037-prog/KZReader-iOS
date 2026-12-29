import Foundation

struct NarrationBatch {
    let startIndex: Int
    let endIndex: Int
    let paragraphIndices: [Int]
    let cumulativeProgressEnd: [Double]
    let combinedText: String

    func resolveParagraphIndex(progressFraction: Double) -> Int {
        guard !paragraphIndices.isEmpty else { return startIndex }
        let clamped = min(1.0, max(0.0, progressFraction))
        for i in 0..<cumulativeProgressEnd.count {
            if clamped <= cumulativeProgressEnd[i] {
                return paragraphIndices[i]
            }
        }
        return paragraphIndices.last ?? startIndex
    }
}

enum NovelNarrationPreprocessor {
    static func cleanForNarration(_ raw: String, enabled: Bool) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        guard enabled else { return trimmed }

        if StringUtils.firstRegexMatch(in: trimmed, pattern: "^[\\s*\\-=~•·_♦◆★☆✦✧■□●○♥♠♣]+$") != nil {
            return ""
        }

        var text = trimmed
            .replacingOccurrences(of: "\u{00A0}", with: " ")
            .replacingOccurrences(of: "“", with: "\"")
            .replacingOccurrences(of: "”", with: "\"")
            .replacingOccurrences(of: "«", with: "\"")
            .replacingOccurrences(of: "»", with: "\"")
            .replacingOccurrences(of: "『", with: "\"")
            .replacingOccurrences(of: "』", with: "\"")
            .replacingOccurrences(of: "「", with: "\"")
            .replacingOccurrences(of: "」", with: "\"")
            .replacingOccurrences(of: "…", with: "...")
            .replacingOccurrences(of: "—", with: " - ")
            .replacingOccurrences(of: "–", with: " - ")

        text = StringUtils.replacingRegex(in: text, pattern: "(?i)https?://\\S+|www\\.\\S+", with: "")
        text = StringUtils.replacingRegex(in: text, pattern: "(?i)\\(?\\s*(?:webnovel\\.vn|truyenfull|tangthuvien|metruyenchu|convert|edit|beta)\\s*\\)?", with: "")
        text = StringUtils.replacingRegex(in: text, pattern: "[*\\-=~•·_]{3,}", with: ", ")
        text = StringUtils.replacingRegex(in: text, pattern: "!{2,}", with: "!")
        text = StringUtils.replacingRegex(in: text, pattern: "\\?{2,}", with: "?")
        text = StringUtils.replacingRegex(in: text, pattern: "\\.{4,}", with: "...")
        text = StringUtils.replacingRegex(in: text, pattern: "\\[\\s*\\]|\\(\\s*\\)", with: "")
        text = StringUtils.replacingRegex(in: text, pattern: "\\s+", with: " ").trimmingCharacters(in: .whitespacesAndNewlines)

        let hasWord = text.unicodeScalars.contains { CharacterSet.alphanumerics.contains($0) }
        return hasWord ? text : ""
    }

    static func buildBatch(
        paragraphs: [String],
        startIndex: Int,
        maxChars: Int = 900,
        cleanAndDialoguePacing: Bool = true
    ) -> NarrationBatch? {
        guard startIndex >= 0 && startIndex < paragraphs.count else { return nil }
        var indices: [Int] = []
        var parts: [String] = []
        var cursor = startIndex
        var totalChars = 0

        while cursor < paragraphs.count {
            let cleaned = cleanForNarration(paragraphs[cursor], enabled: cleanAndDialoguePacing)
            if cleaned.isEmpty {
                cursor += 1
                continue
            }
            let sepCost = parts.isEmpty ? 0 : 2
            let projected = totalChars + sepCost + cleaned.count
            if !parts.isEmpty && projected > maxChars { break }
            indices.append(cursor)
            parts.append(cleaned)
            totalChars = projected
            cursor += 1
            if parts.count >= 14 { break }
        }

        guard !indices.isEmpty else { return nil }
        let weights = parts.map { max(24.0, Double($0.count) + 18.0) }
        let totalW = max(1.0, weights.reduce(0, +))
        var running = 0.0
        var cumulative: [Double] = []
        for (idx, w) in weights.enumerated() {
            running += w
            cumulative.append(idx == weights.count - 1 ? 1.0 : min(0.99, max(0.01, running / totalW)))
        }

        return NarrationBatch(
            startIndex: indices.first!,
            endIndex: indices.last!,
            paragraphIndices: indices,
            cumulativeProgressEnd: cumulative,
            combinedText: parts.joined(separator: "\n\n")
        )
    }
}
