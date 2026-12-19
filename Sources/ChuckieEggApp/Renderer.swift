import Metal
import MetalKit
import simd

struct SpriteInstance {
    var posSize: SIMD4<Float>
    var uv: SIMD4<Float>
    var color: SIMD4<Float>
    var extra: SIMD4<Float>
}

enum DisplayMode: Int, CaseIterable {
    case micro = 2
    var title: String { "BBC MICRO" }
}

final class FrameData {
    var clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 1)
    var world: [SpriteInstance] = []
    var hudSprites: [SpriteInstance] = []
    var hud: [SpriteInstance] = []
    var overlay: [SpriteInstance] = []
    var worldXform = SIMD4<Float>(0, 0, 1.0 / 1024.0, 1.0 / 768.0)
    var hudXform = SIMD4<Float>(0, 0, 1.0 / 1024.0, 1.0 / 768.0)
    var overlayXform = SIMD4<Float>(0, 0, 1.0 / 1024.0, 1.0 / 832.0)
    var picturePx = SIMD4<Float>(0, 0, 1024, 768)

    func reset() {
        world.removeAll(keepingCapacity: true)
        hudSprites.removeAll(keepingCapacity: true)
        hud.removeAll(keepingCapacity: true)
        overlay.removeAll(keepingCapacity: true)
    }
}

final class Renderer {
    let device: MTLDevice
    let queue: MTLCommandQueue
    let atlas: Atlas
    let outputFormat: MTLPixelFormat = .bgra8Unorm_srgb

    private let spritePSO: MTLRenderPipelineState
    private let nearestSampler: MTLSamplerState
    private let linearSampler: MTLSamplerState
    private let maxInstances = 16384
    private let frameSemaphore = DispatchSemaphore(value: 3)
    private var buffers: [MTLBuffer] = []
    private var bufferIdx = 0

    init?(device: MTLDevice) {
        self.device = device
        guard let queue = device.makeCommandQueue(),
              let atlas = Atlas(device: device),
              let lib = try? device.makeLibrary(source: Shaders.source, options: nil),
              let vFn = lib.makeFunction(name: "sprite_vert"),
              let fFn = lib.makeFunction(name: "sprite_frag") else {
            return nil
        }
        self.queue = queue
        self.atlas = atlas

        let psoDesc = MTLRenderPipelineDescriptor()
        psoDesc.vertexFunction = vFn
        psoDesc.fragmentFunction = fFn
        psoDesc.colorAttachments[0].pixelFormat = outputFormat
        psoDesc.colorAttachments[0].isBlendingEnabled = true
        psoDesc.colorAttachments[0].sourceRGBBlendFactor = .one
        psoDesc.colorAttachments[0].destinationRGBBlendFactor = .oneMinusSourceAlpha
        psoDesc.colorAttachments[0].sourceAlphaBlendFactor = .one
        psoDesc.colorAttachments[0].destinationAlphaBlendFactor = .oneMinusSourceAlpha
        guard let pso = try? device.makeRenderPipelineState(descriptor: psoDesc) else { return nil }
        self.spritePSO = pso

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

    func render(frame: FrameData, to target: MTLTexture, commandBuffer: MTLCommandBuffer, useSemaphore: Bool = true) {
        if useSemaphore { frameSemaphore.wait() }
        let buf = buffers[bufferIdx]
        bufferIdx = (bufferIdx + 1) % buffers.count

        let stride = MemoryLayout<SpriteInstance>.stride
        var offset = 0
        func upload(_ items: [SpriteInstance]) -> Int? {
            guard !items.isEmpty else { return nil }
            let count = min(items.count, maxInstances - offset / stride)
            guard count > 0 else { return nil }
            let start = offset
            items.withUnsafeBytes { raw in
                buf.contents().advanced(by: start).copyMemory(from: raw.baseAddress!, byteCount: count * stride)
            }
            offset += count * stride
            return start
        }

        let wOff = upload(frame.world)
        let hsOff = upload(frame.hudSprites)
        let hOff = upload(frame.hud)
        let oOff = upload(frame.overlay)

        let rp = MTLRenderPassDescriptor()
        rp.colorAttachments[0].texture = target
        rp.colorAttachments[0].loadAction = .clear
        rp.colorAttachments[0].storeAction = .store
        rp.colorAttachments[0].clearColor = frame.clearColor

        guard let enc = commandBuffer.makeRenderCommandEncoder(descriptor: rp) else {
            if useSemaphore { frameSemaphore.signal() }
            return
        }
        enc.setRenderPipelineState(spritePSO)
        enc.setFragmentTexture(atlas.texture, index: 0)

        // Draw picture layers inside the fitted 4:3 picture viewport
        enc.setViewport(MTLViewport(
            originX: Double(frame.picturePx.x),
            originY: Double(frame.picturePx.y),
            width: Double(frame.picturePx.z),
            height: Double(frame.picturePx.w),
            znear: 0, zfar: 1
        ))
        enc.setFragmentSamplerState(nearestSampler, index: 0)
        if let s = wOff {
            var xf = frame.worldXform
            enc.setVertexBuffer(buf, offset: s, index: 0)
            enc.setVertexBytes(&xf, length: MemoryLayout<SIMD4<Float>>.stride, index: 1)
            enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 6, instanceCount: min(frame.world.count, maxInstances))
        }
        enc.setFragmentSamplerState(linearSampler, index: 0)
        if let s = hOff {
            var xf = frame.hudXform
            enc.setVertexBuffer(buf, offset: s, index: 0)
            enc.setVertexBytes(&xf, length: MemoryLayout<SIMD4<Float>>.stride, index: 1)
            enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 6, instanceCount: min(frame.hud.count, maxInstances))
        }
        enc.setFragmentSamplerState(nearestSampler, index: 0)
        if let s = hsOff {
            var xf = frame.hudXform
            enc.setVertexBuffer(buf, offset: s, index: 0)
            enc.setVertexBytes(&xf, length: MemoryLayout<SIMD4<Float>>.stride, index: 1)
            enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 6, instanceCount: min(frame.hudSprites.count, maxInstances))
        }

        // Draw BBC function-key strip over full window
        enc.setViewport(MTLViewport(originX: 0, originY: 0, width: Double(target.width), height: Double(target.height), znear: 0, zfar: 1))
        if let s = oOff {
            var xf = frame.overlayXform
            enc.setVertexBuffer(buf, offset: s, index: 0)
            enc.setVertexBytes(&xf, length: MemoryLayout<SIMD4<Float>>.stride, index: 1)
            enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 6, instanceCount: min(frame.overlay.count, maxInstances))
        }
        enc.endEncoding()

        if useSemaphore {
            commandBuffer.addCompletedHandler { [weak self] _ in
                self?.frameSemaphore.signal()
            }
        }
    }
}
