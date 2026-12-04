//
//  MilkdropRenderer.swift
//  Winamp23
//
//  Milestone 1 of the native MilkDrop engine: a Metal feedback visualizer.
//  Each frame resamples the previous frame through a zoom/rotate warp with
//  decay (the classic feedback "tunnel"), draws the audio waveform on top, and
//  presents the accumulation texture. Audio reactivity comes from bass/mid/treb.
//  The preset engine (NS-EEL, warp mesh, shaders) arrives in later milestones.
//

import MetalKit
import simd

final class MilkdropRenderer: NSObject, MTKViewDelegate {
    private struct WarpUniforms {
        var center = SIMD2<Float>(0.5, 0.5)
        var translate = SIMD2<Float>(0, 0)
        var zoom: Float = 1
        var rot: Float = 0
        var decay: Float = 0.97
        var aspect: Float = 1
    }

    private let player: AudioPlayer
    private let device: MTLDevice
    private let commandQueue: MTLCommandQueue

    private var warpPipeline: MTLRenderPipelineState!
    private var wavePipeline: MTLRenderPipelineState!
    private var presentPipeline: MTLRenderPipelineState!

    // Ping-pong accumulation textures (rgba16Float).
    private var feedback: [MTLTexture] = []
    private var currentIndex = 0
    private var waveBuffer: MTLBuffer?

    private var rotation: Float = 0

    init?(player: AudioPlayer, pixelFormat: MTLPixelFormat) {
        guard let device = MTLCreateSystemDefaultDevice(),
              let queue = device.makeCommandQueue(),
              let library = device.makeDefaultLibrary() else { return nil }
        self.player = player
        self.device = device
        self.commandQueue = queue
        super.init()
        buildPipelines(library: library, drawableFormat: pixelFormat)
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
            if blend {
                let a = desc.colorAttachments[0]!
                a.isBlendingEnabled = true
                a.rgbBlendOperation = .add
                a.sourceRGBBlendFactor = .sourceAlpha
                a.destinationRGBBlendFactor = .oneMinusSourceAlpha
            }
            return try? device.makeRenderPipelineState(descriptor: desc)
        }

        warpPipeline = pipeline("fullscreen_vertex", "warp_fragment", accum)
        wavePipeline = pipeline("wave_vertex", "wave_fragment", accum, blend: true)
        presentPipeline = pipeline("fullscreen_vertex", "present_fragment", drawableFormat)
    }

    // MARK: - MTKViewDelegate

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {
        makeTextures(width: Int(size.width), height: Int(size.height))
    }

    func draw(in view: MTKView) {
        // MTKView draws on the main thread, so reading the @MainActor player is safe.
        let snapshot: (bass: Float, mid: Float, treb: Float, wave: [Float]) =
            MainActor.assumeIsolated {
                (player.bass, player.mid, player.treb, player.visualizerWaveform)
            }
        renderFrame(in: view, audio: snapshot)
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
    }

    private func renderFrame(in view: MTKView,
                             audio: (bass: Float, mid: Float, treb: Float, wave: [Float])) {
        guard let warpPipeline, let wavePipeline, let presentPipeline,
              feedback.count == 2,
              let drawable = view.currentDrawable,
              let commandBuffer = commandQueue.makeCommandBuffer() else { return }

        let previous = feedback[currentIndex]
        let target = feedback[1 - currentIndex]
        let size = view.drawableSize

        rotation += 0.002 + audio.mid * 0.01
        var uniforms = WarpUniforms()
        uniforms.zoom = 1.008 + audio.bass * 0.06
        uniforms.rot = 0.002 + audio.treb * 0.008
        uniforms.decay = 0.965
        uniforms.aspect = size.height > 0 ? Float(size.width / size.height) : 1

        // Pass 1: warp the previous frame into the target.
        let warpPass = MTLRenderPassDescriptor()
        warpPass.colorAttachments[0].texture = target
        warpPass.colorAttachments[0].loadAction = .clear
        warpPass.colorAttachments[0].clearColor = MTLClearColorMake(0, 0, 0, 1)
        warpPass.colorAttachments[0].storeAction = .store
        if let enc = commandBuffer.makeRenderCommandEncoder(descriptor: warpPass) {
            enc.setRenderPipelineState(warpPipeline)
            enc.setFragmentTexture(previous, index: 0)
            enc.setFragmentBytes(&uniforms, length: MemoryLayout<WarpUniforms>.stride, index: 0)
            enc.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
            enc.endEncoding()
        }

        // Pass 2: draw the waveform over the warped frame.
        let wavePass = MTLRenderPassDescriptor()
        wavePass.colorAttachments[0].texture = target
        wavePass.colorAttachments[0].loadAction = .load
        wavePass.colorAttachments[0].storeAction = .store
        if let enc = commandBuffer.makeRenderCommandEncoder(descriptor: wavePass),
           let (buffer, count) = waveformVertices(audio.wave) {
            enc.setRenderPipelineState(wavePipeline)
            enc.setVertexBuffer(buffer, offset: 0, index: 0)
            var color = SIMD4<Float>(0.75 + audio.treb, 0.9, 1.0, 0.9)
            enc.setFragmentBytes(&color, length: MemoryLayout<SIMD4<Float>>.stride, index: 0)
            enc.drawPrimitives(type: .lineStrip, vertexStart: 0, vertexCount: count)
            enc.endEncoding()
        }

        // Pass 3: present the target to the drawable.
        if let pass = view.currentRenderPassDescriptor,
           let enc = commandBuffer.makeRenderCommandEncoder(descriptor: pass) {
            enc.setRenderPipelineState(presentPipeline)
            enc.setFragmentTexture(target, index: 0)
            enc.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
            enc.endEncoding()
        }

        commandBuffer.present(drawable)
        commandBuffer.commit()
        currentIndex = 1 - currentIndex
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
