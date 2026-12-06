//
//  PresetLibrary.swift
//  Winamp23
//
//  Holds the available MilkDrop presets — a handful of built-in MilkDrop-1
//  style presets plus any `.milk` files the user loads from disk.
//

import Foundation

struct NamedPreset {
    let name: String
    let milk: MilkPreset
}

final class PresetLibrary {
    private(set) var presets: [NamedPreset]

    init() {
        presets = PresetLibrary.builtins
    }

    /// Appends presets parsed from `.milk` files on disk, returning how many loaded.
    @discardableResult
    func addFromDisk(urls: [URL]) -> Int {
        var added = 0
        for url in urls where url.pathExtension.lowercased() == "milk" {
            guard let text = try? String(contentsOf: url, encoding: .utf8) else { continue }
            presets.append(NamedPreset(name: url.deletingPathExtension().lastPathComponent,
                                       milk: MilkPreset.parse(text)))
            added += 1
        }
        return added
    }

    private static let builtins: [NamedPreset] = sources.map {
        NamedPreset(name: $0.0, milk: MilkPreset.parse($0.1))
    }

    private static let sources: [(String, String)] = [
        ("Aurora Swirl", """
        fDecay=0.985
        fGammaAdj=1.6
        fWarpScale=1.3
        fWarpAnimSpeed=1.0
        warp=1.0
        per_frame_1=zoom = 1.0 + 0.03*bass;
        per_frame_2=rot = 0.015 + 0.04*treb;
        per_frame_3=warp = 0.6 + 1.5*mid;
        per_pixel_1=zoom = zoom + 0.04*sin(ang*3 + time)*rad;
        per_pixel_2=rot = rot + 0.03*rad;
        """),
        ("Bass Tunnel", """
        fDecay=0.97
        fGammaAdj=1.8
        warp=0
        per_frame_1=zoom = 1.04 + 0.12*bass;
        per_frame_2=rot = 0.01;
        per_pixel_1=rot = rot + 0.05*rad;
        """),
        ("Spiral Drift", """
        fDecay=0.99
        fGammaAdj=1.5
        fWarpScale=2.0
        per_frame_1=zoom = 1.01 + 0.02*treb;
        per_frame_2=rot = 0.03 + 0.05*bass;
        per_frame_3=warp = 1.0 + 2.0*mid;
        per_pixel_1=rot = rot + 0.08*sin(rad*6);
        per_pixel_2=zoom = zoom + 0.03*cos(ang*2 + time*0.5);
        """),
        ("Liquid", """
        fDecay=0.98
        fGammaAdj=1.7
        fWarpScale=0.8
        fWarpAnimSpeed=1.4
        warp=1.5
        per_frame_1=zoom = 1.0 + 0.02*bass;
        per_frame_2=dx = 0.004*sin(time*0.7);
        per_frame_3=dy = 0.004*cos(time*0.9);
        per_frame_4=warp = 1.0 + 2.5*treb;
        per_pixel_1=zoom = zoom + 0.05*sin(x*10 + time)*0.1;
        """),
        // A v2-style preset exercising the HLSL warp-shader (motion) path.
        ("Warp Flow", """
        fDecay=0.97
        per_frame_1=q1 = time*0.3;
        warp_1=shader_body {
        warp_2=   float2 p = uv;
        warp_3=   p += 0.006*float2(sin(uv_orig.y*12.0 + q1), cos(uv_orig.x*12.0 + q1));
        warp_4=   ret = GetMain(p).xyz;
        warp_5= }
        """),
        // A v2-style preset exercising the HLSL comp-shader path.
        ("Neon Comp", """
        fDecay=0.98
        warp=1.0
        per_frame_1=zoom = 1.0 + 0.03*bass;
        per_frame_2=rot = 0.02 + 0.03*treb;
        per_frame_3=q1 = 0.5 + 0.5*sin(time*0.6);
        per_pixel_1=rot = rot + 0.02*rad;
        comp_1=shader_body {
        comp_2=   float3 c = GetMain(uv).xyz;
        comp_3=   float glow = 0.4 + 0.6*bass;
        comp_4=   ret = c * float3(1.0, 0.5 + 0.5*q1, glow) + 0.04*treb;
        comp_5= }
        """),
    ]
}
