//
//  MilkPreset.swift
//  Winamp23
//
//  Parses a MilkDrop `.milk` preset (an INI-like file) into its scalar
//  parameters and the per_frame_init / per_frame / per_pixel code blocks. The
//  warp/comp HLSL shader blocks are recognized but ignored for now (MilkDrop 1
//  style presets need no shaders; shader presets arrive in a later milestone).
//

import Foundation

struct MilkPreset {
    /// Scalar parameters keyed by their lowercased name (e.g. "fdecay", "zoom").
    var params: [String: Double] = [:]
    var perFrameInit = ""
    var perFrame = ""
    var perPixel = ""
    /// True if the preset declared warp_/comp_ shader code (MilkDrop 2).
    var usesShaders = false

    func param(_ name: String, default fallback: Double) -> Double {
        params[name.lowercased()] ?? fallback
    }

    static func parse(_ text: String) -> MilkPreset {
        var preset = MilkPreset()
        var initBlocks: [(Int, String)] = []
        var frameBlocks: [(Int, String)] = []
        var pixelBlocks: [(Int, String)] = []

        for rawLine in text.split(whereSeparator: \.isNewline) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.isEmpty || line.hasPrefix("[") { continue }
            guard let eq = line.firstIndex(of: "=") else { continue }
            let key = line[..<eq].trimmingCharacters(in: .whitespaces).lowercased()
            let value = String(line[line.index(after: eq)...])

            if let n = trailingIndex(of: key, prefix: "per_frame_init_") {
                initBlocks.append((n, value))
            } else if let n = trailingIndex(of: key, prefix: "per_frame_") {
                frameBlocks.append((n, value))
            } else if let n = trailingIndex(of: key, prefix: "per_pixel_") {
                pixelBlocks.append((n, value))
            } else if key.hasPrefix("warp_") || key.hasPrefix("comp_") {
                preset.usesShaders = true
            } else {
                preset.params[key] = Double(value.trimmingCharacters(in: .whitespaces))
            }
        }

        preset.perFrameInit = join(initBlocks)
        preset.perFrame = join(frameBlocks)
        preset.perPixel = join(pixelBlocks)
        return preset
    }

    /// Returns the integer suffix if `key` starts with `prefix` and ends in digits.
    private static func trailingIndex(of key: String, prefix: String) -> Int? {
        guard key.hasPrefix(prefix) else { return nil }
        return Int(key.dropFirst(prefix.count))
    }

    /// Orders numbered blocks and joins them into one program.
    private static func join(_ blocks: [(Int, String)]) -> String {
        blocks.sorted { $0.0 < $1.0 }.map(\.1).joined(separator: "\n")
    }
}
