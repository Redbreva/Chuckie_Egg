import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

let args = CommandLine.arguments
guard args.count >= 2 else {
    fputs("Usage: render_hen_climb.swift <out_png>\n", stderr)
    exit(1)
}
let outURL = URL(fileURLWithPath: args[1])
let cs = CGColorSpaceCreateDeviceRGB()

let W = 512, H = 512
let ctx = CGContext(
    data: nil, width: W, height: H, bitsPerComponent: 8, bytesPerRow: W * 4,
    space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
)!
ctx.setAllowsAntialiasing(true)
ctx.setShouldAntialias(true)
ctx.clear(CGRect(x: 0, y: 0, width: W, height: H))

func col(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> CGColor {
    CGColor(colorSpace: cs, components: [r, g, b, a])!
}

func drawShadedEllipse(_ rect: CGRect, cLight: CGColor, cMid: CGColor, cDark: CGColor, rot: CGFloat = 0) {
    ctx.saveGState()
    let c = CGPoint(x: rect.midX, y: rect.midY)
    ctx.translateBy(x: c.x, y: c.y)
    ctx.rotate(by: rot)
    ctx.translateBy(x: -c.x, y: -c.y)
    let p = CGPath(ellipseIn: rect, transform: nil)
    ctx.addPath(p)
    ctx.clip()
    let r = max(rect.width, rect.height) * 0.72
    let grad = CGGradient(colorsSpace: cs, colors: [cLight, cMid, cDark] as CFArray, locations: [0, 0.55, 1])!
    ctx.drawRadialGradient(
        grad,
        startCenter: CGPoint(x: rect.midX - r * 0.22, y: rect.midY + r * 0.28),
        startRadius: r * 0.04,
        endCenter: CGPoint(x: rect.midX, y: rect.midY),
        endRadius: r,
        options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
    )
    ctx.restoreGState()
}

func drawCapsule(from a: CGPoint, to b: CGPoint, width: CGFloat, cLight: CGColor, cMid: CGColor, cDark: CGColor) {
    let dx = b.x - a.x, dy = b.y - a.y
    let len = hypot(dx, dy)
    let ang = atan2(dy, dx)
    ctx.saveGState()
    ctx.translateBy(x: a.x, y: a.y)
    ctx.rotate(by: ang)
    let rect = CGRect(x: -width * 0.5, y: -width * 0.5, width: len + width, height: width)
    let p = CGPath(roundedRect: rect, cornerWidth: width * 0.5, cornerHeight: width * 0.5, transform: nil)
    ctx.addPath(p)
    ctx.clip()
    let grad = CGGradient(colorsSpace: cs, colors: [cLight, cMid, cDark] as CFArray, locations: [0, 0.48, 1])!
    ctx.drawLinearGradient(grad, start: CGPoint(x: 0, y: width * 0.5), end: CGPoint(x: 0, y: -width * 0.5), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    ctx.restoreGState()
}

// Palette sampled directly from the Pixar turquoise ostrich-hens
let tealHI = col(0.42, 0.84, 0.86)
let tealL  = col(0.24, 0.67, 0.72)
let tealM  = col(0.11, 0.47, 0.54)
let tealD  = col(0.05, 0.25, 0.32)
let wingL  = col(0.18, 0.58, 0.64)
let wingM  = col(0.09, 0.38, 0.45)
let wingD  = col(0.04, 0.20, 0.26)
let orgL   = col(0.96, 0.64, 0.26)
let orgM   = col(0.84, 0.46, 0.14)
let orgD   = col(0.54, 0.26, 0.06)
let claw   = col(0.32, 0.20, 0.12)

// Alternating orange three-toed climbing legs (back view, gripping ladder rungs)
func drawLeg(hip: CGPoint, knee: CGPoint, foot: CGPoint, shade: Bool) {
    let l = shade ? orgM : orgL
    let m = shade ? col(0.68, 0.34, 0.10) : orgM
    let d = shade ? col(0.42, 0.18, 0.04) : orgD
    drawCapsule(from: hip, to: knee, width: 20, cLight: l, cMid: m, cDark: d)
    drawCapsule(from: knee, to: foot, width: 17, cLight: l, cMid: m, cDark: d)
    // Back ankle bump + spreading claws gripping rung
    drawShadedEllipse(CGRect(x: foot.x - 16, y: foot.y - 12, width: 32, height: 22), cLight: l, cMid: m, cDark: d)
    for ox: CGFloat in [-20, 0, 20] {
        drawCapsule(from: CGPoint(x: foot.x + ox * 0.4, y: foot.y - 4), to: CGPoint(x: foot.x + ox, y: foot.y - 20), width: 10, cLight: l, cMid: m, cDark: d)
        drawShadedEllipse(CGRect(x: foot.x + ox - 5, y: foot.y - 25, width: 10, height: 9), cLight: claw, cMid: claw, cDark: col(0.14, 0.08, 0.04))
    }
}

// Left leg stepping HIGH onto upper rung, right leg extended lower
drawLeg(hip: CGPoint(x: 214, y: 176), knee: CGPoint(x: 184, y: 158), foot: CGPoint(x: 196, y: 110), shade: false)
drawLeg(hip: CGPoint(x: 298, y: 176), knee: CGPoint(x: 316, y: 112), foot: CGPoint(x: 304, y: 50), shade: true)

// Slender vertical neck & peeking head/crest from behind
drawCapsule(from: CGPoint(x: 256, y: 292), to: CGPoint(x: 256, y: 404), width: 42, cLight: tealL, cMid: tealM, cDark: tealD)
// Fluffy neck ruff feathers
for i in 0..<9 {
    let ang = CGFloat(i) * 0.38 - 1.5
    let nx = 256 + sin(ang) * 20
    let ny = 328 + CGFloat(i % 3) * 20
    drawShadedEllipse(CGRect(x: nx - 16, y: ny - 14, width: 32, height: 26), cLight: tealHI, cMid: tealL, cDark: tealM)
}

// Cute playful crest tufts sticking out above crown
for (dx, dy, ang): (CGFloat, CGFloat, CGFloat) in [(-18, 42, 0.4), (-2, 54, 0.08), (16, 44, -0.32), (24, 32, -0.6)] {
    drawCapsule(from: CGPoint(x: 256, y: 426), to: CGPoint(x: 256 + dx, y: 426 + dy), width: 13, cLight: tealHI, cMid: tealL, cDark: tealM)
    _ = ang
}
// Back of rounded head (with tiny peek of orange beak edges on both sides)
drawCapsule(from: CGPoint(x: 256, y: 410), to: CGPoint(x: 288, y: 404), width: 14, cLight: orgL, cMid: orgM, cDark: orgD)
drawShadedEllipse(CGRect(x: 214, y: 378, width: 84, height: 76), cLight: tealHI, cMid: tealL, cDark: tealD)

// Tucked feathered wings hugging both sides (left wing raised slightly to balance!)
for (side, lift): (CGFloat, CGFloat) in [(-1, 22), (1, 0)] {
    let wx = 256 + side * 78
    let wy = 230 + lift
    for fi in 0..<4 {
        let ang = side * (0.28 + CGFloat(fi) * 0.22)
        let tip = CGPoint(x: wx + side * (28 - CGFloat(fi) * 4), y: wy - 44 - CGFloat(fi) * 14)
        drawCapsule(from: CGPoint(x: wx, y: wy + 18), to: tip, width: 28, cLight: wingL, cMid: wingM, cDark: wingD)
        _ = ang
    }
    drawShadedEllipse(CGRect(x: wx - 42, y: wy - 56, width: 84, height: 112), cLight: wingL, cMid: wingM, cDark: wingD, rot: side * 0.16)
    // Layered scalloped wing feathers
    for row in 0..<3 {
        for colIdx in 0..<2 {
            let fx = wx - 16 + CGFloat(colIdx) * 26 + side * CGFloat(row % 2) * 4
            let fy = wy + 14 - CGFloat(row) * 24
            drawShadedEllipse(CGRect(x: fx - 18, y: fy - 16, width: 36, height: 30), cLight: tealHI, cMid: wingL, cDark: wingM)
        }
    }
}

// Plump feathery back body
drawShadedEllipse(CGRect(x: 170, y: 156, width: 172, height: 164), cLight: tealHI, cMid: tealL, cDark: tealD)

// Layered fluffy teal feather texture across back
for row in 0..<5 {
    let count = (row == 0 || row == 4) ? 3 : 4
    let fy = 286 - CGFloat(row) * 24
    for j in 0..<count {
        let spread: CGFloat = 34
        let fx = 256 + (CGFloat(j) - CGFloat(count - 1) * 0.5) * spread
        let cL = (row < 2) ? tealHI : tealL
        drawShadedEllipse(CGRect(x: fx - 22, y: fy - 20, width: 44, height: 36), cLight: cL, cMid: tealM, cDark: tealD)
    }
}

// Cute fanned teal tail plume perched right on back
for i in -2...2 {
    let a = CGFloat(i) * 0.34
    let tip = CGPoint(x: 256 + sin(a) * 62, y: 178 - cos(a) * 58)
    drawCapsule(from: CGPoint(x: 256, y: 196), to: tip, width: 24, cLight: tealHI, cMid: tealL, cDark: tealD)
}
drawShadedEllipse(CGRect(x: 222, y: 162, width: 68, height: 50), cLight: tealHI, cMid: tealL, cDark: tealM)

// Fluffy thigh puffs transitioning smoothly into orange legs
drawShadedEllipse(CGRect(x: 186, y: 152, width: 52, height: 48), cLight: tealL, cMid: tealM, cDark: tealD)
drawShadedEllipse(CGRect(x: 274, y: 146, width: 52, height: 48), cLight: tealL, cMid: tealM, cDark: tealD)

let img = ctx.makeImage()!
let dest = CGImageDestinationCreateWithURL(outURL as CFURL, UTType.png.identifier as CFString, 1, nil)!
CGImageDestinationAddImage(dest, img, nil)
CGImageDestinationFinalize(dest)
print("  rendered: \(outURL.lastPathComponent) (\(img.width)x\(img.height))")
