//
//  ShaderTranslator.swift
//  Winamp23
//
//  Translates MilkDrop 2 "v2" preset shaders (HLSL) into Metal Shading Language
//  compiled at runtime. HLSL and MSL share most syntax, so this is a focused
//  source rewrite: extract the `shader_body` block, map the handful of differing
//  intrinsics/sampler calls, and wrap it in a fragment function (plus a matching
//  vertex) with a prelude declaring the MilkDrop built-in variables.
//
//  - comp shader → full-screen composite (`comp_*_dynamic`), output saturate(ret).
//  - warp shader → the feedback warp mesh fragment (`warp_*_dynamic`); it has the
//    interpolated warped `uv` and original `uv_orig`, and output is ret * decay.
//
//  This is a pragmatic subset, not a full HLSL front end. Presets using
//  constructs we don't cover fail to compile and the renderer falls back.
//

import Foundation

enum ShaderTranslator {
    static func translateComp(_ hlsl: String) -> String {
        compPrelude + rewrite(extractShaderBody(hlsl)) + compEpilogue
    }

    static func translateWarp(_ hlsl: String) -> String {
        warpPrelude + rewrite(extractShaderBody(hlsl)) + warpEpilogue
    }

    // MARK: - Body extraction

    /// Returns the inside of the first `shader_body { ... }`, or the whole input
    /// if there's no wrapper.
    static func extractShaderBody(_ hlsl: String) -> String {
        let chars = Array(hlsl)
        guard let keyword = range(of: "shader_body", in: chars) else { return hlsl }
        var i = keyword.upperBound
        while i < chars.count, chars[i] != "{" { i += 1 }
        guard i < chars.count else { return hlsl }
        let bodyStart = i + 1
        var depth = 1
        i = bodyStart
        while i < chars.count {
            if chars[i] == "{" { depth += 1 }
            else if chars[i] == "}" { depth -= 1; if depth == 0 { break } }
            i += 1
        }
        return String(chars[bodyStart..<min(i, chars.count)])
    }

    private static func range(of needle: String, in chars: [Character]) -> Range<Int>? {
        let n = Array(needle)
        guard n.count <= chars.count else { return nil }
        for start in 0...(chars.count - n.count) {
            if Array(chars[start..<start + n.count]) == n { return start..<(start + n.count) }
        }
        return nil
    }

    // MARK: - Rewrite

    private static let identifierMap: [String: String] = [
        "GetMain": "__getMain", "GetPixel": "__getMain",
        "GetBlur1": "__getBlur1", "GetBlur2": "__getBlur2", "GetBlur3": "__getBlur3",
        "lerp": "mix",
        "frac": "fract",
        "ddx": "dfdx", "ddy": "dfdy",
        "mul": "__mul",
        "tex2D": "__tex2D", "tex2Dbias": "__tex2D",
    ]

    /// Scans the source, rewriting identifiers and the `tex2D(sampler, uv)`
    /// pattern while copying everything else verbatim (preserving formatting).
    static func rewrite(_ source: String) -> String {
        let chars = Array(source)
        var out = ""
        var i = 0
        while i < chars.count {
            let c = chars[i]

            if c == "`" { i += 1; continue } // .milk shader-block artifact
            if c == "/", i + 1 < chars.count, chars[i + 1] == "/" {
                while i < chars.count, chars[i] != "\n" { i += 1 }
                continue
            }
            if c == "/", i + 1 < chars.count, chars[i + 1] == "*" {
                i += 2
                while i + 1 < chars.count, !(chars[i] == "*" && chars[i + 1] == "/") { i += 1 }
                i += 2
                continue
            }

            if c.isLetter || c == "_" {
                var j = i
                while j < chars.count, chars[j].isLetter || chars[j].isNumber || chars[j] == "_" { j += 1 }
                let ident = String(chars[i..<j])

                if ident == "tex2D" || ident == "tex2Dbias",
                   let afterCall = matchTexSampler(chars, from: j) {
                    out += "__getMain("
                    i = afterCall
                    continue
                }
                out += identifierMap[ident] ?? ident
                i = j
                continue
            }

            out.append(c)
            i += 1
        }
        return out
    }

    private static func matchTexSampler(_ chars: [Character], from start: Int) -> Int? {
        var i = skipSpaces(chars, start)
        guard i < chars.count, chars[i] == "(" else { return nil }
        i = skipSpaces(chars, i + 1)
        guard i < chars.count, chars[i].isLetter || chars[i] == "_" else { return nil }
        while i < chars.count, chars[i].isLetter || chars[i].isNumber || chars[i] == "_" { i += 1 }
        i = skipSpaces(chars, i)
        guard i < chars.count, chars[i] == "," else { return nil }
        return i + 1
    }

    private static func skipSpaces(_ chars: [Character], _ from: Int) -> Int {
        var i = from
        while i < chars.count, chars[i] == " " || chars[i] == "\t" || chars[i] == "\n" { i += 1 }
        return i
    }

    // MARK: - Shared MSL building blocks

