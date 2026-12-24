import BBCFrame
import Metal
import MetalKit
import simd

struct SpriteInstance {
    var posSize: SIMD4<Float>
    var uv: SIMD4<Float>
    var color: SIMD4<Float>
    var extra: SIMD4<Float>
}

struct BackdropUniforms {
    var params = SIMD4<Float>(0, 0, 0, 0) // x: time, y: mood (0..3), z: duckLoose, w: clockFrozen
    var res = SIMD4<Float>(1024, 768, 24, 44)
    var lightPos: (SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>,
                   SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>) =
        (.zero, .zero, .zero, .zero, .zero, .zero, .zero, .zero)
    var lightCol: (SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>,
                   SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>) =
        (.zero, .zero, .zero, .zero, .zero, .zero, .zero, .zero)

    mutating func setLight(_ i: Int, pos: SIMD4<Float>, col: SIMD4<Float>) {
        switch i {
        case 0: lightPos.0 = pos; lightCol.0 = col
        case 1: lightPos.1 = pos; lightCol.1 = col
        case 2: lightPos.2 = pos; lightCol.2 = col
        case 3: lightPos.3 = pos; lightCol.3 = col
        case 4: lightPos.4 = pos; lightCol.4 = col
        case 5: lightPos.5 = pos; lightCol.5 = col
        case 6: lightPos.6 = pos; lightCol.6 = col
        case 7: lightPos.7 = pos; lightCol.7 = col
        default: break
        }
    }
}

struct CompositeUniforms {
    var flash = SIMD4<Float>(1, 0.85, 0.45, 0)
    var shake = SIMD4<Float>(0, 0, 0.42, 0.34) // xy uv shake, z bloom strength, w vignette
}

enum DisplayMode: Int, CaseIterable {
    case modern = 0, micro = 2

    var title: String {
        switch self {
        case .modern: return "HI-RES"
        case .micro: return "BBC MICRO"
        }
    }
}

final class FrameData {
    var clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 1)
    var backdrop: BackdropUniforms?
    var world: [SpriteInstance] = []
    var worldAdditive: [SpriteInstance] = []
    var hudSprites: [SpriteInstance] = []
    var hud: [SpriteInstance] = []
    var overlay: [SpriteInstance] = []
    var composite = CompositeUniforms()
    /// The title page: the picture is blurred a little behind the lettering.
    var soft = false
    var worldXform = SIMD4<Float>(0, 0, 1.0 / 1024.0, 1.0 / 768.0)
    var hudXform = SIMD4<Float>(0, 0, 1.0 / 1024.0, 1.0 / 768.0)
    var overlayXform = SIMD4<Float>(0, 0, 1.0 / 1024.0, 1.0 / 832.0)
    var picturePx = SIMD4<Float>(0, 0, 1024, 768)

    func reset() {
        backdrop = nil
        world.removeAll(keepingCapacity: true)
        worldAdditive.removeAll(keepingCapacity: true)
        hudSprites.removeAll(keepingCapacity: true)
        hud.removeAll(keepingCapacity: true)
        overlay.removeAll(keepingCapacity: true)
        composite = CompositeUniforms()
        soft = false
    }
}

final class Renderer {
    let device: MTLDevice
    let queue: MTLCommandQueue
    let atlas: Atlas
    let outputFormat: MTLPixelFormat = .bgra8Unorm_srgb
    let hdrFormat: MTLPixelFormat = .rgba16Float

    private let backdropPSO: MTLRenderPipelineState
    private let hdrSpritePSO: MTLRenderPipelineState
    private let hdrAdditivePSO: MTLRenderPipelineState
    private let prefilterPSO: MTLRenderPipelineState
    private let downPSO: MTLRenderPipelineState
    private let upPSO: MTLRenderPipelineState
    private let compositePSO: MTLRenderPipelineState
    private let outputSpritePSO: MTLRenderPipelineState

    private let titleBlur: TitleBlur
    private let nearestSampler: MTLSamplerState
    private let linearSampler: MTLSamplerState

