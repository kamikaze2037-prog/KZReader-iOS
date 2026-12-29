import Foundation
import SwiftUI
import CoreText
import UIKit

final class VietnameseFontManager {
    static let shared = VietnameseFontManager()

    private let customFontsDir: URL
    private let sampleVietnameseChars = Array("ăâđêôơưĂÂĐÊÔƠƯáàảãạấầẩẫậắằẳẵặéèẻẽẹếềểễệíìỉĩịóòỏõọốồổỗộớờởỡợúùủũụứừửữựýỳỷỹỵ")
    private var registeredIds = Set<String>()

    private init() {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        customFontsDir = docs.appendingPathComponent("CustomFonts", isDirectory: true)
        try? FileManager.default.createDirectory(at: customFontsDir, withIntermediateDirectories: true)
    }

    func font(for settings: NovelReaderSettings, size: Double) -> Font {
        let cgSize = CGFloat(size)
        switch settings.fontChoice {
        case .systemSerif:
            return .system(size: cgSize, weight: swiftUIWeight(settings.fontWeightPreset), design: .serif)
        case .systemSans:
            return .system(size: cgSize, weight: swiftUIWeight(settings.fontWeightPreset), design: .default)
        case .custom:
            if let custom = settings.activeCustomFont {
                ensureRegistered(custom)
                if UIFont(name: custom.postScriptName, size: cgSize) != nil {
                    return .custom(custom.postScriptName, size: cgSize)
                }
            }
            return .custom("Lora-Regular", size: cgSize)
        default:
            if let ps = settings.fontChoice.postScriptName, UIFont(name: ps, size: cgSize) != nil {
                return .custom(ps, size: cgSize)
            }
            return .system(size: cgSize, weight: swiftUIWeight(settings.fontWeightPreset), design: .serif)
        }
    }

    func previewFont(choice: NovelFontChoice, custom: CustomFontItem? = nil, size: Double = 16) -> Font {
        let cgSize = CGFloat(size)
        if choice == .custom, let custom = custom {
            ensureRegistered(custom)
            if UIFont(name: custom.postScriptName, size: cgSize) != nil {
                return .custom(custom.postScriptName, size: cgSize)
            }
        }
        if choice == .systemSerif { return .system(size: cgSize, design: .serif) }
        if choice == .systemSans { return .system(size: cgSize, design: .default) }
        if let ps = choice.postScriptName, UIFont(name: ps, size: cgSize) != nil {
            return .custom(ps, size: cgSize)
        }
        return .system(size: cgSize, design: .serif)
    }

    func importFont(from sourceURL: URL) throws -> CustomFontItem {
        let accessing = sourceURL.startAccessingSecurityScopedResource()
        defer { if accessing { sourceURL.stopAccessingSecurityScopedResource() } }

        let data = try Data(contentsOf: sourceURL)
        guard let provider = CGDataProvider(data: data as CFData),
              let cgFont = CGFont(provider) else {
            throw NSError(domain: "VietnameseFontManager", code: -1, userInfo: [
                NSLocalizedDescriptionKey: "Tệp không phải phông chữ TTF/OTF hợp lệ."
            ])
        }

        let psName = (cgFont.postScriptName as String?) ?? sourceURL.deletingPathExtension().lastPathComponent
        let ext = sourceURL.pathExtension.lowercased()
        let safeId = IdSanitizer.sanitizeId(psName, fallbackPrefix: "font")
        let fileName = "\(safeId).\(ext.isEmpty ? "ttf" : ext)"
        let dest = customFontsDir.appendingPathComponent(fileName)
        try data.write(to: dest, options: .atomic)

        var error: Unmanaged<CFError>?
        CTFontManagerRegisterGraphicsFont(cgFont, &error)
        registeredIds.insert(safeId)

        let ctFont = CTFontCreateWithGraphicsFont(cgFont, 18.0, nil, nil)
        var presentCount = 0
        var missing: [Character] = []
        for ch in sampleVietnameseChars {
            var utf16 = Array(String(ch).utf16)
            var glyphs = [CGGlyph](repeating: 0, count: utf16.count)
            let ok = CTFontGetGlyphsForCharacters(ctFont, &utf16, &glyphs, utf16.count)
            if ok && glyphs.first != 0 {
                presentCount += 1
            } else if missing.count < 8 {
                missing.append(ch)
            }
        }
        let coverage = Int((Double(presentCount) / Double(max(1, sampleVietnameseChars.count))) * 100.0)
        let displayName = sourceURL.deletingPathExtension().lastPathComponent
            .replacingOccurrences(of: "_", with: " ")
            .replacingOccurrences(of: "-", with: " ")

        return CustomFontItem(
            id: safeId,
            displayName: displayName,
            fileName: fileName,
            postScriptName: psName,
            vietnameseCoveragePercent: coverage,
            missingSampleGlyphs: missing.map(String.init).joined(separator: " "),
            addedAt: StringUtils.nowMs()
        )
    }

    func removeCustomFont(_ item: CustomFontItem) {
        let dest = customFontsDir.appendingPathComponent(item.fileName)
        try? FileManager.default.removeItem(at: dest)
    }

    func ensureRegistered(_ item: CustomFontItem) {
        guard !registeredIds.contains(item.id) else { return }
        let url = customFontsDir.appendingPathComponent(item.fileName)
        guard let data = try? Data(contentsOf: url),
              let provider = CGDataProvider(data: data as CFData),
              let cgFont = CGFont(provider) else { return }
        var error: Unmanaged<CFError>?
        CTFontManagerRegisterGraphicsFont(cgFont, &error)
        registeredIds.insert(item.id)
    }

    private func swiftUIWeight(_ preset: NovelFontWeightPreset) -> Font.Weight {
        switch preset {
        case .light: return .light
        case .normal: return .regular
        case .medium: return .medium
        case .semiBold: return .semibold
        }
    }
}
