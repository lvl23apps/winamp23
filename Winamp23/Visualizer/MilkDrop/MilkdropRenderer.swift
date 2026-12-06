//
//  MilkdropRenderer.swift
//  Winamp23
//
//  Milestone 3 of the native MilkDrop engine: a per-frame/per-pixel warp mesh.
//  Each frame the preset's per_frame code runs once, then per_pixel runs for
//  every vertex of a grid to compute where it samples the previous frame. That
//  warped feedback (with decay) plus the audio waveform is the classic look.
//  NS-EEL drives it all; HLSL warp/comp shaders arrive in a later milestone.
//

import MetalKit
import QuartzCore
import simd

/// Shared Metal device + queue. The GPU "connects" on the first command
/// submission, which — if it happens when the MilkDrop window first opens during
/// playback — can glitch CoreAudio. `prewarm()` forces that connection (and the
/// shader/PSO compilation) at launch, before any audio is playing.
enum VisualizerMetal {
    static let device: MTLDevice? = MTLCreateSystemDefaultDevice()
    static let commandQueue: MTLCommandQueue? = device?.makeCommandQueue()

    static func prewarm() {
        guard let device, let commandQueue else { return }

        // Warm shader + pipeline-state compilation.
        if let library = device.makeDefaultLibrary() {
            let desc = MTLRenderPipelineDescriptor()
            desc.vertexFunction = library.makeFunction(name: "fullscreen_vertex")
            desc.fragmentFunction = library.makeFunction(name: "blur_fragment")
            desc.colorAttachments[0].pixelFormat = .rgba16Float
            _ = try? device.makeRenderPipelineState(descriptor: desc)
        }

        // Force the GPU connection with a real (tiny) command submission.
        let texDesc = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .bgra8Unorm, width: 16, height: 16, mipmapped: false)
        texDesc.usage = [.renderTarget]
        guard let texture = device.makeTexture(descriptor: texDesc),
              let commandBuffer = commandQueue.makeCommandBuffer() else { return }
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = texture
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].storeAction = .store
        pass.colorAttachments[0].clearColor = MTLClearColorMake(0, 0, 0, 1)
        commandBuffer.makeRenderCommandEncoder(descriptor: pass)?.endEncoding()
        commandBuffer.commit()
        commandBuffer.waitUntilCompleted()
    }
}

final class MilkdropRenderer: NSObject, MTKViewDelegate {
    private let player: AudioPlayer
    private let controller: MilkdropController
    private let device: MTLDevice
    private let commandQueue: MTLCommandQueue

    private var meshPipeline: MTLRenderPipelineState!
    private var wavePipeline: MTLRenderPipelineState!
    private var presentPipeline: MTLRenderPipelineState!
    private var blurPipeline: MTLRenderPipelineState!
    private var blendPipeline: MTLRenderPipelineState!
    /// Holds the outgoing preset's composite during a cross-fade.
    private var blendTex: MTLTexture?

    // Down-sampled Gaussian blur levels of the frame (GetBlur1/2/3) + scratch
    // textures for the horizontal pass at each level.
    private var blur: [MTLTexture] = []
    private var blurScratch: [MTLTexture] = []

    private let drawableFormat: MTLPixelFormat
    private var compSampler: MTLSamplerState?
    /// Runtime-compiled composite pipelines, keyed by preset identity (nil = no
    /// comp shader, or it failed to translate/compile → use the gamma present).
    private var compPipelineCache: [ObjectIdentifier: MTLRenderPipelineState?] = [:]

    // Ping-pong accumulation textures (rgba16Float).
    private var feedback: [MTLTexture] = []
    private var currentIndex = 0

    private var waveBuffer: MTLBuffer?
    private var meshVertexBuffer: MTLBuffer?
    private var meshIndexBuffer: MTLBuffer?
    private var meshIndexCount = 0

    // Warp grid resolution (vertices = (meshX+1) * (meshY+1)).
    private let meshX = 32
    private let meshY = 24
    private struct MeshVertex {
        var pos = SIMD2<Float>()     // clip space
        var uv = SIMD2<Float>()      // warped source UV
        var uvOrig = SIMD2<Float>()  // original screen UV
    }
    private var meshVertices: [MeshVertex] = []

