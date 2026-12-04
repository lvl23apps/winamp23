//
//  MilkdropPreset.swift
//  Winamp23
//
//  A compiled, runnable MilkDrop preset. Holds one ExpressionContext shared by
//  the per_frame_init / per_frame / per_pixel programs, runs per_frame once a
//  frame, and computes the source UV for each warp-mesh vertex by running
//  per_pixel. The motion variables (zoom/rot/cx/cy/dx/dy/sx/sy/warp) are reset
//  to the preset's base values each frame — their visual accumulation lives in
//  the feedback texture, exactly as MilkDrop intends.
//

import Foundation

final class MilkdropPreset {
    let context = ExpressionContext()

    private let perFrameInit: ExpressionProgram?
    private let perFrame: ExpressionProgram?
    private let perPixel: ExpressionProgram?

    // Render parameters read by the engine/renderer.
    let decay: Double
    let warpScale: Double
    let warpAnimSpeed: Double
    /// fGammaAdj — a final brightness multiply in the composite pass.
    let gamma: Double

    /// Raw HLSL (empty for MilkDrop-1 presets).
    let warpShaderSource: String
    let compShaderSource: String

    // Base (per-frame initial) values of the motion variables.
    private let base: Motion
    // The motion values produced by the most recent per_frame run.
    private var frameMotion: Motion

    // Cached register indices (resolving by name every vertex would be slow).
    private let idx: Indices
    private let qIdx: [Int] // q1...q32

    private struct Motion {
        var zoom = 1.0, rot = 0.0, cx = 0.5, cy = 0.5
        var dx = 0.0, dy = 0.0, sx = 1.0, sy = 1.0, warp = 1.0
    }

    private struct Indices {
        let zoom, rot, cx, cy, dx, dy, sx, sy, warp: Int
        let x, y, rad, ang: Int
        let time, frame, fps, bass, mid, treb: Int
    }

    init(_ preset: MilkPreset) {
        decay = preset.param("fdecay", default: 0.98)
        warpScale = preset.param("fwarpscale", default: 1.0)
        warpAnimSpeed = preset.param("fwarpanimspeed", default: 1.0)
        gamma = preset.param("fgammaadj", default: 1.0)
        warpShaderSource = preset.warpShader
        compShaderSource = preset.compShader

        base = Motion(
            zoom: preset.param("zoom", default: 1.0),
            rot: preset.param("rot", default: 0.0),
            cx: preset.param("cx", default: 0.5),
            cy: preset.param("cy", default: 0.5),
            dx: preset.param("dx", default: 0.0),
            dy: preset.param("dy", default: 0.0),
            sx: preset.param("sx", default: 1.0),
            sy: preset.param("sy", default: 1.0),
            warp: preset.param("warp", default: 1.0))
        frameMotion = base

        // Resolve indices up front so hot loops only touch the array.
        idx = Indices(
            zoom: context.index(of: "zoom"), rot: context.index(of: "rot"),
            cx: context.index(of: "cx"), cy: context.index(of: "cy"),
            dx: context.index(of: "dx"), dy: context.index(of: "dy"),
            sx: context.index(of: "sx"), sy: context.index(of: "sy"),
            warp: context.index(of: "warp"),
            x: context.index(of: "x"), y: context.index(of: "y"),
            rad: context.index(of: "rad"), ang: context.index(of: "ang"),
            time: context.index(of: "time"), frame: context.index(of: "frame"),
            fps: context.index(of: "fps"), bass: context.index(of: "bass"),
            mid: context.index(of: "mid"), treb: context.index(of: "treb"))
        let ctx = context // avoid capturing self in the map closure below
        qIdx = (1...32).map { ctx.index(of: "q\($0)") }

        perFrameInit = try? ExpressionProgram.compile(preset.perFrameInit, into: context)
        perFrame = try? ExpressionProgram.compile(preset.perFrame, into: context)
        perPixel = try? ExpressionProgram.compile(preset.perPixel, into: context)

        perFrameInit?.run(context)
    }

