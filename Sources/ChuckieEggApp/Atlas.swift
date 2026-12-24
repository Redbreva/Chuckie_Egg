import AppKit
import ChuckieEggCore
import BBCFrame
import CoreGraphics
import CoreText
import ImageIO
import Metal
import simd

struct AtlasRect {
    let px: CGRect
    let uv: SIMD4<Float>
}

enum FontStyle: CaseIterable {
    case body, micro, mono, title, display

    var pixelSize: Int {
        switch self {
        case .body: return 36
        case .micro: return 32
        case .mono: return 28
        case .title: return 48
        case .display: return 72
        }
    }

    var ctFont: CTFont {
        switch self {
        case .body: return CTFontCreateWithName("HelveticaNeue-Medium" as CFString, CGFloat(pixelSize), nil)
        case .micro: return CTFontCreateWithName("Menlo-Bold" as CFString, CGFloat(pixelSize), nil)
        case .mono: return CTFontCreateWithName("Menlo-Bold" as CFString, CGFloat(pixelSize), nil)
        case .title: return CTFontCreateWithName("HelveticaNeue-Bold" as CFString, CGFloat(pixelSize), nil)
        case .display: return CTFontCreateWithName("HelveticaNeue-CondensedBlack" as CFString, CGFloat(pixelSize), nil)
        }
    }
}

struct GlyphEntry {
    let rect: AtlasRect
    let cell: CGSize
    let advance: CGFloat
    let pad: CGFloat
    let descentPad: CGFloat
}

final class Atlas {
    let texture: MTLTexture
    let width = 4096
    let height = 4096
    private var entries: [String: AtlasRect] = [:]
    var glyphs: [FontStyle: [Character: GlyphEntry]] = [:]

    private var curX = 2
    private var curY = 2
    private var rowH = 0
    private var buf: [UInt8]

    init?(device: MTLDevice) {
        buf = [UInt8](repeating: 0, count: width * height * 4)

        let desc = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .rgba8Unorm_srgb,
            width: width, height: height, mipmapped: false
        )
        desc.usage = [.shaderRead]
        guard let tex = device.makeTexture(descriptor: desc) else { return nil }
        self.texture = tex

        // 1. Procedural utility & FX textures
        packSolid(name: "white", w: 16, h: 16, r: 255, g: 255, b: 255, a: 255)
        packDot(name: "dot", size: 96)
        packRing(name: "ring", size: 128)
        packSpark(name: "spark", size: 96)

        // 2. Pack all 54 verified BBC Micro MODE 2 sprites tinted with their exact physical RGB palette
        var palByLogical: [Int: (UInt8, UInt8, UInt8)] = [:]
        for p in ChuckieData.palette {
            palByLogical[p.logical] = (p.r, p.g, p.b)
        }
        for (name, sp) in ChuckieSpritesData.all.sorted(by: { $0.value.index < $1.value.index }) {
            let rgb = palByLogical[sp.logicalColour] ?? (255, 255, 255)
            packBitmap(name: name, sp: sp, rgb: rgb)
        }

        // 3. Pack embedded 2027 Hi-Res sprites + title hero art
        for name in SpriteBankData.atlasNames {
            if let data = SpriteBankData.pngData(named: name) {
                packPNG(name: name, data: data)
            }
        }

        let title = TitleLogo.Style(fade: [(0, CGColor(srgbRed: 1, green: 1, blue: 0.9, alpha: 1)), (0.4, CGColor(srgbRed: 1, green: 0.86, blue: 0.28, alpha: 1)), (0.56, CGColor(srgbRed: 0.98, green: 0.55, blue: 0.1, alpha: 1)), (1, CGColor(srgbRed: 0.8, green: 0.22, blue: 0.08, alpha: 1))], glow: CGColor(srgbRed: 1, green: 0.66, blue: 0.2, alpha: 1))
        if let logo = TitleLogo.image("CHUCKIE EGG", width: 1200, height: 260, style: title) { packImage(name: "logo", cg: logo) }