    private var sceneTex: MTLTexture?
    private var bloomTex: [MTLTexture] = []
    private var sceneSize = (w: 0, h: 0)

    private let maxInstances = 24_000
    private let frameSemaphore = DispatchSemaphore(value: 3)
    private var buffers: [MTLBuffer] = []
    private var bufferIdx = 0

    init?(device: MTLDevice) {
        self.device = device
        guard let queue = device.makeCommandQueue(),
              let atlas = Atlas(device: device),
              let lib = try? device.makeLibrary(source: Shaders.source, options: nil) else {
            return nil
        }
        self.queue = queue
        titleBlur = TitleBlur(device: device)
        self.atlas = atlas

        func fsPSO(_ frag: String, format: MTLPixelFormat) -> MTLRenderPipelineState? {
            let d = MTLRenderPipelineDescriptor()
            d.vertexFunction = lib.makeFunction(name: "fullscreenVertex")
            d.fragmentFunction = lib.makeFunction(name: frag)
            d.colorAttachments[0].pixelFormat = format
            return try? device.makeRenderPipelineState(descriptor: d)
        }
        func spPSO(format: MTLPixelFormat, additive: Bool) -> MTLRenderPipelineState? {
            let d = MTLRenderPipelineDescriptor()
            d.vertexFunction = lib.makeFunction(name: "sprite_vert")
            d.fragmentFunction = lib.makeFunction(name: "sprite_frag")
            let att = d.colorAttachments[0]!
            att.pixelFormat = format
            att.isBlendingEnabled = true
            att.rgbBlendOperation = .add
            att.alphaBlendOperation = .add
            att.sourceRGBBlendFactor = .one
            att.destinationRGBBlendFactor = additive ? .one : .oneMinusSourceAlpha
            att.sourceAlphaBlendFactor = .one
            att.destinationAlphaBlendFactor = additive ? .one : .oneMinusSourceAlpha
            return try? device.makeRenderPipelineState(descriptor: d)
        }

        guard let bp = fsPSO("barn_backdrop_frag", format: hdrFormat),
              let hs = spPSO(format: hdrFormat, additive: false),
              let ha = spPSO(format: hdrFormat, additive: true),
              let pf = fsPSO("bloom_prefilter_frag", format: hdrFormat),
              let dn = fsPSO("bloom_down_frag", format: hdrFormat),
              let up = fsPSO("bloom_up_frag", format: hdrFormat),
              let cp = fsPSO("composite_frag", format: outputFormat),
              let os = spPSO(format: outputFormat, additive: false) else {
            return nil
        }
        backdropPSO = bp
        hdrSpritePSO = hs
        hdrAdditivePSO = ha
        prefilterPSO = pf
        downPSO = dn
        upPSO = up
        compositePSO = cp
        outputSpritePSO = os

        let ns = MTLSamplerDescriptor()
        ns.minFilter = .nearest; ns.magFilter = .nearest
        ns.sAddressMode = .clampToEdge; ns.tAddressMode = .clampToEdge
        let ls = MTLSamplerDescriptor()
        ls.minFilter = .linear; ls.magFilter = .linear
        ls.sAddressMode = .clampToEdge; ls.tAddressMode = .clampToEdge
        guard let nSamp = device.makeSamplerState(descriptor: ns),
              let lSamp = device.makeSamplerState(descriptor: ls) else { return nil }
        self.nearestSampler = nSamp
        self.linearSampler = lSamp

        let stride = MemoryLayout<SpriteInstance>.stride
        for _ in 0..<3 {
            guard let b = device.makeBuffer(length: maxInstances * stride, options: .storageModeShared) else { return nil }
            buffers.append(b)
        }
    }