    /// Runs per_frame once, capturing the motion variables for this frame.
    func updateFrame(time: Double, frame: Int, fps: Double,
                     bass: Double, mid: Double, treb: Double) {
        context[idx.time] = time
        context[idx.frame] = Double(frame)
        context[idx.fps] = fps
        context[idx.bass] = bass
        context[idx.mid] = mid
        context[idx.treb] = treb

        setMotion(base)
        perFrame?.run(context)
        frameMotion = readMotion()
    }

    /// Computes the source UV (where to sample the previous frame) for one mesh
    /// vertex at grid position (x, y) in 0...1.
    func sourceUV(x: Double, y: Double, time: Double) -> (u: Double, v: Double) {
        let dxc = x - 0.5, dyc = y - 0.5
        context[idx.x] = x
        context[idx.y] = y
        context[idx.rad] = (dxc * dxc + dyc * dyc).squareRoot() * 2
        context[idx.ang] = atan2(dyc, dxc)

        setMotion(frameMotion) // per_pixel starts from this frame's values
        perPixel?.run(context)

        let zoom = Swift.max(0.0001, context[idx.zoom])
        let rot = context[idx.rot]
        let cx = context[idx.cx], cy = context[idx.cy]
        let sx = context[idx.sx] == 0 ? 1 : context[idx.sx]
        let sy = context[idx.sy] == 0 ? 1 : context[idx.sy]
        let dx = context[idx.dx], dy = context[idx.dy]
        let warp = context[idx.warp]

        // Zoom about the center.
        let zinv = 1.0 / zoom
        var u = (x - cx) * zinv + cx
        var v = (y - cy) * zinv + cy
        // Stretch.
        u = (u - cx) / sx + cx
        v = (v - cy) / sy + cy
        // Rotate about the center.
        let s = sin(rot), c = cos(rot)
        let ru = u - cx, rv = v - cy
        u = ru * c - rv * s + cx
        v = ru * s + rv * c + cy
        // Sine warp.
        if warp != 0 {
            let wt = time * warpAnimSpeed
            let wsi = 1.0 / Swift.max(0.0001, warpScale)
            u += warp * 0.0035 * sin(wt * 0.333 + wsi * (u * 11.68 - v * 4.0))
            v += warp * 0.0035 * cos(wt * 0.753 - wsi * (u * 3.0 + v * 10.54))
        }
        // Translate.
        u -= dx
        v -= dy
        return (u, v)
    }

    /// The q1...q32 values after the latest per_frame run (for comp shaders).
    func qValues() -> [Float] { qIdx.map { Float(context[$0]) } }

    // MARK: - Motion helpers

    private func setMotion(_ m: Motion) {
        context[idx.zoom] = m.zoom; context[idx.rot] = m.rot
        context[idx.cx] = m.cx; context[idx.cy] = m.cy
        context[idx.dx] = m.dx; context[idx.dy] = m.dy
        context[idx.sx] = m.sx; context[idx.sy] = m.sy
        context[idx.warp] = m.warp
    }

    private func readMotion() -> Motion {
        Motion(zoom: context[idx.zoom], rot: context[idx.rot],
               cx: context[idx.cx], cy: context[idx.cy],
               dx: context[idx.dx], dy: context[idx.dy],
               sx: context[idx.sx], sy: context[idx.sy], warp: context[idx.warp])
    }
}

extension MilkdropPreset {
    /// The built-in default preset, used until preset packs load (milestone 5).
    static func makeDefault() -> MilkdropPreset {
        MilkdropPreset(MilkPreset.parse(defaultPresetSource))
    }

    private static let defaultPresetSource = """
    [preset00]
    fDecay=0.985
    fWarpScale=1.3
    fWarpAnimSpeed=1.0
    zoom=1.0
    rot=0.0
    cx=0.5
    cy=0.5
    warp=1.0
    sx=1.0
    sy=1.0
    per_frame_1=zoom = 1.0 + 0.03*bass;
    per_frame_2=rot = 0.015 + 0.04*treb;
    per_frame_3=warp = 0.6 + 1.5*mid;
    per_pixel_1=zoom = zoom + 0.04*sin(ang*3 + time)*rad;
    per_pixel_2=rot = rot + 0.03*rad;
    """
}
