import BBCFrame
import ChuckieEggCore
import CoreGraphics
import Foundation
import ImageIO
import Metal
import UniformTypeIdentifiers

enum SnapshotRunner {
    static func run(outputDir: URL) {
        try? FileManager.default.createDirectory(at: outputDir, withIntermediateDirectories: true)
        guard let device = MTLCreateSystemDefaultDevice(),
              let renderer = Renderer(device: device) else {
            fputs("SnapshotRunner: Metal unavailable\n", stderr)
            exit(1)
        }

        let w = 2048, h = 1664
        let desc = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: renderer.outputFormat, width: w, height: h, mipmapped: false
        )
        desc.usage = [.renderTarget, .shaderRead]
        desc.storageMode = .shared
        guard let target = device.makeTexture(descriptor: desc) else { exit(1) }

        let viewSize = FrameLayout.logical
        let layout = FrameLayout.fit(viewSize)
        let input = InputManager()
        let audio = AudioEngine()
        audio.soundEnabled = false
        audio.musicEnabled = false

        let shots: [(String, DisplayMode, (GameScene) -> Void)] = [
            ("00_title.png", .modern, { _ in }),
            ("01_high_scores.png", .modern, { $0.activePage = .scores }),
            ("02_controls.png", .modern, { $0.activePage = .controls }),
            ("03_briefing.png", .modern, { $0.activePage = .briefing }),
            ("04_level1.png", .modern, { $0.game.configureSnapshotScene("level1") }),
            ("05_level3_lifts.png", .modern, { $0.game.configureSnapshotScene("level3_lifts") }),
            ("06_round1_duck.png", .modern, { $0.game.configureSnapshotScene("round1_duck") }),
            ("07_paused.png", .modern, { $0.game.configureSnapshotScene("paused") }),
            ("09_title_bbc.png", .micro, { _ in }),
            ("08_bbc_micro.png", .micro, { $0.game.configureSnapshotScene("level1") }),
        ]

        let frame = FrameData()
        for (name, mode, setup) in shots {
            let tmpHS = HighScores(fileURL: outputDir.appendingPathComponent(".snap_hs.json"))
            let game = ChuckieEggGame(highScores: tmpHS)
            let scene = GameScene(renderer: renderer, audio: audio, input: input, game: game)
            scene.hostViewSize = viewSize
            scene.stripRect = layout.strip
            scene.controllerSession.selectMode(.keys)
            scene.playerCount = 1
            scene.displayMode = mode
            scene.animTime = 1.4
            setup(scene)

            scene.buildFrame(into: frame)
            frame.picturePx = layout.picturePixels(viewSize: viewSize, targetWidth: w, targetHeight: h)

            guard let cb = renderer.queue.makeCommandBuffer() else { continue }
            renderer.render(frame: frame, to: target, commandBuffer: cb, useSemaphore: false)
            cb.commit()
            cb.waitUntilCompleted()

            saveTexture(target, to: outputDir.appendingPathComponent(name))
            print("  snapshot: \(name)")
        }
        try? FileManager.default.removeItem(at: outputDir.appendingPathComponent(".snap_hs.json"))
    }

    private static func saveTexture(_ tex: MTLTexture, to url: URL) {
        let w = tex.width, h = tex.height
        var bgra = [UInt8](repeating: 0, count: w * h * 4)
        tex.getBytes(&bgra, bytesPerRow: w * 4, from: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0)
        var rgba = [UInt8](repeating: 255, count: w * h * 4)
        for i in stride(from: 0, to: bgra.count, by: 4) {
            rgba[i] = bgra[i + 2]; rgba[i + 1] = bgra[i + 1]; rgba[i + 2] = bgra[i]; rgba[i + 3] = 255
        }
        let cs = CGColorSpaceCreateDeviceRGB()
        guard let provider = CGDataProvider(data: Data(rgba) as CFData),
              let img = CGImage(
                width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4,
                space: cs, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent
              ),
              let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else { return }
        CGImageDestinationAddImage(dest, img, nil)
        CGImageDestinationFinalize(dest)
    }
}
