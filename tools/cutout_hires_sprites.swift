import CoreImage
import Foundation
import ImageIO
import UniformTypeIdentifiers
import Vision

let args = CommandLine.arguments
guard args.count >= 2 else {
    fputs("Usage: cutout_hires_sprites.swift <output_dir>\n", stderr)
    exit(1)
}
let outDir = URL(fileURLWithPath: args[1])
try? FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)

let artifactDir = URL(fileURLWithPath: "/Users/mark/.gemini/antigravity/brain/da245df4-d942-43ac-9f84-2e64274bacd4")
let jobs: [(String, String)] = [
    ("hen_house_harry_sprite_1797719389216.jpg", "hires_harry_walk0.png"),
    ("hen_house_harry_run_sprite_1797719385336.jpg", "hires_harry_walk1.png"),
    ("golden_egg_collectible_1797719391276.jpg", "hires_egg.png"),
]

let ciCtx = CIContext(options: [.useSoftwareRenderer: false])

for (srcName, dstName) in jobs {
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
        guard let cg = ciCtx.createCGImage(outImg, from: extent, format: .RGBA8, colorSpace: CGColorSpaceCreateDeviceRGB()),
              let dest = CGImageDestinationCreateWithURL(dstURL as CFURL, UTType.png.identifier as CFString, 1, nil) else {
            fputs("ERROR: Failed to encode \(dstName)\n", stderr)
            exit(5)
        }
        CGImageDestinationAddImage(dest, cg, nil)
        CGImageDestinationFinalize(dest)
        print("  cutout: \(dstName) (\(cg.width)x\(cg.height))")
    } catch {
        fputs("ERROR: Mask generation failed on \(srcName): \(error)\n", stderr)
        exit(6)
    }
}
