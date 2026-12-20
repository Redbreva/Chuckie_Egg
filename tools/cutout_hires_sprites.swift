import CoreGraphics
import CoreImage
import Foundation
import ImageIO
import UniformTypeIdentifiers
import Vision

let args = CommandLine.arguments
guard args.count >= 3 else {
    fputs("Usage: cutout_hires_sprites.swift <hires_dir> <assets_dir>\n", stderr)
    exit(1)
}
let outDir = URL(fileURLWithPath: args[1])
let assetsDir = URL(fileURLWithPath: args[2])
try? FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)
try? FileManager.default.createDirectory(at: assetsDir, withIntermediateDirectories: true)

let artifactDir = URL(fileURLWithPath: "/Users/mark/.gemini/antigravity/brain/da245df4-d942-43ac-9f84-2e64274bacd4")
let cs = CGColorSpaceCreateDeviceRGB()
let ciCtx = CIContext(options: [.useSoftwareRenderer: false])

func saveCG(_ cg: CGImage, to url: URL) {
    guard let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else {
        fputs("ERROR: Failed to create destination \(url.path)\n", stderr)
        exit(5)
    }
    CGImageDestinationAddImage(dest, cg, nil)
    CGImageDestinationFinalize(dest)
}

// 1. Vision foreground segmentation for all 7 new Pixar character/prop sprites
//    (keeps existing hires_harry_walk0.png, hires_harry_walk1.png, hires_egg.png intact)
let visionJobs: [(String, String)] = [
    ("hen_house_harry_climb_back_1797757375266.jpg", "hires_harry_climb.png"),
    ("turquoise_ostrich_hen_sprite_1797757383927.jpg", "hires_hen_walk0.png"),
    ("ostrich_hen_enemy_sprite_v2_1797757406603.jpg", "hires_hen_walk1.png"),
    ("ostrich_hen_pecking_sprite_v3_1797757419835.jpg", "hires_hen_eat.png"),
    ("mother_duck_boss_sprite_1797757449119.jpg", "hires_duck_up.png"),
    ("mother_duck_boss_sprite_v2_1797757466601.jpg", "hires_duck_down.png"),
    ("golden_grain_sheaf_prop_1797757442197.jpg", "hires_grain.png"),
    ("ostrich_hen_back_climb_v3_1797797330248.jpg", "hires_hen_climb.png"),
    ("hen_house_harry_walk_passing_v3_1797797331375.jpg", "hires_harry_walk_pass.png"),
    ("ostrich_hen_passing_walk_sprite_v2_1797797303516.jpg", "hires_hen_walk_pass.png"),
]

for (srcName, dstName) in visionJobs {
    let srcURL = artifactDir.appendingPathComponent(srcName)
    let dstURL = outDir.appendingPathComponent(dstName)
    guard let srcImage = CIImage(contentsOf: srcURL) else {
        fputs("ERROR: Failed to load \(srcURL.path)\n", stderr)
        exit(2)
    }
    let req = VNGenerateForegroundInstanceMaskRequest()
    let handler = VNImageRequestHandler(ciImage: srcImage, options: [:])
    do {
        try handler.perform([req])
    } catch {
        fputs("ERROR: Vision failed on \(srcName): \(error)\n", stderr)
        exit(3)
    }
    guard let obs = req.results?.first, !obs.allInstances.isEmpty else {
        fputs("ERROR: No foreground instance found in \(srcName)\n", stderr)
        exit(4)
    }
    do {
        let maskedBuf = try obs.generateMaskedImage(ofInstances: obs.allInstances, from: handler, croppedToInstancesExtent: false)
        let maskedCI = CIImage(cvPixelBuffer: maskedBuf)
        let extent = srcImage.extent
        let outImg = maskedCI.cropped(to: extent)
        guard let cg = ciCtx.createCGImage(outImg, from: extent, format: .RGBA8, colorSpace: cs) else {
            fputs("ERROR: Failed to encode \(dstName)\n", stderr)
            exit(5)
        }
        saveCG(cg, to: dstURL)
        print("  cutout: \(dstName) (\(cg.width)x\(cg.height))")
    } catch {
        fputs("ERROR: Mask generation failed on \(srcName): \(error)\n", stderr)
        exit(6)
    }
}

// 2. Smooth chroma-key + green despill for rustic wrought-iron birdcage
do {
    let cageURL = artifactDir.appendingPathComponent("rustic_hanging_birdcage_sprite_v2_1797757470112.jpg")
    guard let src = CGImageSourceCreateWithURL(cageURL as CFURL, nil),
          let cg = CGImageSourceCreateImageAtIndex(src, 0, nil) else {
        fputs("ERROR: Failed to load birdcage source\n", stderr)
        exit(7)
    }
    let w = cg.width, h = cg.height
    var rgba = [UInt8](repeating: 0, count: w * h * 4)
    guard let ctx = CGContext(
        data: &rgba, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
        space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ) else { exit(8) }
    ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))

    var out = [UInt8](repeating: 0, count: w * h * 4)
    for i in stride(from: 0, to: w * h * 4, by: 4) {
        let r = Float(rgba[i]) / 255.0
        let g = Float(rgba[i + 1]) / 255.0
        let b = Float(rgba[i + 2]) / 255.0
        let maxRB = max(r, b)
        let greenness = g - maxRB

        // Smooth alpha ramp: fully transparent above 0.34, fully opaque below 0.10
        let t = max(0.0, min(1.0, (greenness - 0.10) / 0.24))
        let alpha = 1.0 - t

        // Despill subtle green bounce along dark iron bars & oak edges
        let despilledG = min(g, maxRB + 0.03 * (1.0 - t))
        // Premultiply cleanly
        out[i]     = UInt8(max(0, min(255, (r * alpha * 255.0).rounded())))
        out[i + 1] = UInt8(max(0, min(255, (despilledG * alpha * 255.0).rounded())))
        out[i + 2] = UInt8(max(0, min(255, (b * alpha * 255.0).rounded())))
        out[i + 3] = UInt8(max(0, min(255, (alpha * 255.0).rounded())))
    }

    guard let outCtx = CGContext(
        data: &out, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
        space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ), let outCG = outCtx.makeImage() else { exit(9) }
    saveCG(outCG, to: outDir.appendingPathComponent("hires_cage.png"))
    print("  chroma-key: hires_cage.png (\(w)x\(h))")
}

// 3. Resize hero key-art cleanly to 1024x1024 PNG at assets/AppIcon_artwork.png
do {
    let heroURL = artifactDir.appendingPathComponent("chuckie_egg_hero_key_art_1797757381912.jpg")
    guard let src = CGImageSourceCreateWithURL(heroURL as CFURL, nil),
          let cg = CGImageSourceCreateImageAtIndex(src, 0, nil) else {
        fputs("ERROR: Failed to load hero key art\n", stderr)
        exit(10)
    }
    let size = 1024
    guard let ctx = CGContext(
        data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: size * 4,
        space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ) else { exit(11) }
    ctx.interpolationQuality = .high
    ctx.draw(cg, in: CGRect(x: 0, y: 0, width: size, height: size))
    guard let outCG = ctx.makeImage() else { exit(12) }
    saveCG(outCG, to: assetsDir.appendingPathComponent("AppIcon_artwork.png"))
    print("  hero art: AppIcon_artwork.png (\(size)x\(size))")
}
