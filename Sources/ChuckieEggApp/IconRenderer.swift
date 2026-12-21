import AppKit
import BBCIconMask
import ChuckieEggCore
import CoreGraphics
import CoreImage
import ImageIO
import UniformTypeIdentifiers

enum IconRenderer {
    private static let ciContext = CIContext(options: [.useSoftwareRenderer: false])

    static func render(to url: URL) {
        let cs = CGColorSpace(name: CGColorSpace.sRGB)!
        BBCIconMask.render(
            to: url,
            backgroundColor: CGColor(red: 0.14, green: 0.08, blue: 0.04, alpha: 1.0)
        ) { ctx, rect in
            if let data = SpriteBankData.pngData(named: "hires_app_icon"),
               let cg = BBCIconMask.loadImage(from: data) {
                // Softly blurred, slightly faded & dimmed barn background (keeps warm natural wood tones)
                let softBg = softenBackground(cg, blurRadius: 5.5, saturation: 0.60, brightness: -0.05, contrast: 0.84) ?? cg
                ctx.interpolationQuality = .high
                ctx.draw(softBg, in: rect)

                // Subtle warm-amber atmospheric haze so rafters & background planks recede cleanly
                ctx.setFillColor(CGColor(red: 0.14, green: 0.09, blue: 0.05, alpha: 0.26))
                ctx.fill(rect)

                // Very gentle edge vignette (never crushes corners to black)
                let vigColors = [
                    CGColor(red: 0.08, green: 0.05, blue: 0.02, alpha: 0.0),
                    CGColor(red: 0.06, green: 0.03, blue: 0.01, alpha: 0.20),
                ] as CFArray
                if let vig = CGGradient(colorsSpace: cs, colors: vigColors, locations: [0.55, 1.0]) {
                    ctx.drawRadialGradient(
                        vig,
                        startCenter: CGPoint(x: rect.midX, y: rect.minY + rect.height * 0.44),
                        startRadius: rect.width * 0.22,
                        endCenter: CGPoint(x: rect.midX, y: rect.midY),
                        endRadius: rect.width * 0.72,
                        options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
                    )
                }

                // Smoothly blend the razor-sharp original hero characters (Harry, Golden Egg, Ostrich, Duck Cage)
                // back in over the softened barn using clean feathered radial spotlights — zero harsh mask artifacts.
                if let sharpSubjects = extractSharpSubjects(from: cg) {
                    ctx.interpolationQuality = .high
                    ctx.draw(sharpSubjects, in: rect)
                } else {
                    ctx.draw(cg, in: rect)
                }
            } else {
                // Fallback BBC Micro MODE 2 scene
                ctx.setFillColor(red: 0.02, green: 0.02, blue: 0.05, alpha: 1)
                ctx.fill(rect)
                func drawSprite(_ name: String, x: CGFloat, y: CGFloat, sx: CGFloat, sy: CGFloat) {
                    guard let sp = ChuckieSpritesData.all[name],
                          let col = ChuckieData.palette.first(where: { $0.logical == sp.logicalColour }) else { return }
                    ctx.setFillColor(red: CGFloat(col.r) / 255.0, green: CGFloat(col.g) / 255.0, blue: CGFloat(col.b) / 255.0, alpha: 1)
                    for (rowIdx, row) in sp.rows.enumerated() {
                        var cx = 0
                        for ch in row {
                            if ch == "1" {
                                let py = y + CGFloat(sp.height - 1 - rowIdx) * sy
                                ctx.fill(CGRect(x: x + CGFloat(cx) * sx, y: py, width: sx + 0.2, height: sy + 0.2))
                            }
                            cx += 1
                        }
                    }
                }
                for i in 0..<7 { drawSprite("tile_wall", x: 100 + CGFloat(i) * 128, y: 180, sx: 16, sy: 10) }
                for j in 0..<4 { drawSprite("tile_ladder", x: 690, y: 260 + CGFloat(j) * 76, sx: 16, sy: 10) }
                drawSprite("harry_walk_right_1", x: 195, y: 260, sx: 36, sy: 22)
                drawSprite("chicken_left_0", x: 500, y: 260, sx: 30, sy: 19)
                drawSprite("tile_egg", x: 405, y: 260, sx: 18, sy: 12)
                drawSprite("cage_with_duck", x: 618, y: 565, sx: 11, sy: 6.8)
                drawSprite("duck_fly_right_down", x: 662, y: 646, sx: 11, sy: 6.8)
            }
        }
    }