    /// Runtime-compiled warp pipelines, keyed by preset identity (nil = no warp
    /// shader / failed → use the built-in mesh warp).
    private var warpPipelineCache: [ObjectIdentifier: MTLRenderPipelineState?] = [:]

    private let startTime = CACurrentMediaTime()
    private var lastTime = CACurrentMediaTime()
    private var frameCount = 0

    init?(player: AudioPlayer, controller: MilkdropController, pixelFormat: MTLPixelFormat) {
        guard let device = VisualizerMetal.device,
              let queue = device.makeCommandQueue(),
              let library = device.makeDefaultLibrary() else { return nil }
        self.player = player
        self.controller = controller
        self.device = device
        self.commandQueue = queue
        self.drawableFormat = pixelFormat
        super.init()
        buildPipelines(library: library, drawableFormat: pixelFormat)
        buildMeshIndices()

        let samplerDesc = MTLSamplerDescriptor()
        samplerDesc.minFilter = .linear
        samplerDesc.magFilter = .linear
        samplerDesc.sAddressMode = .clampToEdge
        samplerDesc.tAddressMode = .clampToEdge
        compSampler = device.makeSamplerState(descriptor: samplerDesc)
    }

    /// Returns the runtime-compiled composite pipeline for a preset (compiled
    /// once, then cached), or nil to use the built-in gamma present.
    private func compPipeline(for preset: MilkdropPreset) -> MTLRenderPipelineState? {
        let key = ObjectIdentifier(preset)
        if let cached = compPipelineCache[key] { return cached }
        guard !preset.compShaderSource.isEmpty else { compPipelineCache[key] = .some(nil); return nil }

        let source = ShaderTranslator.translateComp(preset.compShaderSource)
        let pipeline: MTLRenderPipelineState? = {
            guard let lib = try? device.makeLibrary(source: source, options: nil),
                  let vfn = lib.makeFunction(name: "comp_vertex_dynamic"),
                  let ffn = lib.makeFunction(name: "comp_fragment_dynamic") else { return nil }
            let desc = MTLRenderPipelineDescriptor()
            desc.vertexFunction = vfn
            desc.fragmentFunction = ffn
            desc.colorAttachments[0].pixelFormat = drawableFormat
            return try? device.makeRenderPipelineState(descriptor: desc)
        }()
        compPipelineCache[key] = .some(pipeline)
        return pipeline
    }

    /// Runtime-compiled warp pipeline for a preset, or nil to use the built-in
    /// mesh warp.
    private func warpPipeline(for preset: MilkdropPreset) -> MTLRenderPipelineState? {
        let key = ObjectIdentifier(preset)
        if let cached = warpPipelineCache[key] { return cached }
        guard !preset.warpShaderSource.isEmpty else { warpPipelineCache[key] = .some(nil); return nil }

        let source = ShaderTranslator.translateWarp(preset.warpShaderSource)
        let pipeline: MTLRenderPipelineState? = {
            guard let lib = try? device.makeLibrary(source: source, options: nil),
                  let vfn = lib.makeFunction(name: "warp_vertex_dynamic"),
                  let ffn = lib.makeFunction(name: "warp_fragment_dynamic") else { return nil }
            let desc = MTLRenderPipelineDescriptor()
            desc.vertexFunction = vfn
            desc.fragmentFunction = ffn
            desc.colorAttachments[0].pixelFormat = .rgba16Float // accumulation target
            return try? device.makeRenderPipelineState(descriptor: desc)
        }()
        warpPipelineCache[key] = .some(pipeline)
        return pipeline
    }

    var metalDevice: MTLDevice { device }

