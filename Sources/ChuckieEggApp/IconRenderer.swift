import AppKit
import ChuckieEggCore
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

enum IconRenderer {
    static func render(to url: URL) {
        let size = 1024
        let cs = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: size * 4,
            space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return }

        ctx.clear(CGRect(x: 0, y: 0, width: size, height: size))

        // Rounded macOS squircle with subtle shadow
        let inset: CGFloat = 100
        let rect = CGRect(x: inset, y: inset, width: CGFloat(size) - inset * 2, height: CGFloat(size) - inset * 2)
        let path = CGPath(roundedRect: rect, cornerWidth: 185, cornerHeight: 185, transform: nil)
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: -18), blur: 36, color: CGColor(red: 0, green: 0, blue: 0, alpha: 0.48))
        ctx.setFillColor(red: 0.08, green: 0.04, blue: 0.02, alpha: 1)
        ctx.addPath(path)
        ctx.fillPath()
        ctx.restoreGState()

        ctx.saveGState()
        ctx.addPath(path)
        ctx.clip()

        if let data = SpriteBankData.pngData(named: "hires_app_icon"),
           let src = CGImageSourceCreateWithData(data as CFData, nil),
           let cg = CGImageSourceCreateImageAtIndex(src, 0, nil) {
            ctx.interpolationQuality = .high
            ctx.draw(cg, in: rect)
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

        // Subtle warm golden bevel rim around icon squircle
        ctx.setStrokeColor(red: 1.0, green: 0.86, blue: 0.36, alpha: 0.42)
        ctx.setLineWidth(14)
        ctx.addPath(path)
        ctx.strokePath()
        ctx.restoreGState()

        guard let img = ctx.makeImage(),
              let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else { return }
        CGImageDestinationAddImage(dest, img, nil)
        CGImageDestinationFinalize(dest)
    }
}