    /// Common header: intrinsics macro + the uniform block (all float4 so the
    /// Swift upload matches MSL alignment exactly). timeFrame.w carries decay.
    private static let header = """
    #include <metal_stdlib>
    using namespace metal;

    #define __mul(a, b) ((a) * (b))

    struct ShaderUniforms {
        float4 timeFrame; // time, fps, frame, decay
        float4 audio;     // bass, mid, treb, _
        float4 audioAtt;  // bass_att, mid_att, treb_att, _
        float4 texsize;   // w, h, 1/w, 1/h
        float4 aspect;    // aspect_x, aspect_y, 1/aspect_x, 1/aspect_y
        float4 tint;      // user color tint (rgb)
        float4 q[8];      // q1..q32
    };

    struct MeshVertex { float2 pos; float2 uv; float2 uv_orig; };

    """

    /// The fragment's texture/sampler/uniform argument list plus the sampling
    /// macros, shared by the comp and warp fragments.
    private static let fragmentArgs = """
                                              texture2d<float> mainTex [[texture(0)]],
                                              texture2d<float> blur1Tex [[texture(1)]],
                                              texture2d<float> blur2Tex [[texture(2)]],
                                              texture2d<float> blur3Tex [[texture(3)]],
                                              sampler mainSamp [[sampler(0)]],
                                              constant ShaderUniforms &U [[buffer(0)]]) {
            #define __getMain(uvArg) mainTex.sample(mainSamp, (uvArg))
            #define __getBlur1(uvArg) blur1Tex.sample(mainSamp, (uvArg))
            #define __getBlur2(uvArg) blur2Tex.sample(mainSamp, (uvArg))
            #define __getBlur3(uvArg) blur3Tex.sample(mainSamp, (uvArg))

    """

    /// Declares the MilkDrop built-in locals. `uv` / `uvOrig` are the in-struct
    /// member expressions for this stage.
    private static func locals(uv: String, uvOrig: String) -> String {
        """
            float2 uv = \(uv);
            float2 uv_orig = \(uvOrig);
            float rad = length(uv_orig - float2(0.5)) * 2.0;
            float ang = atan2(uv_orig.y - 0.5, uv_orig.x - 0.5);
            float time = U.timeFrame.x, fps = U.timeFrame.y, frame = U.timeFrame.z;
            float bass = U.audio.x, mid = U.audio.y, treb = U.audio.z;
            float bass_att = U.audioAtt.x, mid_att = U.audioAtt.y, treb_att = U.audioAtt.z;
            float4 texsize = U.texsize;
            float4 aspect = U.aspect;
            float q1 = U.q[0].x, q2 = U.q[0].y, q3 = U.q[0].z, q4 = U.q[0].w;
            float q5 = U.q[1].x, q6 = U.q[1].y, q7 = U.q[1].z, q8 = U.q[1].w;
            float q9 = U.q[2].x, q10 = U.q[2].y, q11 = U.q[2].z, q12 = U.q[2].w;
            float q13 = U.q[3].x, q14 = U.q[3].y, q15 = U.q[3].z, q16 = U.q[3].w;
            float q17 = U.q[4].x, q18 = U.q[4].y, q19 = U.q[4].z, q20 = U.q[4].w;
            float q21 = U.q[5].x, q22 = U.q[5].y, q23 = U.q[5].z, q24 = U.q[5].w;
            float q25 = U.q[6].x, q26 = U.q[6].y, q27 = U.q[6].z, q28 = U.q[6].w;
            float q29 = U.q[7].x, q30 = U.q[7].y, q31 = U.q[7].z, q32 = U.q[7].w;
            float3 hue_shader = float3(1.0);
            float4 rand_frame = float4(0.5);
            float4 rand_preset = float4(0.5);
            float3 ret = float3(0.0);

            // ---- translated shader_body ----

        """
    }

    // MARK: - Comp

    private static var compPrelude: String {
        header + """
        struct CompVSOut { float4 position [[position]]; float2 uv; };

        vertex CompVSOut comp_vertex_dynamic(uint vid [[vertex_id]]) {
            float2 corners[4] = { float2(-1, -1), float2(1, -1), float2(-1, 1), float2(1, 1) };
            float2 p = corners[vid];
            CompVSOut o;
            o.position = float4(p, 0, 1);
            o.uv = float2((p.x + 1) * 0.5, 1.0 - (p.y + 1) * 0.5);
            return o;
        }

        fragment float4 comp_fragment_dynamic(CompVSOut in [[stage_in]],
        """ + fragmentArgs + locals(uv: "in.uv", uvOrig: "in.uv")
    }

    private static let compEpilogue = """

        // ---- end shader_body ----
        return float4(saturate(ret) * U.tint.rgb, 1.0);
    }
    """

    // MARK: - Warp

    private static var warpPrelude: String {
        header + """
        struct WarpVSOut { float4 position [[position]]; float2 uv; float2 uv_orig; };

        vertex WarpVSOut warp_vertex_dynamic(const device MeshVertex *verts [[buffer(0)]],
                                             uint vid [[vertex_id]]) {
            MeshVertex v = verts[vid];
            WarpVSOut o;
            o.position = float4(v.pos, 0, 1);
            o.uv = v.uv;
            o.uv_orig = v.uv_orig;
            return o;
        }

        fragment float4 warp_fragment_dynamic(WarpVSOut in [[stage_in]],
        """ + fragmentArgs + """
            float decay = U.timeFrame.w;

        """ + locals(uv: "in.uv", uvOrig: "in.uv_orig")
    }

    private static let warpEpilogue = """

        // ---- end shader_body ----
        return float4(ret * decay, 1.0);
    }
    """
}