    private func buildPipelines(library: MTLLibrary, drawableFormat: MTLPixelFormat) {
        let accum: MTLPixelFormat = .rgba16Float

        func pipeline(_ vertex: String, _ fragment: String, _ format: MTLPixelFormat,
                      blend: Bool = false) -> MTLRenderPipelineState? {
            let desc = MTLRenderPipelineDescriptor()
            desc.vertexFunction = library.makeFunction(name: vertex)
            desc.fragmentFunction = library.makeFunction(name: fragment)
            desc.colorAttachments[0].pixelFormat = format
            if blend, let a = desc.colorAttachments[0] {
                a.isBlendingEnabled = true
                a.rgbBlendOperation = .add
                a.sourceRGBBlendFactor = .sourceAlpha
                a.destinationRGBBlendFactor = .oneMinusSourceAlpha
            }
            return try? device.makeRenderPipelineState(descriptor: desc)
        }

        meshPipeline = pipeline("mesh_warp_vertex", "mesh_warp_fragment", accum)
        wavePipeline = pipeline("wave_vertex", "wave_fragment", accum, blend: true)
        presentPipeline = pipeline("fullscreen_vertex", "present_fragment", drawableFormat)
        blurPipeline = pipeline("fullscreen_vertex", "blur_fragment", accum)
        blendPipeline = pipeline("fullscreen_vertex", "overlay_fragment", drawableFormat, blend: true)
    }

    /// Static triangle indices for the warp grid.
    private func buildMeshIndices() {
        var indices: [UInt16] = []
        let stride = meshX + 1
        for gy in 0..<meshY {
            for gx in 0..<meshX {
                let v00 = UInt16(gy * stride + gx)
                let v10 = UInt16(gy * stride + gx + 1)
                let v01 = UInt16((gy + 1) * stride + gx)
                let v11 = UInt16((gy + 1) * stride + gx + 1)
                indices += [v00, v10, v01, v10, v11, v01]
            }
        }
        meshIndexCount = indices.count
        meshIndexBuffer = device.makeBuffer(bytes: indices,
                                            length: indices.count * MemoryLayout<UInt16>.stride,
                                            options: .storageModeShared)
        meshVertices = Array(repeating: MeshVertex(), count: stride * (meshY + 1))
        meshVertexBuffer = device.makeBuffer(length: meshVertices.count * MemoryLayout<MeshVertex>.stride,
                                             options: .storageModeShared)
    }

    // MARK: - MTKViewDelegate

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {
        makeTextures(width: Int(size.width), height: Int(size.height))
    }

    private struct FrameInput {
        var bass: Float = 0, mid: Float = 0, treb: Float = 0
        var wave: [Float] = []
        var preset: MilkdropPreset
        var blendFrom: MilkdropPreset?
        var blendProgress: Double = 0
        var tint = SIMD3<Float>(1, 1, 1)
    }

    func draw(in view: MTKView) {
        // MTKView draws on the main thread, so reading the @MainActor player /
        // controller is safe.
        let input: FrameInput = MainActor.assumeIsolated {
            let blend = controller.blend(at: CACurrentMediaTime())
            return FrameInput(bass: player.bass, mid: player.mid, treb: player.treb,
                              wave: player.visualizerWaveform, preset: controller.current,
                              blendFrom: blend?.from, blendProgress: blend?.progress ?? 0,
                              tint: controller.tintRGB())
        }
        renderFrame(in: view, input: input)
    }

    // MARK: - Rendering

    private func makeTextures(width: Int, height: Int) {
        guard width > 0, height > 0 else { return }
        let desc = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .rgba16Float, width: width, height: height, mipmapped: false)
        desc.usage = [.renderTarget, .shaderRead]
        desc.storageMode = .private
        feedback = [device.makeTexture(descriptor: desc), device.makeTexture(descriptor: desc)]
            .compactMap { $0 }
        currentIndex = 0

