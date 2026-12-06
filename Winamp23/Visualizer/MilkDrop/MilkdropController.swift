//
//  MilkdropController.swift
//  Winamp23
//
//  Owns the preset library and the currently-compiled preset. The renderer
//  reads `current` every frame; switching presets just recompiles it, so the
//  feedback texture morphs smoothly into the new look. Preset navigation is
//  driven from the MilkDrop window's keyboard and the main Visualization menu.
//

import Foundation
import AppKit
import SwiftUI
import QuartzCore
import Observation
import UniformTypeIdentifiers

@MainActor
@Observable
final class MilkdropController {
    let library = PresetLibrary()
    private(set) var index = 0
    private(set) var current: MilkdropPreset

    /// Cross-fade duration between presets (seconds).
    var blendDuration: Double = 2.5
    @ObservationIgnored private var blendFrom: MilkdropPreset?
    @ObservationIgnored private var blendStart: CFTimeInterval = 0

    /// A global color tint multiplied over the final image (white = unchanged).
    var tint: Color = .white
    /// When set, the tint hue rotates over time (driven by auto mode).
    var autoColor = false
    @ObservationIgnored private var colorHue = Double.random(in: 0..<1)

    /// Automatically advance to a random preset on an interval, rotating colors too.
    var autoAdvance = false {
        didSet {
            autoColor = autoAdvance
            autoAdvance ? startAutoAdvance() : stopAutoAdvance()
        }
    }
    var autoAdvanceInterval: Double = 20 { didSet { if autoAdvance { startAutoAdvance() } } }
    @ObservationIgnored private var autoAdvanceTimer: Timer?

    init() {
        current = MilkdropPreset(library.presets[0].milk)
    }

    var currentName: String { library.presets[index].name }

    /// The tint as linear RGB for the renderer. When auto-color is on, the hue
    /// rotates over time from the current base hue.
    func tintRGB() -> SIMD3<Float> {
        if autoColor {
            let hue = (colorHue + CACurrentMediaTime() * 0.03).truncatingRemainder(dividingBy: 1)
            return rgb(NSColor(hue: hue, saturation: 0.85, brightness: 1, alpha: 1))
        }
        return rgb(NSColor(tint))
    }

    private func rgb(_ color: NSColor) -> SIMD3<Float> {
        let c = color.usingColorSpace(.sRGB) ?? .white
        return SIMD3(Float(c.redComponent), Float(c.greenComponent), Float(c.blueComponent))
    }

    func select(_ newIndex: Int) {
        guard library.presets.indices.contains(newIndex), newIndex != index else { return }
        blendFrom = current
        blendStart = CACurrentMediaTime()
        index = newIndex
        current = MilkdropPreset(library.presets[newIndex].milk)
    }

    /// The outgoing preset and 0...1 progress while a cross-fade is active.
    func blend(at now: CFTimeInterval) -> (from: MilkdropPreset, progress: Double)? {
        guard let from = blendFrom else { return nil }
        let progress = (now - blendStart) / max(0.01, blendDuration)
        if progress >= 1 { blendFrom = nil; return nil }
        return (from, progress)
    }

    func next() { select((index + 1) % library.presets.count) }

    func previous() {
        select((index - 1 + library.presets.count) % library.presets.count)
    }

    func random() {
        // Shuffle the color too.
        colorHue = Double.random(in: 0..<1)
        if !autoColor { tint = Color(hue: colorHue, saturation: 0.85, brightness: 1) }

        guard library.presets.count > 1 else { return }
        var pick = index
        while pick == index { pick = Int.random(in: library.presets.indices) }
        select(pick)
    }

    private func startAutoAdvance() {
        stopAutoAdvance()
        autoAdvanceTimer = Timer.scheduledTimer(withTimeInterval: autoAdvanceInterval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.random() }
        }
    }

    private func stopAutoAdvance() {
        autoAdvanceTimer?.invalidate()
        autoAdvanceTimer = nil
    }

    /// Opens a file panel for `.milk` files/folders and loads what it finds.
    func loadFromDisk() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        if let milk = UTType(filenameExtension: "milk") {
            panel.allowedContentTypes = [milk, .folder]
        }
        guard panel.runModal() == .OK else { return }

        var files: [URL] = []
        for url in panel.urls {
            if (try? url.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true {
                let contents = (try? FileManager.default.contentsOfDirectory(
                    at: url, includingPropertiesForKeys: nil)) ?? []
                files += contents.filter { $0.pathExtension.lowercased() == "milk" }
            } else {
                files.append(url)
            }
        }
        let firstNew = library.presets.count
        if library.addFromDisk(urls: files) > 0 {
            select(firstNew) // jump to the first newly-loaded preset
        }
    }
}