    private func ensureHDRTargets(width: Int, height: Int) {
        let w = max(64, width), h = max(64, height)
        if sceneSize.w == w && sceneSize.h == h && sceneTex != nil && bloomTex.count == 4 { return }
        sceneSize = (w, h)
        func mk(_ tw: Int, _ th: Int) -> MTLTexture {
            let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: hdrFormat, width: max(1, tw), height: max(1, th), mipmapped: false)
            d.usage = [.renderTarget, .shaderRead]
            d.storageMode = .private
            return device.makeTexture(descriptor: d)!
        }
        sceneTex = mk(w, h)
        bloomTex = [
            mk(w / 2, h / 2),
            mk(w / 4, h / 4),
            mk(w / 8, h / 8),
            mk(w / 16, h / 16),
        ]
    }

    func render(frame: FrameData, to target: MTLTexture, commandBuffer cb: MTLCommandBuffer, useSemaphore: Bool = true) {
        if useSemaphore {
            frameSemaphore.wait()
            cb.addCompletedHandler { [weak self] _ in self?.frameSemaphore.signal() }
        }

        let buf = buffers[bufferIdx]
        bufferIdx = (bufferIdx + 1) % buffers.count
        let ptr = buf.contents().bindMemory(to: SpriteInstance.self, capacity: maxInstances)
        var cursor = 0

        func encodeSprites(_ enc: MTLRenderCommandEncoder, pso: MTLRenderPipelineState, items: [SpriteInstance], xform: SIMD4<Float>, viewport: MTLViewport, sampler: MTLSamplerState) {
            guard !items.isEmpty else { return }
            let count = min(items.count, maxInstances - cursor)
            guard count > 0 else { return }
            items.withUnsafeBufferPointer { src in
                ptr.advanced(by: cursor).update(from: src.baseAddress!, count: count)
            }
            var xf = xform
            enc.setViewport(viewport)
            enc.setRenderPipelineState(pso)
            enc.setVertexBuffer(buf, offset: cursor * MemoryLayout<SpriteInstance>.stride, index: 0)
            enc.setVertexBytes(&xf, length: MemoryLayout<SIMD4<Float>>.stride, index: 1)
            enc.setFragmentTexture(atlas.texture, index: 0)
            enc.setFragmentSamplerState(sampler, index: 0)
            enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 6, instanceCount: count)
            cursor += count
        }

        let fullVP = MTLViewport(originX: 0, originY: 0, width: Double(target.width), height: Double(target.height), znear: 0, zfar: 1)
        let picVP = MTLViewport(
            originX: Double(frame.picturePx.x),
            originY: Double(frame.picturePx.y),
            width: Double(max(1, frame.picturePx.z)),
            height: Double(max(1, frame.picturePx.w)),
            znear: 0, zfar: 1
        )

        if var bd = frame.backdrop {
            // ---------------- 2027 Hi-Res HDR + Bloom Pipeline ----------------
            ensureHDRTargets(width: Int(picVP.width.rounded()), height: Int(picVP.height.rounded()))
            guard let scene = sceneTex, bloomTex.count == 4 else { return }
            let sceneVP = MTLViewport(originX: 0, originY: 0, width: Double(scene.width), height: Double(scene.height), znear: 0, zfar: 1)

            // 1. Render volumetric barn backdrop + HDR world sprites + additive particles
            let sRP = MTLRenderPassDescriptor()
            sRP.colorAttachments[0].texture = scene
            sRP.colorAttachments[0].loadAction = .clear
            sRP.colorAttachments[0].storeAction = .store
            sRP.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 1)
            if let enc = cb.makeRenderCommandEncoder(descriptor: sRP) {
                enc.setViewport(sceneVP)
                enc.setRenderPipelineState(backdropPSO)
                enc.setFragmentBytes(&bd, length: MemoryLayout<BackdropUniforms>.stride, index: 0)
                enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)

                encodeSprites(enc, pso: hdrSpritePSO, items: frame.world, xform: frame.worldXform, viewport: sceneVP, sampler: linearSampler)
                encodeSprites(enc, pso: hdrAdditivePSO, items: frame.worldAdditive, xform: frame.worldXform, viewport: sceneVP, sampler: linearSampler)
                enc.endEncoding()
            }

            // 2. 4-level HDR bloom prefilter + downsample
            let seen = frame.soft ? titleBlur.encode(scene, in: cb) : scene
            func fsPass(src: MTLTexture, blur: MTLTexture? = nil, dst: MTLTexture, pso: MTLRenderPipelineState) {
                let rp = MTLRenderPassDescriptor()
                rp.colorAttachments[0].texture = dst
                rp.colorAttachments[0].loadAction = .dontCare
                rp.colorAttachments[0].storeAction = .store
                guard let enc = cb.makeRenderCommandEncoder(descriptor: rp) else { return }
                enc.setViewport(MTLViewport(originX: 0, originY: 0, width: Double(dst.width), height: Double(dst.height), znear: 0, zfar: 1))
                enc.setRenderPipelineState(pso)
                enc.setFragmentTexture(src, index: 0)
                if let blur { enc.setFragmentTexture(blur, index: 1) }
                enc.setFragmentSamplerState(linearSampler, index: 0)
                enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
                enc.endEncoding()
            }
            fsPass(src: scene, dst: bloomTex[0], pso: prefilterPSO)
            fsPass(src: bloomTex[0], dst: bloomTex[1], pso: downPSO)
            fsPass(src: bloomTex[1], dst: bloomTex[2], pso: downPSO)
            fsPass(src: bloomTex[2], dst: bloomTex[3], pso: downPSO)
            fsPass(src: bloomTex[2], blur: bloomTex[3], dst: bloomTex[2], pso: upPSO)
            fsPass(src: bloomTex[1], blur: bloomTex[2], dst: bloomTex[1], pso: upPSO)
            fsPass(src: bloomTex[0], blur: bloomTex[1], dst: bloomTex[0], pso: upPSO)

            // 3. ACES tone-mapped composite into picture viewport + HUD + crisp F-key strip
            let outRP = MTLRenderPassDescriptor()
            outRP.colorAttachments[0].texture = target
            outRP.colorAttachments[0].loadAction = .clear
            outRP.colorAttachments[0].storeAction = .store
            outRP.colorAttachments[0].clearColor = frame.clearColor
            if let enc = cb.makeRenderCommandEncoder(descriptor: outRP) {
                enc.setViewport(picVP)
                enc.setRenderPipelineState(compositePSO)
                enc.setFragmentTexture(seen, index: 0)
                enc.setFragmentTexture(bloomTex[0], index: 1)
                var cu = frame.composite
                enc.setFragmentBytes(&cu, length: MemoryLayout<CompositeUniforms>.stride, index: 0)
                enc.setFragmentSamplerState(linearSampler, index: 0)
                enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)

                encodeSprites(enc, pso: outputSpritePSO, items: frame.hud, xform: frame.hudXform, viewport: picVP, sampler: linearSampler)
                encodeSprites(enc, pso: outputSpritePSO, items: frame.hudSprites, xform: frame.hudXform, viewport: picVP, sampler: linearSampler)
                encodeSprites(enc, pso: outputSpritePSO, items: frame.overlay, xform: frame.overlayXform, viewport: fullVP, sampler: linearSampler)
                enc.endEncoding()
            }
        } else {
            // ---------------- Authentic BBC Micro MODE 2 Direct Path ----------------
            let rp = MTLRenderPassDescriptor()
            rp.colorAttachments[0].texture = target
            rp.colorAttachments[0].loadAction = .clear
            rp.colorAttachments[0].storeAction = .store
            rp.colorAttachments[0].clearColor = frame.clearColor
            if let enc = cb.makeRenderCommandEncoder(descriptor: rp) {
                encodeSprites(enc, pso: outputSpritePSO, items: frame.world, xform: frame.worldXform, viewport: picVP, sampler: nearestSampler)
                encodeSprites(enc, pso: outputSpritePSO, items: frame.hud, xform: frame.hudXform, viewport: picVP, sampler: linearSampler)
                encodeSprites(enc, pso: outputSpritePSO, items: frame.hudSprites, xform: frame.hudXform, viewport: picVP, sampler: nearestSampler)
                encodeSprites(enc, pso: outputSpritePSO, items: frame.overlay, xform: frame.overlayXform, viewport: fullVP, sampler: linearSampler)
                enc.endEncoding()
            }
        }
    }
}