        // Full-res texture (drawable format) holding the outgoing composite.
        let blendDesc = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: drawableFormat, width: width, height: height, mipmapped: false)
        blendDesc.usage = [.renderTarget, .shaderRead]
        blendDesc.storageMode = .private
        blendTex = device.makeTexture(descriptor: blendDesc)

        // Blur levels at 1/2, 1/4, 1/8 resolution (+ scratch for the H pass).
        blur = []
        blurScratch = []
        for level in 1...3 {
            let bw = max(1, width >> level)
            let bh = max(1, height >> level)
            let bdesc = MTLTextureDescriptor.texture2DDescriptor(
                pixelFormat: .rgba16Float, width: bw, height: bh, mipmapped: false)
            bdesc.usage = [.renderTarget, .shaderRead]
            bdesc.storageMode = .private
            guard let b = device.makeTexture(descriptor: bdesc),
                  let s = device.makeTexture(descriptor: bdesc) else { continue }
            blur.append(b)
            blurScratch.append(s)
        }
    }

    /// Computes the three blur levels from `source` into `blur[0...2]`.
    private func computeBlurs(from source: MTLTexture, commandBuffer: MTLCommandBuffer) {
        guard blurPipeline != nil, blur.count == 3, blurScratch.count == 3 else { return }
        var src = source
        for level in 0..<3 {
            let dst = blur[level], scratch = blurScratch[level]
            let w = Float(dst.width), h = Float(dst.height)
            blurPass(commandBuffer, src: src, dst: scratch, step: SIMD2<Float>(1 / w, 0))
            blurPass(commandBuffer, src: scratch, dst: dst, step: SIMD2<Float>(0, 1 / h))
            src = dst
        }
    }

    private func blurPass(_ commandBuffer: MTLCommandBuffer, src: MTLTexture,
                          dst: MTLTexture, step: SIMD2<Float>) {
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = dst
        pass.colorAttachments[0].loadAction = .dontCare
        pass.colorAttachments[0].storeAction = .store
        guard let enc = commandBuffer.makeRenderCommandEncoder(descriptor: pass) else { return }
        enc.setRenderPipelineState(blurPipeline)
        enc.setFragmentTexture(src, index: 0)
        var s = step
        enc.setFragmentBytes(&s, length: MemoryLayout<SIMD2<Float>>.stride, index: 0)
        enc.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
        enc.endEncoding()
    }

    /// Binds the blur levels at texture indices 1/2/3, falling back to `main`.
    private func bindBlurTextures(_ enc: MTLRenderCommandEncoder, fallback main: MTLTexture) {
        enc.setFragmentTexture(blur.count == 3 ? blur[0] : main, index: 1)
        enc.setFragmentTexture(blur.count == 3 ? blur[1] : main, index: 2)
        enc.setFragmentTexture(blur.count == 3 ? blur[2] : main, index: 3)
    }

    private func renderFrame(in view: MTKView, input: FrameInput) {
        guard let meshPipeline, let wavePipeline, let presentPipeline,
              feedback.count == 2,
              let vertexBuffer = meshVertexBuffer, let indexBuffer = meshIndexBuffer,
              let drawable = view.currentDrawable,
              let commandBuffer = commandQueue.makeCommandBuffer() else { return }

        let now = CACurrentMediaTime()
        let dt = max(1.0 / 240.0, now - lastTime)
        lastTime = now
        let time = now - startTime
        let fps = 1.0 / dt
        frameCount += 1

        let preset = input.preset
        preset.updateFrame(time: time, frame: frameCount, fps: fps,
                           bass: Double(input.bass), mid: Double(input.mid), treb: Double(input.treb))
        // Keep the outgoing preset's state current so its comp blend looks right.
        input.blendFrom?.updateFrame(time: time, frame: frameCount, fps: fps,
                                     bass: Double(input.bass), mid: Double(input.mid), treb: Double(input.treb))
        updateMesh(time: time, preset: preset, into: vertexBuffer)

        let previous = feedback[currentIndex]
        let target = feedback[1 - currentIndex]
        var decay = Float(preset.decay)
        let wave = waveformVertices(input.wave) // built once, used by both wave passes

        // Pass 1: warp the previous frame through the mesh into the target —
        // the preset's warp shader if it compiled, otherwise the built-in mesh.
        let warpPass = MTLRenderPassDescriptor()
        warpPass.colorAttachments[0].texture = target
        warpPass.colorAttachments[0].loadAction = .clear
        warpPass.colorAttachments[0].clearColor = MTLClearColorMake(0, 0, 0, 1)
        warpPass.colorAttachments[0].storeAction = .store
        if let enc = commandBuffer.makeRenderCommandEncoder(descriptor: warpPass) {
            enc.setVertexBuffer(vertexBuffer, offset: 0, index: 0)
            enc.setFragmentTexture(previous, index: 0)
            if let warpShaderPipeline = warpPipeline(for: preset), let compSampler {
                enc.setRenderPipelineState(warpShaderPipeline)
                bindBlurTextures(enc, fallback: previous) // last frame's blur
                enc.setFragmentSamplerState(compSampler, index: 0)
                var uniforms = compUniforms(view: view, preset: preset, input: input,
                                            time: time, fps: fps)
                uniforms.withUnsafeBytes {
                    enc.setFragmentBytes($0.baseAddress!, length: $0.count, index: 0)
                }
            } else {
                enc.setRenderPipelineState(meshPipeline)
                enc.setFragmentBytes(&decay, length: MemoryLayout<Float>.stride, index: 0)
            }
            enc.drawIndexedPrimitives(type: .triangle, indexCount: meshIndexCount,
                                      indexType: .uint16, indexBuffer: indexBuffer, indexBufferOffset: 0)
            enc.endEncoding()
        }

        // Pass 2: draw the waveform over the warped frame.
        let wavePass = MTLRenderPassDescriptor()
        wavePass.colorAttachments[0].texture = target
        wavePass.colorAttachments[0].loadAction = .load
        wavePass.colorAttachments[0].storeAction = .store
        if let enc = commandBuffer.makeRenderCommandEncoder(descriptor: wavePass),
           let (buffer, count) = wave {
            enc.setRenderPipelineState(wavePipeline)
            enc.setVertexBuffer(buffer, offset: 0, index: 0)
            var color = SIMD4<Float>(0.75 + input.treb, 0.9, 1.0, 0.9)
            enc.setFragmentBytes(&color, length: MemoryLayout<SIMD4<Float>>.stride, index: 0)
            enc.drawPrimitives(type: .lineStrip, vertexStart: 0, vertexCount: count)
            enc.endEncoding()
        }

        // Pass 2b: compute blur levels of the warped frame for GetBlur1/2/3.
        computeBlurs(from: target, commandBuffer: commandBuffer)

        // During a blend, render the outgoing preset's composite into blendTex
        // first, so it can be faded over the new composite on the drawable.
        let blending = input.blendFrom != nil && blendTex != nil
        if blending, let from = input.blendFrom, let blendTex,
           let pass = loadPass(texture: blendTex, clear: true) {
            composite(preset: from, into: pass, target: target, view: view,
                      input: input, time: time, fps: fps, commandBuffer: commandBuffer)
        }

        // Pass 3: composite the new preset to the drawable.
        if let pass = view.currentRenderPassDescriptor {
            composite(preset: preset, into: pass, target: target, view: view,
                      input: input, time: time, fps: fps, commandBuffer: commandBuffer)
        }

        // Fade the outgoing composite over the new one.
        if blending, let blendTex, let blendPipeline,
           let pass = loadPass(texture: drawable.texture, clear: false),
           let enc = commandBuffer.makeRenderCommandEncoder(descriptor: pass) {
            enc.setRenderPipelineState(blendPipeline)
            enc.setFragmentTexture(blendTex, index: 0)
            var alpha = Float(1 - input.blendProgress)
            enc.setFragmentBytes(&alpha, length: MemoryLayout<Float>.stride, index: 0)
            enc.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
            enc.endEncoding()
        }

        commandBuffer.present(drawable)
        commandBuffer.commit()
        currentIndex = 1 - currentIndex
    }

    /// Composites one preset (its comp shader, else the gamma present) into the
    /// given render pass, sampling the warped `target` + blur levels.
    private func composite(preset: MilkdropPreset, into pass: MTLRenderPassDescriptor,
                           target: MTLTexture, view: MTKView, input: FrameInput,
                           time: Double, fps: Double, commandBuffer: MTLCommandBuffer) {
        guard let enc = commandBuffer.makeRenderCommandEncoder(descriptor: pass) else { return }
        if let compPipeline = compPipeline(for: preset), let compSampler {
            enc.setRenderPipelineState(compPipeline)
            enc.setFragmentTexture(target, index: 0)
            bindBlurTextures(enc, fallback: target)
            enc.setFragmentSamplerState(compSampler, index: 0)
            var uniforms = compUniforms(view: view, preset: preset, input: input, time: time, fps: fps)
            uniforms.withUnsafeBytes {
                enc.setFragmentBytes($0.baseAddress!, length: $0.count, index: 0)
            }
            enc.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
        } else {
            enc.setRenderPipelineState(presentPipeline)
            enc.setFragmentTexture(target, index: 0)
            let t = liftedTint(input.tint)
            var gammaTint = SIMD4<Float>(Float(preset.gamma), t.x, t.y, t.z)
            enc.setFragmentBytes(&gammaTint, length: MemoryLayout<SIMD4<Float>>.stride, index: 0)
            enc.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
        }
        enc.endEncoding()
    }

    private func loadPass(texture: MTLTexture, clear: Bool) -> MTLRenderPassDescriptor? {
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = texture
        pass.colorAttachments[0].loadAction = clear ? .clear : .load
        pass.colorAttachments[0].clearColor = MTLClearColorMake(0, 0, 0, 1)
        pass.colorAttachments[0].storeAction = .store
        return pass
    }

    /// Computes each grid vertex's clip-space position (.xy) and warped source
    /// UV (.zw) from the preset, then uploads them.
    private func updateMesh(time: Double, preset: MilkdropPreset, into buffer: MTLBuffer) {
        let stride = meshX + 1
        for gy in 0...meshY {
            let y = Double(gy) / Double(meshY)
            for gx in 0...meshX {
                let x = Double(gx) / Double(meshX)
                let (u, v) = preset.sourceUV(x: x, y: y, time: time)
                let clipX = Float(x * 2 - 1)
                let clipY = Float(1 - y * 2) // y = 0 is the top row
                meshVertices[gy * stride + gx] = MeshVertex(
                    pos: SIMD2<Float>(clipX, clipY),
                    uv: SIMD2<Float>(Float(u), Float(v)),
                    uvOrig: SIMD2<Float>(Float(x), Float(y)))
            }
        }
        buffer.contents().copyMemory(from: meshVertices,
                                     byteCount: meshVertices.count * MemoryLayout<MeshVertex>.stride)
    }

    /// Gives the tint a luminance-aware floor: dark colors stay dark but never
    /// crush to pure black, so the bright warped waveform still separates from
    /// the background. Bright/saturated tints are left essentially untouched.
    private func liftedTint(_ t: SIMD3<Float>) -> SIMD3<Float> {
        let luminance = 0.3 * t.x + 0.59 * t.y + 0.11 * t.z
        let floor = (1 - luminance) * 0.18
        return SIMD3<Float>(max(t.x, floor), max(t.y, floor), max(t.z, floor))
    }

    /// Packs the composite-shader uniforms (14 float4s matching the MSL struct).
    private func compUniforms(view: MTKView, preset: MilkdropPreset,
                              input: FrameInput, time: Double, fps: Double) -> [SIMD4<Float>] {
        let w = Float(view.drawableSize.width)
        let h = Float(view.drawableSize.height)
        let ax: Float = w > h ? w / h : 1
        let ay: Float = h > w ? h / w : 1
        let q = preset.qValues()
        var out: [SIMD4<Float>] = [
            SIMD4(Float(time), Float(fps), Float(frameCount), Float(preset.decay)),
            SIMD4(input.bass, input.mid, input.treb, 0),
            SIMD4(input.bass, input.mid, input.treb, 0), // no separate attack yet
            SIMD4(w, h, w == 0 ? 0 : 1 / w, h == 0 ? 0 : 1 / h),
            SIMD4(ax, ay, 1 / ax, 1 / ay),
            { let t = liftedTint(input.tint); return SIMD4(t.x, t.y, t.z, 1) }(),
        ]
        for i in 0..<8 {
            out.append(SIMD4(q[i * 4], q[i * 4 + 1], q[i * 4 + 2], q[i * 4 + 3]))
        }
        return out
    }

    /// Builds the waveform line vertices (clip space) into a reused buffer.
    private func waveformVertices(_ wave: [Float]) -> (MTLBuffer, Int)? {
        guard wave.count > 1 else { return nil }
        var points = [SIMD2<Float>]()
        points.reserveCapacity(wave.count)
        for (i, sample) in wave.enumerated() {
            let x = Float(i) / Float(wave.count - 1) * 2 - 1
            points.append(SIMD2<Float>(x, max(-0.95, min(0.95, sample * 0.5))))
        }
        let length = points.count * MemoryLayout<SIMD2<Float>>.stride
        if waveBuffer == nil || waveBuffer!.length < length {
            waveBuffer = device.makeBuffer(length: length, options: .storageModeShared)
        }
        guard let buffer = waveBuffer else { return nil }
        buffer.contents().copyMemory(from: points, byteCount: length)
        return (buffer, points.count)
    }
}
