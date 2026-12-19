import AppKit
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

let args = CommandLine.arguments
guard args.count >= 3 else {
    fputs("Usage: render_hires_assets.swift <hires_dir> <assets_dir>\n", stderr)
    exit(1)
}
let hiresDir = URL(fileURLWithPath: args[1])
let assetsDir = URL(fileURLWithPath: args[2])
try? FileManager.default.createDirectory(at: hiresDir, withIntermediateDirectories: true)
try? FileManager.default.createDirectory(at: assetsDir, withIntermediateDirectories: true)

let cs = CGColorSpaceCreateDeviceRGB()

func makeCtx(_ w: Int, _ h: Int) -> CGContext {
    let ctx = CGContext(
        data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
        space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    )!
    ctx.setAllowsAntialiasing(true)
    ctx.setShouldAntialias(true)
    ctx.interpolationQuality = .high
    ctx.clear(CGRect(x: 0, y: 0, width: w, height: h))
    return ctx
}

func save(_ ctx: CGContext, to url: URL) {
    let img = ctx.makeImage()!
    let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(dest, img, nil)
    CGImageDestinationFinalize(dest)
    print("  rendered: \(url.lastPathComponent) (\(img.width)x\(img.height))")
}

func loadCG(_ url: URL) -> CGImage? {
    guard let src = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
    return CGImageSourceCreateImageAtIndex(src, 0, nil)
}

