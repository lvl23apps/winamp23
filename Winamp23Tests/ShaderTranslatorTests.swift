//
//  ShaderTranslatorTests.swift
//  Winamp23Tests
//
//  Verifies the HLSL→MSL translation for composite shaders: the textual
//  rewrites behave, and the generated MSL actually compiles on a real Metal
//  device. (Compilation tests no-op if no GPU is available.)
//

import Testing
import Foundation
import Metal
@testable import Winamp23

struct ShaderTranslatorTests {

    // MARK: - Pure rewrites

    @Test func extractsShaderBody() {
        let src = "sampler s; shader_body { ret = GetMain(uv).xyz; }"
        #expect(ShaderTranslator.extractShaderBody(src).contains("ret = GetMain(uv).xyz;"))
    }

    @Test func extractHandlesNestedBraces() {
        let src = "shader_body { if (bass > 0.5) { ret = float3(1.0); } }"
        let body = ShaderTranslator.extractShaderBody(src)
        #expect(body.contains("if (bass > 0.5)"))
        #expect(body.contains("ret = float3(1.0);"))
    }

    @Test func mapsIntrinsics() {
        #expect(ShaderTranslator.rewrite("lerp(a, b, t)").contains("mix(a, b, t)"))
        #expect(ShaderTranslator.rewrite("frac(x)").contains("fract(x)"))
        #expect(ShaderTranslator.rewrite("GetMain(uv)").contains("__getMain(uv)"))
    }

    @Test func dropsSamplerFromTex2D() {
        let out = ShaderTranslator.rewrite("tex2D(sampler_main, uv)")
        #expect(out.contains("__getMain("))
        #expect(out.contains("uv)"))
        #expect(!out.contains("sampler_main")) // sampler argument removed
    }

    @Test func stripsBackticksAndComments() {
        let out = ShaderTranslator.rewrite("`ret = GetMain(uv).xyz; // a comment\n")
        #expect(!out.contains("`"))
        #expect(!out.contains("a comment"))
    }

    // MARK: - Real MSL compilation

    private let compBodies = [
        "shader_body { ret = tex2D(sampler_main, uv).xyz; }",
        "shader_body { float3 c = GetMain(uv).xyz; ret = lerp(c, float3(1.0) - c, bass); }",
        "shader_body { float2 p = uv; p.x += 0.01 * sin(time + q1); ret = GetMain(p).xyz * (1.0 + treb); }",
        "shader_body { float3x3 m = float3x3(1,0,0, 0,1,0, 0,0,1); ret = mul(m, GetMain(uv).xyz); }",
        "shader_body { ret = GetMain(uv).xyz + GetBlur1(uv).xyz*0.4 + GetBlur2(uv).xyz*0.2; }",
    ]

    @Test func generatedMSLCompiles() throws {
        guard let device = MTLCreateSystemDefaultDevice() else { return } // no GPU: skip
        for body in compBodies {
            let msl = ShaderTranslator.translateComp(body)
            let library = try device.makeLibrary(source: msl, options: nil)
            #expect(library.makeFunction(name: "comp_fragment_dynamic") != nil)
        }
    }

    private let warpBodies = [
        "shader_body { ret = tex2D(sampler_main, uv).xyz; }",
        "shader_body { float2 p = uv_orig; p += 0.01 * float2(sin(time + uv.y*10.0), cos(time + uv.x*10.0)); ret = GetMain(p).xyz; }",
        "shader_body { ret = GetMain(uv).xyz * (0.98 + 0.02*bass) + 0.01*rad; }",
    ]

    @Test func generatedWarpMSLCompiles() throws {
        guard let device = MTLCreateSystemDefaultDevice() else { return } // no GPU: skip
        for body in warpBodies {
            let msl = ShaderTranslator.translateWarp(body)
            let library = try device.makeLibrary(source: msl, options: nil)
            #expect(library.makeFunction(name: "warp_vertex_dynamic") != nil)
            #expect(library.makeFunction(name: "warp_fragment_dynamic") != nil)
        }
    }
}
