//
//  Shaders.metal
//  Winamp23
//
//  Metal shaders for the MilkDrop visualizer foundation: a feedback "warp" pass
//  that resamples the previous frame through a zoom/rotate transform with decay,
//  a line pass for the audio waveform, and a present pass that blits the
//  accumulation texture to the drawable.
//

#include <metal_stdlib>
using namespace metal;

struct WarpUniforms {
    float2 center;     // usually 0.5, 0.5
    float2 translate;  // feedback drift
    float  zoom;       // > 1 pulls the image inward (classic tunnel)
    float  rot;        // radians per frame
    float  decay;      // 0...1 trail persistence
    float  aspect;     // width / height
};

struct VSOut {
    float4 position [[position]];
    float2 uv;
};

// Full-screen triangle-strip quad. UV has origin at top-left.
vertex VSOut fullscreen_vertex(uint vid [[vertex_id]]) {
    float2 corners[4] = { float2(-1, -1), float2(1, -1), float2(-1, 1), float2(1, 1) };
    float2 p = corners[vid];
    VSOut out;
    out.position = float4(p, 0, 1);
    out.uv = float2((p.x + 1) * 0.5, 1.0 - (p.y + 1) * 0.5);
    return out;
}

fragment float4 warp_fragment(VSOut in [[stage_in]],
                              texture2d<float> previous [[texture(0)]],
                              constant WarpUniforms &u [[buffer(0)]]) {
    constexpr sampler smp(address::clamp_to_edge, filter::linear);

    float2 uv = in.uv - u.center;
    uv.x *= u.aspect;                 // work in square space
    float c = cos(u.rot);
    float s = sin(u.rot);
    uv = float2(uv.x * c - uv.y * s, uv.x * s + uv.y * c);
    uv /= u.zoom;
    uv.x /= u.aspect;
    uv += u.center + u.translate;

    return previous.sample(smp, uv) * u.decay;
}

// Warp mesh: each vertex carries its clip-space position, the warped source UV
// (where to sample the previous frame), and the original screen UV. The warp
// grid is computed on the CPU from the preset's per_pixel equations.
struct MeshVertexIn { float2 pos; float2 uv; float2 uv_orig; };

vertex VSOut mesh_warp_vertex(const device MeshVertexIn *verts [[buffer(0)]],
                              uint vid [[vertex_id]]) {
    MeshVertexIn v = verts[vid];
    VSOut out;
    out.position = float4(v.pos, 0, 1);
    out.uv = v.uv;
    return out;
}

fragment float4 mesh_warp_fragment(VSOut in [[stage_in]],
                                   texture2d<float> previous [[texture(0)]],
                                   constant float &decay [[buffer(0)]]) {
    constexpr sampler smp(address::clamp_to_edge, filter::linear);
    return previous.sample(smp, in.uv) * decay;
}

// Waveform: positions are supplied in clip space (-1...1).
vertex float4 wave_vertex(const device float2 *verts [[buffer(0)]],
                          uint vid [[vertex_id]]) {
    return float4(verts[vid], 0, 1);
}

fragment float4 wave_fragment(constant float4 &color [[buffer(0)]]) {
    return color;
}

// Separable Gaussian blur (one axis per pass); `step` is the per-tap UV offset.
fragment float4 blur_fragment(VSOut in [[stage_in]],
                              texture2d<float> src [[texture(0)]],
                              constant float2 &step [[buffer(0)]]) {
    constexpr sampler smp(address::clamp_to_edge, filter::linear);
    const float w[5] = { 0.227027, 0.1945946, 0.1216216, 0.054054, 0.016216 };
    float3 c = src.sample(smp, in.uv).rgb * w[0];
    for (int i = 1; i < 5; i++) {
        c += src.sample(smp, in.uv + step * float(i)).rgb * w[i];
        c += src.sample(smp, in.uv - step * float(i)).rgb * w[i];
    }
    return float4(c, 1.0);
}

// Overlay: draws a texture with a uniform alpha (used to cross-fade the
// outgoing preset over the new one during a blend).
fragment float4 overlay_fragment(VSOut in [[stage_in]],
                                 texture2d<float> src [[texture(0)]],
                                 constant float &alpha [[buffer(0)]]) {
    constexpr sampler smp(address::clamp_to_edge, filter::linear);
    return float4(src.sample(smp, in.uv).rgb, alpha);
}

// Present (composite): copy the accumulation texture to the drawable, applying
// the preset's gamma (brightness multiply) and the user color tint.
// gammaTint = (gamma, tintR, tintG, tintB).
fragment float4 present_fragment(VSOut in [[stage_in]],
                                 texture2d<float> source [[texture(0)]],
                                 constant float4 &gammaTint [[buffer(0)]]) {
    constexpr sampler smp(address::clamp_to_edge, filter::linear);
    float4 c = source.sample(smp, in.uv);
    c.rgb = min(c.rgb * gammaTint.x, 1.0) * gammaTint.yzw;
    return c;
}