func col(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> CGColor {
    CGColor(colorSpace: cs, components: [r, g, b, a])!
}

func fillLinearRect(_ ctx: CGContext, rect: CGRect, p0: CGPoint, p1: CGPoint, colors: [CGColor], locs: [CGFloat]) {
    ctx.saveGState()
    ctx.clip(to: rect)
    let grad = CGGradient(colorsSpace: cs, colors: colors as CFArray, locations: locs)!
    ctx.drawLinearGradient(grad, start: p0, end: p1, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    ctx.restoreGState()
}

func fillLinearPath(_ ctx: CGContext, path: CGPath, p0: CGPoint, p1: CGPoint, colors: [CGColor], locs: [CGFloat]) {
    ctx.saveGState()
    ctx.addPath(path)
    ctx.clip()
    let grad = CGGradient(colorsSpace: cs, colors: colors as CFArray, locations: locs)!
    ctx.drawLinearGradient(grad, start: p0, end: p1, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    ctx.restoreGState()
}

func fillRadialClipped(_ ctx: CGContext, center: CGPoint, radius: CGFloat, lightOffset: CGPoint = .zero, colors: [CGColor], locs: [CGFloat]) {
    ctx.saveGState()
    let grad = CGGradient(colorsSpace: cs, colors: colors as CFArray, locations: locs)!
    let start = CGPoint(x: center.x + radius * lightOffset.x, y: center.y + radius * lightOffset.y)
    ctx.drawRadialGradient(grad, startCenter: start, startRadius: radius * 0.02, endCenter: center, endRadius: radius, options: [.drawsBeforeStartLocation])
    ctx.restoreGState()
}

func drawShadedEllipse(_ ctx: CGContext, _ rect: CGRect, cLight: CGColor, cMid: CGColor, cDark: CGColor, rim: CGColor? = nil, rot: CGFloat = 0, center: CGPoint? = nil) {
    ctx.saveGState()
    let c = center ?? CGPoint(x: rect.midX, y: rect.midY)
    ctx.translateBy(x: c.x, y: c.y)
    ctx.rotate(by: rot)
    ctx.translateBy(x: -c.x, y: -c.y)

    let path = CGPath(ellipseIn: rect, transform: nil)
    ctx.saveGState()
    ctx.addPath(path)
    ctx.clip()
    let r = max(rect.width, rect.height) * 0.72
    let grad = CGGradient(colorsSpace: cs, colors: [cLight, cMid, cDark] as CFArray, locations: [0, 0.56, 1])!
    let start = CGPoint(x: rect.midX - r * 0.24, y: rect.midY + r * 0.28)
    ctx.drawRadialGradient(grad, startCenter: start, startRadius: r * 0.04, endCenter: CGPoint(x: rect.midX, y: rect.midY), endRadius: r, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    ctx.restoreGState()

    if let rim {
        ctx.saveGState()
        ctx.addPath(path)
        ctx.clip()
        ctx.setStrokeColor(rim)
        ctx.setLineWidth(max(2.0, min(rect.width, rect.height) * 0.055))
        ctx.addPath(path)
        ctx.strokePath()
        ctx.restoreGState()
    }
    ctx.restoreGState()
}

func drawCapsule(_ ctx: CGContext, from a: CGPoint, to b: CGPoint, width: CGFloat, cLight: CGColor, cMid: CGColor, cDark: CGColor) {
    let dx = b.x - a.x, dy = b.y - a.y
    let len = hypot(dx, dy)
    let ang = atan2(dy, dx)
    ctx.saveGState()
    ctx.translateBy(x: a.x, y: a.y)
    ctx.rotate(by: ang)
    let rect = CGRect(x: -width * 0.5, y: -width * 0.5, width: len + width, height: width)
    let path = CGPath(roundedRect: rect, cornerWidth: width * 0.5, cornerHeight: width * 0.5, transform: nil)
    fillLinearPath(ctx, path: path, p0: CGPoint(x: 0, y: width * 0.5), p1: CGPoint(x: 0, y: -width * 0.5), colors: [cLight, cMid, cDark], locs: [0, 0.45, 1])
    ctx.restoreGState()
}

// -----------------------------------------------------------------------------
// 1. Hen-House Harry (back view climbing) — matched to Pixar Harry palette
// -----------------------------------------------------------------------------
func renderHarryClimb() {
    let ctx = makeCtx(512, 512)
    let skinL = col(0.99, 0.80, 0.66), skinM = col(0.92, 0.67, 0.52), skinD = col(0.70, 0.44, 0.32)
    let plaidL = col(0.97, 0.80, 0.28), plaidM = col(0.84, 0.62, 0.16), plaidD = col(0.56, 0.37, 0.08)
    let denimL = col(0.42, 0.58, 0.78), denimM = col(0.24, 0.38, 0.56), denimD = col(0.11, 0.19, 0.31)
    let capL = col(0.92, 0.30, 0.24), capM = col(0.76, 0.18, 0.14), capD = col(0.44, 0.08, 0.07)
    let bootL = col(0.66, 0.43, 0.24), bootM = col(0.46, 0.27, 0.13), bootD = col(0.23, 0.12, 0.05)
    let hairL = col(0.55, 0.38, 0.22), hairM = col(0.38, 0.24, 0.13), hairD = col(0.20, 0.11, 0.06)
    let brassL = col(0.98, 0.86, 0.46), brassD = col(0.58, 0.42, 0.14)

    // Left arm reaching high, right arm bent gripping rung
    drawCapsule(ctx, from: CGPoint(x: 205, y: 278), to: CGPoint(x: 162, y: 392), width: 46, cLight: plaidL, cMid: plaidM, cDark: plaidD)
    drawShadedEllipse(ctx, CGRect(x: 140, y: 390, width: 44, height: 42), cLight: skinL, cMid: skinM, cDark: skinD)
    drawCapsule(ctx, from: CGPoint(x: 307, y: 276), to: CGPoint(x: 356, y: 318), width: 46, cLight: plaidL, cMid: plaidM, cDark: plaidD)
    drawShadedEllipse(ctx, CGRect(x: 340, y: 310, width: 42, height: 40), cLight: skinL, cMid: skinM, cDark: skinD)

    // Plaid back shirt torso
    let shirtPath = CGPath(roundedRect: CGRect(x: 184, y: 205, width: 144, height: 112), cornerWidth: 44, cornerHeight: 44, transform: nil)
    fillLinearPath(ctx, path: shirtPath, p0: CGPoint(x: 184, y: 317), p1: CGPoint(x: 328, y: 205), colors: [plaidL, plaidM, plaidD], locs: [0, 0.52, 1])
    ctx.saveGState()
    ctx.addPath(shirtPath)
    ctx.clip()
    ctx.setStrokeColor(col(0.45, 0.25, 0.06, 0.35))
    ctx.setLineWidth(4)
    for x in stride(from: 188, to: 332, by: 18) { ctx.move(to: CGPoint(x: x, y: 200)); ctx.addLine(to: CGPoint(x: x, y: 325)) }
    for y in stride(from: 208, to: 320, by: 18) { ctx.move(to: CGPoint(x: 180, y: y)); ctx.addLine(to: CGPoint(x: 336, y: y)) }
    ctx.strokePath()
    ctx.restoreGState()

    // Legs (left straight down, right raised knee stepping up)
    drawCapsule(ctx, from: CGPoint(x: 218, y: 175), to: CGPoint(x: 210, y: 68), width: 52, cLight: denimL, cMid: denimM, cDark: denimD)
    drawCapsule(ctx, from: CGPoint(x: 294, y: 178), to: CGPoint(x: 314, y: 118), width: 52, cLight: denimL, cMid: denimM, cDark: denimD)
    drawCapsule(ctx, from: CGPoint(x: 192, y: 74), to: CGPoint(x: 228, y: 74), width: 22, cLight: col(0.62, 0.74, 0.88), cMid: denimL, cDark: denimM)
    drawCapsule(ctx, from: CGPoint(x: 298, y: 122), to: CGPoint(x: 332, y: 122), width: 22, cLight: col(0.62, 0.74, 0.88), cMid: denimL, cDark: denimM)

    // Leather boots (soles facing back)
    drawShadedEllipse(ctx, CGRect(x: 184, y: 28, width: 56, height: 50), cLight: bootL, cMid: bootM, cDark: bootD, rim: col(0.95, 0.78, 0.50, 0.25))
    drawShadedEllipse(ctx, CGRect(x: 188, y: 26, width: 48, height: 22), cLight: col(0.28, 0.16, 0.08), cMid: col(0.18, 0.10, 0.05), cDark: col(0.10, 0.05, 0.02))
    drawShadedEllipse(ctx, CGRect(x: 288, y: 80, width: 56, height: 50), cLight: bootL, cMid: bootM, cDark: bootD, rim: col(0.95, 0.78, 0.50, 0.25))
    drawShadedEllipse(ctx, CGRect(x: 292, y: 78, width: 48, height: 22), cLight: col(0.28, 0.16, 0.08), cMid: col(0.18, 0.10, 0.05), cDark: col(0.10, 0.05, 0.02))

    // Overall back trousers
    let hipPath = CGPath(roundedRect: CGRect(x: 182, y: 152, width: 148, height: 92), cornerWidth: 38, cornerHeight: 38, transform: nil)
    fillLinearPath(ctx, path: hipPath, p0: CGPoint(x: 182, y: 244), p1: CGPoint(x: 330, y: 152), colors: [denimL, denimM, denimD], locs: [0, 0.55, 1])
    ctx.saveGState()
    ctx.addPath(hipPath)
    ctx.clip()
    ctx.setStrokeColor(col(0.92, 0.78, 0.42, 0.65))
    ctx.setLineWidth(2.5)
    ctx.setLineDash(phase: 0, lengths: [6, 5])
    ctx.move(to: CGPoint(x: 256, y: 156)); ctx.addLine(to: CGPoint(x: 256, y: 242))
    ctx.strokePath()
    ctx.restoreGState()

    // Properly clipped back denim pockets
    for px in [198.0, 268.0] {
        let pPath = CGPath(roundedRect: CGRect(x: px, y: 170, width: 46, height: 42), cornerWidth: 10, cornerHeight: 10, transform: nil)
        fillLinearPath(ctx, path: pPath, p0: CGPoint(x: px, y: 212), p1: CGPoint(x: px + 46, y: 170), colors: [denimM, denimD], locs: [0, 1])
        ctx.saveGState()
        ctx.addPath(pPath)
        ctx.setStrokeColor(col(0.95, 0.80, 0.40, 0.7))
        ctx.setLineWidth(2.5)
        ctx.strokePath()
        ctx.restoreGState()
    }

    // Shoulder straps forming V + brass center button
    drawCapsule(ctx, from: CGPoint(x: 210, y: 294), to: CGPoint(x: 256, y: 234), width: 24, cLight: denimL, cMid: denimM, cDark: denimD)
    drawCapsule(ctx, from: CGPoint(x: 302, y: 294), to: CGPoint(x: 256, y: 234), width: 24, cLight: denimL, cMid: denimM, cDark: denimD)
    drawShadedEllipse(ctx, CGRect(x: 244, y: 226, width: 24, height: 24), cLight: brassL, cMid: col(0.84, 0.65, 0.24), cDark: brassD)

    // Ears, neck & fluffy brown back hair
    drawShadedEllipse(ctx, CGRect(x: 172, y: 332, width: 32, height: 38), cLight: skinL, cMid: skinM, cDark: skinD)
    drawShadedEllipse(ctx, CGRect(x: 308, y: 332, width: 32, height: 38), cLight: skinL, cMid: skinM, cDark: skinD)
    drawCapsule(ctx, from: CGPoint(x: 256, y: 298), to: CGPoint(x: 256, y: 334), width: 52, cLight: skinL, cMid: skinM, cDark: skinD)
    drawShadedEllipse(ctx, CGRect(x: 186, y: 312, width: 140, height: 112), cLight: hairL, cMid: hairM, cDark: hairD, rim: col(1, 0.85, 0.55, 0.22))
    for (tx, ty) in [(208, 316), (232, 304), (256, 300), (280, 304), (304, 316)] {
        drawShadedEllipse(ctx, CGRect(x: tx - 16, y: ty - 14, width: 32, height: 32), cLight: hairL, cMid: hairM, cDark: hairD)
    }

    // Iconic red baseball cap (back view)
    let capPath = CGPath(ellipseIn: CGRect(x: 172, y: 338, width: 168, height: 130), transform: nil)
    ctx.saveGState()
    ctx.addPath(capPath)
    ctx.clip()
    let capGrad = CGGradient(colorsSpace: cs, colors: [capL, capM, capD] as CFArray, locations: [0, 0.58, 1])!
    ctx.drawRadialGradient(capGrad, startCenter: CGPoint(x: 230, y: 438), startRadius: 6, endCenter: CGPoint(x: 256, y: 400), endRadius: 110, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    ctx.setStrokeColor(col(0.32, 0.05, 0.04, 0.40))
    ctx.setLineWidth(3)
    ctx.move(to: CGPoint(x: 256, y: 340)); ctx.addLine(to: CGPoint(x: 256, y: 468))
    ctx.move(to: CGPoint(x: 256, y: 460)); ctx.addQuadCurve(to: CGPoint(x: 196, y: 346), control: CGPoint(x: 214, y: 410))
    ctx.move(to: CGPoint(x: 256, y: 460)); ctx.addQuadCurve(to: CGPoint(x: 316, y: 346), control: CGPoint(x: 298, y: 410))
    ctx.strokePath()
    ctx.restoreGState()
    drawShadedEllipse(ctx, CGRect(x: 224, y: 340, width: 64, height: 30), cLight: hairM, cMid: hairD, cDark: col(0.14, 0.08, 0.04))
    drawCapsule(ctx, from: CGPoint(x: 220, y: 344), to: CGPoint(x: 292, y: 344), width: 14, cLight: capL, cMid: capM, cDark: capD)
    drawShadedEllipse(ctx, CGRect(x: 246, y: 454, width: 20, height: 14), cLight: capL, cMid: capM, cDark: capD)

    save(ctx, to: hiresDir.appendingPathComponent("hires_harry_climb.png"))
}

// -----------------------------------------------------------------------------
// 2. Comical 3D turquoise ostrich-hen (walk0, walk1, eat)
// -----------------------------------------------------------------------------
func renderHen(variant: String) {
    let ctx = makeCtx(512, 512)
    let tealL = col(0.30, 0.94, 0.88), tealM = col(0.08, 0.64, 0.72), tealD = col(0.03, 0.28, 0.38)
    let bellyL = col(0.68, 0.98, 0.95), bellyD = col(0.14, 0.56, 0.64)
    let wingL = col(0.24, 0.84, 0.86), wingM = col(0.05, 0.46, 0.58), wingD = col(0.02, 0.20, 0.30)
    let orgL = col(1.0, 0.72, 0.24), orgM = col(0.95, 0.48, 0.10), orgD = col(0.62, 0.22, 0.04)
    let rim = col(1.0, 0.95, 0.78, 0.22)

    let eating = (variant == "eat")
    let strideA = (variant == "walk1")

    func drawLeg(hip: CGPoint, knee: CGPoint, foot: CGPoint, darker: Bool) {
        let l = darker ? orgM : orgL, m = darker ? col(0.75, 0.32, 0.06) : orgM, d = darker ? col(0.42, 0.15, 0.02) : orgD
        drawCapsule(ctx, from: hip, to: knee, width: 17, cLight: l, cMid: m, cDark: d)
        drawCapsule(ctx, from: knee, to: foot, width: 15, cLight: l, cMid: m, cDark: d)
        drawCapsule(ctx, from: foot, to: CGPoint(x: foot.x + 38, y: foot.y - 4), width: 13, cLight: l, cMid: m, cDark: d)
        drawCapsule(ctx, from: foot, to: CGPoint(x: foot.x + 28, y: foot.y + 8), width: 11, cLight: l, cMid: m, cDark: d)
        drawCapsule(ctx, from: foot, to: CGPoint(x: foot.x - 18, y: foot.y - 2), width: 11, cLight: l, cMid: m, cDark: d)
    }

    if eating {
        drawLeg(hip: CGPoint(x: 196, y: 176), knee: CGPoint(x: 178, y: 108), foot: CGPoint(x: 196, y: 38), darker: true)
        drawLeg(hip: CGPoint(x: 226, y: 178), knee: CGPoint(x: 214, y: 108), foot: CGPoint(x: 236, y: 36), darker: false)
    } else if strideA {
        drawLeg(hip: CGPoint(x: 214, y: 178), knee: CGPoint(x: 170, y: 112), foot: CGPoint(x: 146, y: 42), darker: true)
        drawLeg(hip: CGPoint(x: 234, y: 180), knee: CGPoint(x: 256, y: 122), foot: CGPoint(x: 300, y: 52), darker: false)
    } else {
        drawLeg(hip: CGPoint(x: 214, y: 178), knee: CGPoint(x: 252, y: 120), foot: CGPoint(x: 274, y: 42), darker: true)
        drawLeg(hip: CGPoint(x: 230, y: 180), knee: CGPoint(x: 188, y: 112), foot: CGPoint(x: 182, y: 38), darker: false)
    }

    // Fluffy tail plume
    for (ang, len) in [(2.65, 76.0), (2.92, 86.0), (3.18, 70.0)] {
        let p = CGPoint(x: 146 + cos(ang) * len, y: 244 + sin(ang) * len)
        drawCapsule(ctx, from: CGPoint(x: 152, y: 240), to: p, width: 32, cLight: tealL, cMid: tealM, cDark: tealD)
    }

    // Soft plump torso (no dark internal stroke!)
    let bodyY: CGFloat = eating ? 182 : (strideA ? 188 : 180)
    drawShadedEllipse(ctx, CGRect(x: 128, y: bodyY, width: 178, height: 126), cLight: tealL, cMid: tealM, cDark: tealD, rim: rim, rot: eating ? -0.18 : 0.08)
    drawShadedEllipse(ctx, CGRect(x: 162, y: bodyY + 8, width: 116, height: 50), cLight: bellyL, cMid: tealL, cDark: bellyD, rot: eating ? -0.18 : 0.08)

    // Layered wing
    let wingLift: CGFloat = strideA ? 14 : 0
    for fi in 0..<3 {
        let fy = bodyY + 38 + wingLift + CGFloat(fi) * 15
        drawCapsule(ctx, from: CGPoint(x: 172, y: fy), to: CGPoint(x: 128 - CGFloat(fi) * 6, y: fy - 6), width: 20, cLight: wingL, cMid: wingM, cDark: wingD)
    }
    drawShadedEllipse(ctx, CGRect(x: 148, y: bodyY + 26 + wingLift, width: 124, height: 74), cLight: wingL, cMid: wingM, cDark: wingD, rot: strideA ? -0.18 : 0.10)

    // Curved neck + head
    let neckStart = CGPoint(x: 274, y: bodyY + 72)
    let headCenter: CGPoint
    if eating {
        let mid = CGPoint(x: 344, y: 206)
        headCenter = CGPoint(x: 382, y: 110)
        drawCapsule(ctx, from: neckStart, to: mid, width: 38, cLight: tealL, cMid: tealM, cDark: tealD)
        drawCapsule(ctx, from: mid, to: headCenter, width: 34, cLight: tealL, cMid: tealM, cDark: tealD)
    } else if strideA {
        let mid = CGPoint(x: 306, y: 318)
        headCenter = CGPoint(x: 336, y: 392)
        drawCapsule(ctx, from: neckStart, to: mid, width: 38, cLight: tealL, cMid: tealM, cDark: tealD)
        drawCapsule(ctx, from: mid, to: headCenter, width: 34, cLight: tealL, cMid: tealM, cDark: tealD)
    } else {
        let mid = CGPoint(x: 294, y: 326)
        headCenter = CGPoint(x: 314, y: 406)
        drawCapsule(ctx, from: neckStart, to: mid, width: 38, cLight: tealL, cMid: tealM, cDark: tealD)
        drawCapsule(ctx, from: mid, to: headCenter, width: 34, cLight: tealL, cMid: tealM, cDark: tealD)
    }

    // Tufted crest feathers
    let crestAng: CGFloat = eating ? -0.9 : 0.2
    for i in -1...1 {
        let a = CGFloat.pi * 0.65 + CGFloat(i) * 0.28 + crestAng
        let tip = CGPoint(x: headCenter.x + cos(a) * 44, y: headCenter.y + 18 + sin(a) * 44)
        drawCapsule(ctx, from: CGPoint(x: headCenter.x - 4, y: headCenter.y + 16), to: tip, width: 12, cLight: col(0.60, 1.0, 0.96), cMid: tealL, cDark: tealM)
    }

    drawShadedEllipse(ctx, CGRect(x: headCenter.x - 36, y: headCenter.y - 34, width: 74, height: 68), cLight: tealL, cMid: tealM, cDark: tealD, rim: rim)

    // Beak
    ctx.saveGState()
    ctx.translateBy(x: headCenter.x + 28, y: headCenter.y - 4)
    ctx.rotate(by: eating ? -1.18 : -0.05)
    let beakPath = CGMutablePath()
    beakPath.move(to: CGPoint(x: -6, y: 15))
    beakPath.addQuadCurve(to: CGPoint(x: 54, y: 0), control: CGPoint(x: 30, y: 14))
    beakPath.addQuadCurve(to: CGPoint(x: -6, y: -15), control: CGPoint(x: 28, y: -14))
    beakPath.closeSubpath()
    fillLinearPath(ctx, path: beakPath, p0: CGPoint(x: 0, y: 16), p1: CGPoint(x: 0, y: -16), colors: [orgL, orgM, orgD], locs: [0, 0.5, 1])
    ctx.restoreGState()

    // Expressive glossy cartoon eye
    let eyePos = CGPoint(x: headCenter.x + 12, y: headCenter.y + 8)
    drawShadedEllipse(ctx, CGRect(x: eyePos.x - 16, y: eyePos.y - 16, width: 32, height: 34), cLight: col(1, 1, 1), cMid: col(0.95, 0.97, 1), cDark: col(0.76, 0.84, 0.90))
    drawShadedEllipse(ctx, CGRect(x: eyePos.x - 4, y: eyePos.y - 9, width: 17, height: 19), cLight: col(0.18, 0.22, 0.26), cMid: col(0.05, 0.06, 0.08), cDark: col(0, 0, 0))
    ctx.setFillColor(col(1, 1, 1))
    ctx.fillEllipse(in: CGRect(x: eyePos.x + 3, y: eyePos.y + 1, width: 7, height: 7))

    save(ctx, to: hiresDir.appendingPathComponent("hires_hen_\(variant).png"))
}

// -----------------------------------------------------------------------------
// 3. Giant golden-amber Mother Duck (wings up / down)
// -----------------------------------------------------------------------------
func renderDuck(wingsUp: Bool) {
    let ctx = makeCtx(512, 512)
    let goldL = col(1.0, 0.93, 0.52), goldM = col(0.96, 0.68, 0.14), goldD = col(0.62, 0.34, 0.04)
    let creamL = col(1.0, 0.97, 0.82), creamD = col(0.86, 0.62, 0.22)
    let billL = col(1.0, 0.68, 0.22), billM = col(0.92, 0.40, 0.06), billD = col(0.56, 0.18, 0.02)
    let rim = col(1.0, 0.97, 0.78, 0.28)

    // Back wing
    let bw = CGMutablePath()
    if wingsUp {
        bw.move(to: CGPoint(x: 245, y: 270))
        bw.addQuadCurve(to: CGPoint(x: 138, y: 454), control: CGPoint(x: 230, y: 420))
        bw.addQuadCurve(to: CGPoint(x: 205, y: 266), control: CGPoint(x: 120, y: 340))
    } else {
        bw.move(to: CGPoint(x: 245, y: 238))
        bw.addQuadCurve(to: CGPoint(x: 136, y: 84), control: CGPoint(x: 222, y: 126))
        bw.addQuadCurve(to: CGPoint(x: 202, y: 244), control: CGPoint(x: 118, y: 162))
    }
    bw.closeSubpath()
    fillLinearPath(ctx, path: bw, p0: CGPoint(x: 180, y: wingsUp ? 450 : 260), p1: CGPoint(x: 180, y: wingsUp ? 250 : 80), colors: [goldM, goldD], locs: [0, 1])

    // Tucked orange feet drawn BEHIND body & foreground wing
    drawCapsule(ctx, from: CGPoint(x: 186, y: 196), to: CGPoint(x: 142, y: 148), width: 16, cLight: billL, cMid: billM, cDark: billD)
    drawCapsule(ctx, from: CGPoint(x: 214, y: 196), to: CGPoint(x: 170, y: 144), width: 16, cLight: billL, cMid: billM, cDark: billD)

    // Tail feathers
    drawCapsule(ctx, from: CGPoint(x: 152, y: 248), to: CGPoint(x: 74, y: 286), width: 38, cLight: goldL, cMid: goldM, cDark: goldD)
    drawCapsule(ctx, from: CGPoint(x: 152, y: 240), to: CGPoint(x: 68, y: 252), width: 34, cLight: goldL, cMid: goldM, cDark: goldD)

    // Plump duck body
    drawShadedEllipse(ctx, CGRect(x: 118, y: 180, width: 232, height: 144), cLight: goldL, cMid: goldM, cDark: goldD, rim: rim, rot: 0.06)
    drawShadedEllipse(ctx, CGRect(x: 154, y: 186, width: 158, height: 60), cLight: creamL, cMid: goldL, cDark: creamD, rot: 0.06)

    // Neck & fierce head
    drawCapsule(ctx, from: CGPoint(x: 312, y: 256), to: CGPoint(x: 348, y: 316), width: 58, cLight: goldL, cMid: goldM, cDark: goldD)
    let hc = CGPoint(x: 356, y: 326)
    drawShadedEllipse(ctx, CGRect(x: hc.x - 52, y: hc.y - 46, width: 104, height: 92), cLight: goldL, cMid: goldM, cDark: goldD, rim: rim)
    drawCapsule(ctx, from: CGPoint(x: hc.x - 16, y: hc.y + 42), to: CGPoint(x: hc.x - 42, y: hc.y + 68), width: 16, cLight: goldL, cMid: goldM, cDark: goldD)

    // Glossy orange duck bill
    let bill = CGMutablePath()
    bill.move(to: CGPoint(x: hc.x + 36, y: hc.y + 10))
    bill.addQuadCurve(to: CGPoint(x: hc.x + 114, y: hc.y - 8), control: CGPoint(x: hc.x + 88, y: hc.y + 16))
    bill.addQuadCurve(to: CGPoint(x: hc.x + 32, y: hc.y - 24), control: CGPoint(x: hc.x + 92, y: hc.y - 30))
    bill.closeSubpath()
    fillLinearPath(ctx, path: bill, p0: CGPoint(x: hc.x + 60, y: hc.y + 14), p1: CGPoint(x: hc.x + 60, y: hc.y - 26), colors: [billL, billM, billD], locs: [0, 0.55, 1])

    // Determined eye + eyebrow
    let ep = CGPoint(x: hc.x + 16, y: hc.y + 12)
    drawShadedEllipse(ctx, CGRect(x: ep.x - 18, y: ep.y - 16, width: 34, height: 34), cLight: col(1, 1, 1), cMid: col(0.96, 0.96, 1), cDark: col(0.80, 0.80, 0.85))
    drawShadedEllipse(ctx, CGRect(x: ep.x - 4, y: ep.y - 9, width: 17, height: 19), cLight: col(0.18, 0.14, 0.10), cMid: col(0.05, 0.04, 0.03), cDark: col(0, 0, 0))
    ctx.setFillColor(col(1, 1, 1))
    ctx.fillEllipse(in: CGRect(x: ep.x + 3, y: ep.y + 1, width: 7, height: 7))
    drawCapsule(ctx, from: CGPoint(x: ep.x - 18, y: ep.y + 22), to: CGPoint(x: ep.x + 20, y: ep.y + 10), width: 9, cLight: col(0.55, 0.30, 0.06), cMid: goldD, cDark: col(0.32, 0.15, 0.02))

    // Foreground sweeping feathered wing
    let fw = CGMutablePath()
    if wingsUp {
        fw.move(to: CGPoint(x: 266, y: 262))
        fw.addQuadCurve(to: CGPoint(x: 214, y: 472), control: CGPoint(x: 318, y: 394))
        fw.addQuadCurve(to: CGPoint(x: 112, y: 386), control: CGPoint(x: 158, y: 452))
        fw.addQuadCurve(to: CGPoint(x: 172, y: 254), control: CGPoint(x: 92, y: 316))
    } else {
        fw.move(to: CGPoint(x: 274, y: 244))
        fw.addQuadCurve(to: CGPoint(x: 218, y: 56), control: CGPoint(x: 318, y: 120))
        fw.addQuadCurve(to: CGPoint(x: 118, y: 118), control: CGPoint(x: 162, y: 54))
        fw.addQuadCurve(to: CGPoint(x: 176, y: 246), control: CGPoint(x: 94, y: 178))
    }
    fw.closeSubpath()
    fillLinearPath(ctx, path: fw, p0: CGPoint(x: 200, y: wingsUp ? 470 : 250), p1: CGPoint(x: 200, y: wingsUp ? 240 : 50), colors: [creamL, goldL, goldM, goldD], locs: [0, 0.35, 0.72, 1])
    ctx.saveGState()
    ctx.addPath(fw)
    ctx.clip()
    ctx.setStrokeColor(col(0.62, 0.34, 0.04, 0.35))
    ctx.setLineWidth(4)
    for fi in 0..<4 {
        let off = CGFloat(fi) * 26
        let fy = wingsUp ? (410 - off * 0.9) : (102 + off * 0.9)
        ctx.move(to: CGPoint(x: 132 + off * 0.7, y: fy))
        ctx.addQuadCurve(to: CGPoint(x: 246, y: wingsUp ? 270 : 236), control: CGPoint(x: 198, y: wingsUp ? 350 - off * 0.4 : 154 + off * 0.4))
    }
    ctx.strokePath()
    ctx.restoreGState()

    save(ctx, to: hiresDir.appendingPathComponent(wingsUp ? "hires_duck_up.png" : "hires_duck_down.png"))
}

// -----------------------------------------------------------------------------
// 4. Golden wheat sheaf & harvest grain mound
// -----------------------------------------------------------------------------
func renderGrain() {
    let ctx = makeCtx(512, 512)
    let wL = col(1.0, 0.94, 0.56), wM = col(0.92, 0.68, 0.16), wD = col(0.56, 0.34, 0.06)
    let seedL = col(1.0, 0.88, 0.38), seedD = col(0.68, 0.40, 0.08)

    for i in -4...4 {
        let ang = CGFloat(i) * 0.15
        let top = CGPoint(x: 256 + sin(ang) * 165, y: 120 + cos(ang) * 280)
        drawCapsule(ctx, from: CGPoint(x: 256, y: 100), to: top, width: 12, cLight: wL, cMid: wM, cDark: wD)
        for k in 0..<5 {
            let frac = 0.64 + CGFloat(k) * 0.085
            let kx = 256 + sin(ang) * 165 * frac
            let ky = 120 + cos(ang) * 280 * frac
            drawShadedEllipse(ctx, CGRect(x: kx - 13, y: ky - 11, width: 26, height: 22), cLight: wL, cMid: wM, cDark: wD, rot: -ang)
        }
    }
    drawCapsule(ctx, from: CGPoint(x: 184, y: 174), to: CGPoint(x: 328, y: 174), width: 26, cLight: col(0.96, 0.34, 0.24), cMid: col(0.76, 0.16, 0.12), cDark: col(0.42, 0.06, 0.05))
    drawShadedEllipse(ctx, CGRect(x: 238, y: 156, width: 36, height: 36), cLight: col(1.0, 0.42, 0.30), cMid: col(0.80, 0.18, 0.14), cDark: col(0.44, 0.06, 0.05))

    drawShadedEllipse(ctx, CGRect(x: 84, y: 58, width: 344, height: 112), cLight: seedL, cMid: wM, cDark: wD)
    for i in 0..<42 {
        let fx = CGFloat((i * 73) % 270) + 120
        let fy = CGFloat((i * 41) % 62) + 74
        if hypot((fx - 256) / 140.0, (fy - 104) / 48.0) < 1.0 {
            drawShadedEllipse(ctx, CGRect(x: fx - 14, y: fy - 11, width: 28, height: 22), cLight: wL, cMid: seedL, cDark: seedD, rot: CGFloat(i) * 0.4)
        }
    }
    save(ctx, to: hiresDir.appendingPathComponent("hires_grain.png"))
}

// -----------------------------------------------------------------------------
// 5. Ornate hanging wrought-iron & oak birdcage (transparent bar gaps!)
// -----------------------------------------------------------------------------
func renderCage() {
    let ctx = makeCtx(512, 640)
    let oakL = col(0.68, 0.45, 0.24), oakM = col(0.44, 0.26, 0.12), oakD = col(0.20, 0.10, 0.04)
    let ironL = col(0.44, 0.48, 0.54), ironM = col(0.18, 0.20, 0.24), ironD = col(0.06, 0.07, 0.09)
    let brassL = col(1.0, 0.90, 0.48), brassM = col(0.84, 0.62, 0.18), brassD = col(0.44, 0.28, 0.06)

    ctx.saveGState()
    ctx.setStrokeColor(brassM)
    ctx.setLineWidth(16)
    ctx.strokeEllipse(in: CGRect(x: 220, y: 556, width: 72, height: 68))
    ctx.setStrokeColor(brassL)
    ctx.setLineWidth(5)
    ctx.strokeEllipse(in: CGRect(x: 222, y: 558, width: 68, height: 64))
    ctx.restoreGState()

    drawCapsule(ctx, from: CGPoint(x: 256, y: 562), to: CGPoint(x: 256, y: 510), width: 22, cLight: brassL, cMid: brassM, cDark: brassD)

    for bx: CGFloat in [78, 137, 196, 256, 316, 375, 434] {
        drawCapsule(ctx, from: CGPoint(x: bx, y: 90), to: CGPoint(x: bx, y: 492), width: 15, cLight: ironL, cMid: ironM, cDark: ironD)
    }
    for by: CGFloat in [210, 360] {
        drawCapsule(ctx, from: CGPoint(x: 68, y: by), to: CGPoint(x: 444, y: by), width: 13, cLight: ironL, cMid: ironM, cDark: ironD)
    }
    drawCapsule(ctx, from: CGPoint(x: 56, y: 492), to: CGPoint(x: 456, y: 492), width: 42, cLight: oakL, cMid: oakM, cDark: oakD)
    drawCapsule(ctx, from: CGPoint(x: 92, y: 522), to: CGPoint(x: 420, y: 522), width: 24, cLight: oakL, cMid: oakM, cDark: oakD)
    drawCapsule(ctx, from: CGPoint(x: 56, y: 78), to: CGPoint(x: 456, y: 78), width: 46, cLight: oakL, cMid: oakM, cDark: oakD)

    for (rx, ry): (CGFloat, CGFloat) in [(78, 492), (434, 492), (78, 78), (434, 78), (256, 492), (256, 78)] {
        drawShadedEllipse(ctx, CGRect(x: rx - 13, y: ry - 13, width: 26, height: 26), cLight: brassL, cMid: brassM, cDark: brassD)
    }
    save(ctx, to: hiresDir.appendingPathComponent("hires_cage.png"))
}

// -----------------------------------------------------------------------------
// 6. Hero 1024x1024 AppIcon_artwork.png (sunlit golden-hour barn + Pixar Harry/Egg)
// -----------------------------------------------------------------------------
func renderHeroArtwork() {
    let W = 1024, H = 1024
    let ctx = makeCtx(W, H)

    fillLinearRect(ctx, rect: CGRect(x: 0, y: 0, width: W, height: H), p0: CGPoint(x: 0, y: 1024), p1: CGPoint(x: 0, y: 0), colors: [
        col(0.32, 0.16, 0.06), col(0.18, 0.08, 0.03), col(0.08, 0.03, 0.015)
    ], locs: [0, 0.55, 1])

    // Vertical oak planks with warm/cool variation
    let plankW: CGFloat = 64
    for i in 0..<16 {
        let px = CGFloat(i) * plankW
        let shade = 0.85 + 0.28 * CGFloat((i * 37) % 10) / 10.0
        fillLinearRect(ctx, rect: CGRect(x: px, y: 0, width: plankW, height: CGFloat(H)), p0: CGPoint(x: px, y: 0), p1: CGPoint(x: px + plankW, y: 0), colors: [
            col(0.14 * shade, 0.07 * shade, 0.03 * shade),
            col(0.26 * shade, 0.13 * shade, 0.05 * shade),
            col(0.12 * shade, 0.06 * shade, 0.025 * shade),
        ], locs: [0, 0.5, 1])
        ctx.setFillColor(col(0.04, 0.02, 0.01, 0.85))
        ctx.fill(CGRect(x: px, y: 0, width: 3, height: CGFloat(H)))
    }

    // Horizontal dark oak rafters
    for ry: CGFloat in [480, 910] {
        fillLinearRect(ctx, rect: CGRect(x: 0, y: ry, width: 1024, height: 34), p0: CGPoint(x: 0, y: ry + 34), p1: CGPoint(x: 0, y: ry), colors: [
            col(0.28, 0.15, 0.06), col(0.12, 0.06, 0.02)
        ], locs: [0, 1])
    }

    // Arched sunlit hayloft window (upper left)
    let win = CGMutablePath()
    win.move(to: CGPoint(x: 110, y: 650))
    win.addLine(to: CGPoint(x: 110, y: 810))
    win.addArc(center: CGPoint(x: 245, y: 810), radius: 135, startAngle: .pi, endAngle: 0, clockwise: true)
    win.addLine(to: CGPoint(x: 380, y: 650))
    win.closeSubpath()
    fillLinearPath(ctx, path: win, p0: CGPoint(x: 245, y: 945), p1: CGPoint(x: 245, y: 650), colors: [
        col(0.98, 0.84, 0.48), col(1.0, 0.96, 0.82), col(0.62, 0.82, 0.98)
    ], locs: [0, 0.52, 1])
    // Window mullion bars
    ctx.saveGState()
    ctx.addPath(win)
    ctx.clip()
    ctx.setFillColor(col(0.16, 0.08, 0.03))
    ctx.fill(CGRect(x: 238, y: 650, width: 14, height: 300))
    ctx.fill(CGRect(x: 105, y: 760, width: 280, height: 14))
    ctx.restoreGState()
    ctx.saveGState()
    ctx.addPath(win)
    ctx.setStrokeColor(col(0.16, 0.08, 0.03))
    ctx.setLineWidth(18)
    ctx.strokePath()
    ctx.restoreGState()

    // Diagonal golden volumetric sunbeam (originating neatly from arched window panes)
    let beam = CGMutablePath()
    beam.move(to: CGPoint(x: 115, y: 800))
    beam.addLine(to: CGPoint(x: 375, y: 825))
    beam.addLine(to: CGPoint(x: 920, y: 0))
    beam.addLine(to: CGPoint(x: 320, y: 0))
    beam.closeSubpath()
    fillLinearPath(ctx, path: beam, p0: CGPoint(x: 220, y: 930), p1: CGPoint(x: 680, y: 0), colors: [
        col(1.0, 0.88, 0.48, 0.42), col(1.0, 0.78, 0.34, 0.16), col(1.0, 0.68, 0.22, 0.0)
    ], locs: [0, 0.55, 1])

    // Soft ambient warm center glow
    fillRadialClipped(ctx, center: CGPoint(x: 560, y: 420), radius: 560, colors: [
        col(1.0, 0.76, 0.30, 0.22), col(1.0, 0.58, 0.16, 0.0)
    ], locs: [0, 1])

    // Wooden ladder rising on right side
    drawCapsule(ctx, from: CGPoint(x: 830, y: 200), to: CGPoint(x: 830, y: 740), width: 22, cLight: col(0.68, 0.42, 0.20), cMid: col(0.42, 0.23, 0.09), cDark: col(0.18, 0.09, 0.03))
    drawCapsule(ctx, from: CGPoint(x: 920, y: 200), to: CGPoint(x: 920, y: 740), width: 22, cLight: col(0.68, 0.42, 0.20), cMid: col(0.42, 0.23, 0.09), cDark: col(0.18, 0.09, 0.03))
    for ry in stride(from: 245, to: 720, by: 66) {
        drawCapsule(ctx, from: CGPoint(x: 832, y: CGFloat(ry)), to: CGPoint(x: 918, y: CGFloat(ry)), width: 18, cLight: col(0.80, 0.54, 0.26), cMid: col(0.52, 0.30, 0.12), cDark: col(0.24, 0.12, 0.04))
    }

    // Beveled mossy stone-and-oak catwalk platform across bottom
    fillLinearRect(ctx, rect: CGRect(x: 0, y: 0, width: 1024, height: 120), p0: CGPoint(x: 0, y: 120), p1: CGPoint(x: 0, y: 0), colors: [
        col(0.10, 0.05, 0.02), col(0.04, 0.02, 0.01)
    ], locs: [0, 1])
    fillLinearRect(ctx, rect: CGRect(x: 0, y: 112, width: 1024, height: 108), p0: CGPoint(x: 0, y: 220), p1: CGPoint(x: 0, y: 112), colors: [
        col(0.38, 0.34, 0.28), col(0.28, 0.23, 0.17), col(0.14, 0.10, 0.06)
    ], locs: [0, 0.5, 1])
    ctx.setStrokeColor(col(0.08, 0.05, 0.03, 0.7))
    ctx.setLineWidth(4)
    for sx in stride(from: 0, to: 1024, by: 128) {
        ctx.move(to: CGPoint(x: sx, y: 112)); ctx.addLine(to: CGPoint(x: sx, y: 205))
    }
    ctx.strokePath()
    // Warm sunlit moss-green top lip
    fillLinearRect(ctx, rect: CGRect(x: 0, y: 204, width: 1024, height: 28), p0: CGPoint(x: 0, y: 232), p1: CGPoint(x: 0, y: 204), colors: [
        col(0.62, 0.88, 0.32), col(0.26, 0.58, 0.18)
    ], locs: [0, 1])

    // Upper right Mother Duck inside brass-and-oak cage
    if let duck = loadCG(hiresDir.appendingPathComponent("hires_duck_down.png")) {
        ctx.draw(duck, in: CGRect(x: 616, y: 604, width: 220, height: 220))
    }
    if let cage = loadCG(hiresDir.appendingPathComponent("hires_cage.png")) {
        ctx.draw(cage, in: CGRect(x: 590, y: 556, width: 274, height: 342))
    }

    // Glowing Pixar golden egg waiting on the catwalk right of Harry
    fillRadialClipped(ctx, center: CGPoint(x: 720, y: 318), radius: 138, colors: [
        col(1.0, 0.92, 0.44, 0.72), col(1.0, 0.72, 0.16, 0.0)
    ], locs: [0, 1])
    if let egg = loadCG(hiresDir.appendingPathComponent("hires_egg.png")) {
        ctx.draw(egg, in: CGRect(x: 642, y: 224, width: 156, height: 178))
    }

    // Quirky turquoise ostrich-hen chasing from left
    if let hen = loadCG(hiresDir.appendingPathComponent("hires_hen_walk1.png")) {
        ctx.draw(hen, in: CGRect(x: 42, y: 214, width: 320, height: 320))
    }

    // Hero Pixar Harry leaping dynamically toward the golden egg!
    if let harry = loadCG(hiresDir.appendingPathComponent("hires_harry_walk1.png")) {
        ctx.draw(harry, in: CGRect(x: 256, y: 242, width: 416, height: 416))
    }

    // Floating dust motes in the sunbeam
    for i in 0..<26 {
        let mx = CGFloat((i * 197 + 130) % 820) + 80
        let my = CGFloat((i * 263 + 220) % 720) + 180
        let mr = CGFloat((i % 4) + 2) * 1.4
        fillRadialClipped(ctx, center: CGPoint(x: mx, y: my), radius: mr * 3.5, colors: [
            col(1.0, 0.96, 0.70, 0.85), col(1.0, 0.82, 0.35, 0.0)
        ], locs: [0, 1])
    }

    save(ctx, to: assetsDir.appendingPathComponent("AppIcon_artwork.png"))
}

renderHarryClimb()
renderHen(variant: "walk0")
renderHen(variant: "walk1")
renderHen(variant: "eat")
renderDuck(wingsUp: true)
renderDuck(wingsUp: false)
renderGrain()
renderCage()
renderHeroArtwork()