        // 4. Pack font glyphs for shared BBCFrame, Batch, overlays, and UI
        let chars = " !\"#$%&'()*+,-./0123456789:;<=>?@ABCDEFGHIJKLMNOPQRSTUVWXYZ[\\]^_`abcdefghijklmnopqrstuvwxyz{|}~·✕○←→↑↓⌃⌘"
        for style in FontStyle.allCases {
            var table: [Character: GlyphEntry] = [:]
            let font = style.ctFont
            for ch in chars {
                let g = packGlyph(ch, font: font)
                table[ch] = g
            }
            glyphs[style] = table
        }

        tex.replace(region: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0, withBytes: buf, bytesPerRow: width * 4)
    }

    func rect(_ name: String) -> AtlasRect {
        entries[name] ?? entries["white"]!
    }

    func has(_ name: String) -> Bool {
        entries[name] != nil
    }

    private func alloc(w: Int, h: Int) -> (Int, Int) {
        if curX + w + 4 > width {
            curX = 2
            curY += rowH + 4
            rowH = 0
        }
        let x = curX, y = curY
        curX += w + 4
        if h > rowH { rowH = h }
        return (x, y)
    }

    private func register(name: String, x: Int, y: Int, w: Int, h: Int) -> AtlasRect {
        let fx = Float(width), fy = Float(height)
        let r = AtlasRect(
            px: CGRect(x: x, y: y, width: w, height: h),
            uv: SIMD4(Float(x) / fx, Float(y) / fy, Float(x + w) / fx, Float(y + h) / fy)
        )
        entries[name] = r
        return r
    }

    private func packSolid(name: String, w: Int, h: Int, r: UInt8, g: UInt8, b: UInt8, a: UInt8) {
        let (ox, oy) = alloc(w: w, h: h)
        for y in 0..<h {
            for x in 0..<w {
                let i = ((oy + y) * width + (ox + x)) * 4
                buf[i] = r; buf[i + 1] = g; buf[i + 2] = b; buf[i + 3] = a
            }
        }
        _ = register(name: name, x: ox, y: oy, w: w, h: h)
    }

    private func packDot(name: String, size: Int) {
        let (ox, oy) = alloc(w: size, h: size)
        let c = Float(size - 1) * 0.5
        for y in 0..<size {
            for x in 0..<size {
                let dx = (Float(x) - c) / c, dy = (Float(y) - c) / c
                let d2 = dx * dx + dy * dy
                let a = UInt8(max(0, min(255, expf(-d2 * 4.5) * 255)))
                let i = ((oy + y) * width + (ox + x)) * 4
                buf[i] = a; buf[i + 1] = a; buf[i + 2] = a; buf[i + 3] = a
            }
        }
        _ = register(name: name, x: ox, y: oy, w: size, h: size)
    }

    private func packRing(name: String, size: Int) {
        let (ox, oy) = alloc(w: size, h: size)
        let c = Float(size - 1) * 0.5
        for y in 0..<size {
            for x in 0..<size {
                let dx = (Float(x) - c) / c, dy = (Float(y) - c) / c
                let d = sqrtf(dx * dx + dy * dy)
                let ring = expf(-powf((d - 0.72) / 0.14, 2.0))
                let a = UInt8(max(0, min(255, ring * 255)))
                let i = ((oy + y) * width + (ox + x)) * 4
                buf[i] = a; buf[i + 1] = a; buf[i + 2] = a; buf[i + 3] = a
            }
        }
        _ = register(name: name, x: ox, y: oy, w: size, h: size)
    }

    private func packSpark(name: String, size: Int) {
        let (ox, oy) = alloc(w: size, h: size)
        let c = Float(size - 1) * 0.5
        for y in 0..<size {
            for x in 0..<size {
                let dx = abs(Float(x) - c) / c, dy = abs(Float(y) - c) / c
                let core = expf(-(dx * dx + dy * dy) * 22.0)
                let rays = max(expf(-dx * 16.0 - dy * 3.0), expf(-dy * 16.0 - dx * 3.0))
                let v = max(core, rays * 0.9)
                let a = UInt8(max(0, min(255, v * 255)))
                let i = ((oy + y) * width + (ox + x)) * 4
                buf[i] = a; buf[i + 1] = a; buf[i + 2] = a; buf[i + 3] = a
            }
        }
        _ = register(name: name, x: ox, y: oy, w: size, h: size)
    }

    private func packPNG(name: String, data: Data) {
        guard let src = CGImageSourceCreateWithData(data as CFData, nil),
              let cg = CGImageSourceCreateImageAtIndex(src, 0, nil) else { return }
        packImage(name: name, cg: cg)
    }

    private func packImage(name: String, cg: CGImage) {
        let w = cg.width, h = cg.height
        guard w > 0, h > 0, curY + h + 4 <= height else { return }
        let (ox, oy) = alloc(w: w, h: h)
        let cs = CGColorSpaceCreateDeviceRGB()
        var cell = [UInt8](repeating: 0, count: w * h * 4)
        if let ctx = CGContext(
            data: &cell, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
            space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) {
            ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
            for y in 0..<h {
                let dstRow = ((oy + y) * width + ox) * 4
                let srcRow = y * w * 4
                for x in 0..<(w * 4) {
                    buf[dstRow + x] = cell[srcRow + x]
                }
            }
            _ = register(name: name, x: ox, y: oy, w: w, h: h)
        }
    }

    private func packBitmap(name: String, sp: SpriteBitmap, rgb: (UInt8, UInt8, UInt8)) {
        let w = sp.width, h = sp.height
        let (ox, oy) = alloc(w: w, h: h)
        for (sy, row) in sp.rows.enumerated() {
            var sx = 0
            for ch in row {
                if ch == "1" {
                    let i = ((oy + sy) * width + (ox + sx)) * 4
                    buf[i] = rgb.0; buf[i + 1] = rgb.1; buf[i + 2] = rgb.2; buf[i + 3] = 255
                }
                sx += 1
            }
        }
        _ = register(name: name, x: ox, y: oy, w: w, h: h)
    }

    private func packGlyph(_ ch: Character, font: CTFont) -> GlyphEntry {
        let s = String(ch)
        let attrs: [NSAttributedString.Key: Any] = [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): CGColor(gray: 1, alpha: 1),
        ]
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: s, attributes: attrs))
        var asc: CGFloat = 0, desc: CGFloat = 0, lead: CGFloat = 0
        let adv = max(4, CTLineGetTypographicBounds(line, &asc, &desc, &lead))
        let pad: CGFloat = 3
        let descPad = ceil(desc) + pad
        let gw = Int(ceil(adv + pad * 2))
        let gh = Int(ceil(asc + desc + pad * 2))
        let (ox, oy) = alloc(w: max(1, gw), h: max(1, gh))

        let cs = CGColorSpaceCreateDeviceRGB()
        var cell = [UInt8](repeating: 0, count: gw * gh * 4)
        if let ctx = CGContext(
            data: &cell, width: gw, height: gh, bitsPerComponent: 8, bytesPerRow: gw * 4,
            space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) {
            ctx.setShouldAntialias(true)
            ctx.setAllowsFontSmoothing(false)
            ctx.textPosition = CGPoint(x: pad, y: descPad)
            CTLineDraw(line, ctx)
            for y in 0..<gh {
                for x in 0..<gw {
                    let si = (y * gw + x) * 4
                    let di = ((oy + y) * width + (ox + x)) * 4
                    buf[di] = cell[si]; buf[di + 1] = cell[si + 1]; buf[di + 2] = cell[si + 2]; buf[di + 3] = cell[si + 3]
                }
            }
        }
        let r = register(name: "", x: ox, y: oy, w: gw, h: gh)
        return GlyphEntry(rect: r, cell: CGSize(width: gw, height: gh), advance: adv, pad: pad, descentPad: descPad)
    }
}
