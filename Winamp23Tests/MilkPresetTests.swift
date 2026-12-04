//
//  MilkPresetTests.swift
//  Winamp23Tests
//
//  Validates .milk parsing and that the compiled preset produces a sensible,
//  finite warp mesh.
//

import Testing
import Foundation
@testable import Winamp23

struct MilkPresetTests {

    private let sample = """
    [preset00]
    fRating=3.000
    fDecay=0.960
    fWarpScale=1.500
    zoom=1.010
    rot=0.020
    per_frame_1=zoom = zoom + 0.01*bass;
    per_frame_2=rot = rot + 0.02;
    per_pixel_1=zoom = zoom + 0.05*rad;
    warp_1=`shader stuff here
    """

    @Test func parsesParamsAndBlocks() {
        let preset = MilkPreset.parse(sample)
        #expect(preset.param("fdecay", default: 0) == 0.960)
        #expect(preset.param("fwarpscale", default: 0) == 1.5)
        #expect(preset.param("zoom", default: 0) == 1.010)
        #expect(preset.usesShaders) // warp_1 present
        #expect(preset.perFrame.contains("zoom = zoom + 0.01*bass"))
        #expect(preset.perFrame.contains("rot = rot + 0.02"))
        #expect(preset.perPixel.contains("0.05*rad"))
    }

    @Test func numberedBlocksKeepOrder() {
        let preset = MilkPreset.parse("""
        per_frame_2=b = 2;
        per_frame_1=a = 1;
        per_frame_10=c = 10;
        """)
        let lines = preset.perFrame.split(whereSeparator: \.isNewline).map(String.init)
        #expect(lines == ["a = 1;", "b = 2;", "c = 10;"])
    }

    @Test func missingParamsUseDefaults() {
        let preset = MilkPreset.parse("per_frame_1=zoom = 1;")
        #expect(preset.param("fdecay", default: 0.98) == 0.98)
    }

    @Test func engineProducesFiniteWarpMesh() {
        let preset = MilkdropPreset.makeDefault()
        preset.updateFrame(time: 1.0, frame: 60, fps: 60, bass: 0.5, mid: 0.3, treb: 0.2)
        for gy in 0...8 {
            for gx in 0...8 {
                let (u, v) = preset.sourceUV(x: Double(gx) / 8, y: Double(gy) / 8, time: 1.0)
                #expect(u.isFinite)
                #expect(v.isFinite)
            }
        }
    }

    @Test func zoomPullsSamplePointTowardCenter() {
        // A preset with zoom > 1 should sample nearer the center than the vertex.
        let preset = MilkdropPreset(MilkPreset.parse("zoom=2.0\ncx=0.5\ncy=0.5"))
        preset.updateFrame(time: 0, frame: 1, fps: 60, bass: 0, mid: 0, treb: 0)
        let (u, _) = preset.sourceUV(x: 0.0, y: 0.5, time: 0)
        // x=0 with zoom 2 about center 0.5 -> source u = (0-0.5)/2 + 0.5 = 0.25
        #expect(abs(u - 0.25) < 0.05)
    }
}
