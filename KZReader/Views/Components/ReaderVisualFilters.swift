import SwiftUI
import UIKit

enum ReaderEnhancementEngine {
    private static let context = CIContext(options: [.useSoftwareRenderer: false])

    static func apply(to image: UIImage, settings: ReaderEnhancementSettings) -> UIImage {
        if settings.isDefault { return image }
        guard let ciInput = CIImage(image: image) else { return image }
        var output = ciInput

        if abs(settings.contrast - 1.0) > 0.01 || abs(settings.saturation - 1.0) > 0.01 || settings.inkBoost > 0.01 {
            let brightness = -Double(settings.inkBoost) * 0.08
            let contrast = Double(settings.contrast) + Double(settings.inkBoost) * 0.22
            if let f = CIFilter(name: "CIColorControls") {
                f.setValue(output, forKey: kCIInputImageKey)
                f.setValue(contrast, forKey: kCIInputContrastKey)
                f.setValue(Double(settings.saturation), forKey: kCIInputSaturationKey)
                f.setValue(brightness, forKey: kCIInputBrightnessKey)
                if let res = f.outputImage { output = res }
            }
        }

        if settings.sharpness > 0.01 {
            if let f = CIFilter(name: "CISharpenLuminance") {
                f.setValue(output, forKey: kCIInputImageKey)
                f.setValue(Double(settings.sharpness) * 1.4, forKey: kCIInputSharpnessKey)
                if let res = f.outputImage { output = res }
            }
        }

        guard let cg = context.createCGImage(output, from: ciInput.extent) else { return image }
        return UIImage(cgImage: cg)
    }
}

struct FilmGrainOverlay: View {
    let amount: Double
    let isColor: Bool

    var body: some View {
        if amount > 0.01 {
            Canvas { ctx, size in
                let step: CGFloat = 6
                let cols = Int(size.width / step)
                let rows = Int(size.height / step)
                var seed: UInt64 = 123456789
                for r in 0..<min(rows, 140) {
                    for c in 0..<min(cols, 80) {
                        seed = seed &* 6364136223846793005 &+ 1442695040888963407
                        let v = Double((seed >> 33) & 0xFF) / 255.0
                        if v > 0.72 {
                            let alpha = (v - 0.72) * amount * 0.35
                            let rect = CGRect(x: CGFloat(c) * step, y: CGFloat(r) * step, width: 1.5, height: 1.5)
                            let color: Color = isColor
                                ? Color(hue: v, saturation: 0.4, brightness: 0.9, opacity: alpha)
                                : Color.white.opacity(alpha)
                            ctx.fill(Path(rect), with: .color(color))
                        }
                    }
                }
            }
            .allowsHitTesting(false)
        }
    }
}
