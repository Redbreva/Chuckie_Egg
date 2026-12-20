#!/usr/bin/env python3
"""
Trims transparent padding, resizes Hi-Res sprites cleanly using CoreGraphics,
creates contact sheet assets/hires_sheet.png for visual inspection, and emits
Sources/ChuckieEggApp/SpriteBankData.swift using Swift multiline string literals
so compilation stays fast and ChuckieEgg.app remains 100% self-contained.
"""

from __future__ import annotations

import base64
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
HIRES_DIR = ROOT / "assets" / "hires"
ASSETS_DIR = ROOT / "assets"
OUT_SWIFT = ROOT / "Sources" / "ChuckieEggApp" / "SpriteBankData.swift"

SPRITE_TARGETS = {
    "hires_harry_walk0": 288,
    "hires_harry_walk_pass": 288,
    "hires_harry_walk1": 288,
    "hires_harry_climb": 288,
    "hires_hen_walk0": 320,
    "hires_hen_walk_pass": 320,
    "hires_hen_walk1": 320,
    "hires_hen_eat": 320,
    "hires_hen_climb": 320,
    "hires_duck_up": 320,
    "hires_duck_down": 320,
    "hires_egg": 192,
    "hires_grain": 192,
    "hires_cage": 320,
}


def main() -> int:
    trim_swift = r"""
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

let args = CommandLine.arguments
let srcURL = URL(fileURLWithPath: args[1])
let dstURL = URL(fileURLWithPath: args[2])
let maxDim = Int(args[3])!
let doTrim = args[4] == "trim"

guard let src = CGImageSourceCreateWithURL(srcURL as CFURL, nil),
      let cg = CGImageSourceCreateImageAtIndex(src, 0, nil) else { exit(1) }

let w = cg.width, h = cg.height
let cs = CGColorSpaceCreateDeviceRGB()
var cropped = cg
if doTrim {
    var buf = [UInt8](repeating: 0, count: w * h * 4)
    guard let ctx = CGContext(data: &buf, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                              space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { exit(1) }
    ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
    var minX = w, maxX = 0, minY = h, maxY = 0
    for y in 0..<h {
        for x in 0..<w {
            if buf[(y * w + x) * 4 + 3] > 14 {
                if x < minX { minX = x }
                if x > maxX { maxX = x }
                if y < minY { minY = y }
                if y > maxY { maxY = y }
            }
        }
    }
    guard minX <= maxX, minY <= maxY else { exit(2) }
    let pad = 4
    minX = max(0, minX - pad); minY = max(0, minY - pad)
    maxX = min(w - 1, maxX + pad); maxY = min(h - 1, maxY + pad)
    let cw = maxX - minX + 1, ch = maxY - minY + 1
    guard let c = cg.cropping(to: CGRect(x: minX, y: minY, width: cw, height: ch)) else { exit(3) }
    cropped = c
}
let cw = cropped.width, ch = cropped.height
let scale = min(1.0, Double(maxDim) / Double(max(cw, ch)))
let nw = max(1, Int((Double(cw) * scale).rounded()))
let nh = max(1, Int((Double(ch) * scale).rounded()))
guard let outCtx = CGContext(data: nil, width: nw, height: nh, bitsPerComponent: 8, bytesPerRow: nw * 4,
                             space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { exit(4) }
outCtx.interpolationQuality = .high
outCtx.draw(cropped, in: CGRect(x: 0, y: 0, width: nw, height: nh))
guard let outImg = outCtx.makeImage(),
      let dest = CGImageDestinationCreateWithURL(dstURL as CFURL, UTType.png.identifier as CFString, 1, nil) else { exit(5) }
CGImageDestinationAddImage(dest, outImg, nil)
CGImageDestinationFinalize(dest)
print("\(nw)x\(nh)")
"""
    swift_file = ROOT / "tools" / "_trim_sprite.swift"
    swift_file.write_text(trim_swift, encoding="utf-8")

    entries: list[tuple[str, str]] = []
    for name, max_dim in SPRITE_TARGETS.items():
        src = HIRES_DIR / f"{name}.png"
        dst = HIRES_DIR / f"{name}_trimmed.png"
        if not src.exists():
            sys.exit(f"Missing sprite: {src}")
        res = subprocess.run(
            ["swift", str(swift_file), str(src), str(dst), str(max_dim), "trim"],
            capture_output=True, text=True, check=True,
        )
        raw = dst.read_bytes()
        print(f"  {name}: {res.stdout.strip()}, {len(raw) // 1024} KB")
        entries.append((name, base64.b64encode(raw).decode("ascii")))

    # Pack hero AppIcon_artwork as hires_title_art (768x768) and hires_app_icon (1024x1024)
    hero_src = ASSETS_DIR / "AppIcon_artwork.png"
    hero_title_dst = HIRES_DIR / "hires_title_art_trimmed.png"
    res = subprocess.run(
        ["swift", str(swift_file), str(hero_src), str(hero_title_dst), "768", "full"],
        capture_output=True, text=True, check=True,
    )
    title_raw = hero_title_dst.read_bytes()
    print(f"  hires_title_art: {res.stdout.strip()}, {len(title_raw) // 1024} KB")
    entries.append(("hires_title_art", base64.b64encode(title_raw).decode("ascii")))

    icon_raw = hero_src.read_bytes()
    print(f"  hires_app_icon: 1024x1024, {len(icon_raw) // 1024} KB")
    entries.append(("hires_app_icon", base64.b64encode(icon_raw).decode("ascii")))

    swift_file.unlink(missing_ok=True)

    # Generate contact sheet over dark barn backdrop
    sheet_swift = r"""
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

let dir = URL(fileURLWithPath: CommandLine.arguments[1])
let outURL = URL(fileURLWithPath: CommandLine.arguments[2])
let names = [
    "hires_harry_walk0", "hires_harry_walk_pass", "hires_harry_walk1", "hires_harry_climb", "hires_egg",
    "hires_hen_walk0", "hires_hen_walk_pass", "hires_hen_walk1", "hires_hen_eat", "hires_hen_climb",
    "hires_duck_up", "hires_duck_down", "hires_grain", "hires_cage", "hires_title_art"
]
let cell = 260, cols = 5, rows = 3
let W = cols * cell, H = rows * cell
let cs = CGColorSpaceCreateDeviceRGB()
guard let ctx = CGContext(data: nil, width: W, height: H, bitsPerComponent: 8, bytesPerRow: W * 4,
                          space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { exit(1) }
ctx.setFillColor(red: 0.14, green: 0.08, blue: 0.04, alpha: 1)
ctx.fill(CGRect(x: 0, y: 0, width: W, height: H))

for (i, n) in names.enumerated() {
    let col = i % cols
    let row = rows - 1 - (i / cols)
    let box = CGRect(x: col * cell + 16, y: row * cell + 16, width: cell - 32, height: cell - 32)
    ctx.setFillColor(red: 0.22, green: 0.14, blue: 0.08, alpha: 0.7)
    ctx.fill(box)
    let u = dir.appendingPathComponent("\(n)_trimmed.png")
    if let s = CGImageSourceCreateWithURL(u as CFURL, nil),
       let cg = CGImageSourceCreateImageAtIndex(s, 0, nil) {
        let sc = min(box.width / CGFloat(cg.width), box.height / CGFloat(cg.height)) * 0.92
        let dw = CGFloat(cg.width) * sc, dh = CGFloat(cg.height) * sc
        ctx.draw(cg, in: CGRect(x: box.midX - dw / 2, y: box.midY - dh / 2, width: dw, height: dh))
    }
}
guard let out = ctx.makeImage(),
      let dest = CGImageDestinationCreateWithURL(outURL as CFURL, UTType.png.identifier as CFString, 1, nil) else { exit(2) }
CGImageDestinationAddImage(dest, out, nil)
CGImageDestinationFinalize(dest)
"""
    sheet_file = ROOT / "tools" / "_sheet.swift"
    sheet_file.write_text(sheet_swift, encoding="utf-8")
    subprocess.run(["swift", str(sheet_file), str(HIRES_DIR), str(ASSETS_DIR / "hires_sheet.png")], check=True)
    sheet_file.unlink(missing_ok=True)
    print(f"  contact sheet: {ASSETS_DIR / 'hires_sheet.png'}")

    # Emit Swift multiline string literals (fast compile, zero chained '+')
    lines = [
        "// Auto-generated by tools/pack_hires_sprites.py",
        "// Embedded self-contained 2027 Hi-Res sprite PNGs.",
        "import Foundation",
        "",
        "enum SpriteBankData {",
        "    static let atlasNames: [String] = [",
    ]
    for name, _ in entries:
        if name != "hires_app_icon":
            lines.append(f'        "{name}",')
    lines += [
        "    ]",
        "",
        "    static func pngData(named name: String) -> Data? {",
        "        guard let b64 = rawBase64[name] else { return nil }",
        "        return Data(base64Encoded: b64, options: .ignoreUnknownCharacters)",
        "    }",
        "",
        "    private static let rawBase64: [String: String] = [",
    ]
    for name, b64 in entries:
        lines.append(f'        "{name}": """')
        for i in range(0, len(b64), 120):
            lines.append(b64[i:i + 120])
        lines.append('""",')
    lines += [
        "    ]",
        "}",
        "",
    ]
    OUT_SWIFT.write_text("\n".join(lines), encoding="utf-8")
    print(f"Wrote {OUT_SWIFT} ({OUT_SWIFT.stat().st_size // 1024} KB)")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