    private static func softenBackground(
        _ image: CGImage,
        blurRadius: Double,
        saturation: Double,
        brightness: Double,
        contrast: Double
    ) -> CGImage? {
        let input = CIImage(cgImage: image)
        let extent = input.extent
        let clamped = input.clampedToExtent()
        guard let blur = CIFilter(name: "CIGaussianBlur") else { return nil }
        blur.setValue(clamped, forKey: kCIInputImageKey)
        blur.setValue(blurRadius, forKey: kCIInputRadiusKey)
        guard let blurred = blur.outputImage?.cropped(to: extent),
              let color = CIFilter(name: "CIColorControls") else { return nil }
        color.setValue(blurred, forKey: kCIInputImageKey)
        color.setValue(saturation, forKey: kCIInputSaturationKey)
        color.setValue(brightness, forKey: kCIInputBrightnessKey)
        color.setValue(contrast, forKey: kCIInputContrastKey)
        guard let out = color.outputImage?.cropped(to: extent) else { return nil }
        return ciContext.createCGImage(out, from: extent)
    }

    private static func extractSharpSubjects(from cg: CGImage) -> CGImage? {
        let input = CIImage(cgImage: cg)
        let extent = input.extent
        let w = extent.width
        let h = extent.height

        func radialMask(cx: CGFloat, cy: CGFloat, r0: CGFloat, r1: CGFloat) -> CIImage? {
            guard let f = CIFilter(name: "CIRadialGradient") else { return nil }
            f.setValue(CIVector(x: cx * w, y: cy * h), forKey: "inputCenter")
            f.setValue(r0 * w, forKey: "inputRadius0")
            f.setValue(r1 * w, forKey: "inputRadius1")
            f.setValue(CIColor.white, forKey: "inputColor0")
            f.setValue(CIColor(red: 0, green: 0, blue: 0, alpha: 0), forKey: "inputColor1")
            return f.outputImage?.cropped(to: extent)
        }

        // CoreImage y=0 is bottom: Golden Egg, Harry, Ostrich, and Caged Duck
        let masks = [
            radialMask(cx: 0.135, cy: 0.455, r0: 0.065, r1: 0.145),
            radialMask(cx: 0.400, cy: 0.420, r0: 0.165, r1: 0.285),
            radialMask(cx: 0.710, cy: 0.455, r0: 0.115, r1: 0.215),
            radialMask(cx: 0.805, cy: 0.695, r0: 0.105, r1: 0.195),
        ].compactMap { $0 }

        var combined = CIImage(color: .black).cropped(to: extent)
        for m in masks {
            if let maxF = CIFilter(name: "CIMaximumCompositing") {
                maxF.setValue(m, forKey: kCIInputImageKey)
                maxF.setValue(combined, forKey: kCIInputBackgroundImageKey)
                if let out = maxF.outputImage?.cropped(to: extent) {
                    combined = out
                }
            }
        }

        guard let blend = CIFilter(name: "CIBlendWithMask") else { return nil }
        blend.setValue(input, forKey: kCIInputImageKey)
        blend.setValue(CIImage(color: .clear).cropped(to: extent), forKey: kCIInputBackgroundImageKey)
        blend.setValue(combined, forKey: kCIInputMaskImageKey)
        guard let output = blend.outputImage?.cropped(to: extent) else { return nil }
        return ciContext.createCGImage(output, from: extent)
    }
}
