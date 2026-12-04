//
//  Visualizer.swift
//  Winamp23
//
//  The main-window visualizer. Renders the audio player's live spectrum or
//  oscilloscope data in the skin's VISCOLOR palette, pixel-blocky at any scale.
//  Clicking the area cycles modes, Winamp-style. New (non-classic) modes slot
//  in by adding a `VisualizerMode` case and a branch in `Canvas`.
//

import SwiftUI

/// Selectable visualizer styles. The first three are the classic Winamp set;
/// custom styles (ASCII plasma, matrix rain, pixel fly-through, …) get added
/// here as they come online.
enum VisualizerMode: String, CaseIterable, Identifiable {
    case off = "Off"
    case spectrum = "Spectrum Analyzer"
    case oscilloscope = "Oscilloscope"

    var id: String { rawValue }

    /// The next mode when the visualizer is clicked.
    var next: VisualizerMode {
        let all = Self.allCases
        let i = all.firstIndex(of: self) ?? 0
        return all[(i + 1) % all.count]
    }
}

struct Visualizer: View {
    @Environment(SkinManager.self) private var skin
    @Environment(AudioPlayer.self) private var player
    @Binding var mode: VisualizerMode

    /// Classic analyzer area, in skin pixels.
    private let width: CGFloat = 76
    private let height: CGFloat = 16
    private let barWidth: CGFloat = 3
    private let gap: CGFloat = 1

    var body: some View {
        let scale = skin.scale
        let colors = skin.visColors
        Canvas { ctx, _ in
            guard colors.count >= 24 else { return }
            switch mode {
            case .off:
                break
            case .spectrum:
                drawSpectrum(ctx, colors: colors, scale: scale)
            case .oscilloscope:
                drawOscilloscope(ctx, colors: colors, scale: scale)
            }
        }
        .frame(width: width * scale, height: height * scale, alignment: .topLeading)
        .contentShape(Rectangle())
        .onTapGesture { mode = mode.next }
    }

    // MARK: - Spectrum analyzer

    private func drawSpectrum(_ ctx: GraphicsContext, colors: [Color], scale: CGFloat) {
        let bars = player.spectrum
        let peaks = player.spectrumPeaks
        for (i, level) in bars.enumerated() {
            let x = CGFloat(i) * (barWidth + gap) * scale
            let rows = Int((CGFloat(level) * height).rounded())
            for r in 0..<max(0, rows) {
                // r = 0 is the bottom row; color ramps bottom→top (2→17).
                let color = colors[min(17, 2 + r)]
                fillPixel(ctx, x: x, row: Int(height) - 1 - r, w: barWidth, color: color, scale: scale)
            }
            // Falling peak cap.
            if i < peaks.count, peaks[i] > 0 {
                let peakRow = Int(height) - 1 - min(Int(height) - 1, Int((CGFloat(peaks[i]) * height).rounded()))
                fillPixel(ctx, x: x, row: peakRow, w: barWidth, color: colors[23], scale: scale)
            }
        }
    }

    // MARK: - Oscilloscope

    private func drawOscilloscope(_ ctx: GraphicsContext, colors: [Color], scale: CGFloat) {
        let wave = player.waveform
        guard !wave.isEmpty else { return }
        let maxRow = Int(height) - 1
        var previousRow = row(for: wave[0], maxRow: maxRow)
        for x in 0..<min(Int(width), wave.count) {
            let currentRow = row(for: wave[x], maxRow: maxRow)
            // Connect to the previous column so the trace is continuous.
            let lo = min(previousRow, currentRow)
            let hi = max(previousRow, currentRow)
            let color = scopeColor(for: wave[x], colors: colors)
            for r in lo...hi {
                fillPixel(ctx, x: CGFloat(x) * scale, row: r, w: 1, color: color, scale: scale)
            }
            previousRow = currentRow
        }
    }

    private func row(for value: Float, maxRow: Int) -> Int {
        // value +1 → top row 0, value -1 → bottom row.
        let r = Int((CGFloat(1 - value) / 2 * CGFloat(maxRow)).rounded())
        return min(maxRow, max(0, r))
    }

    /// Oscilloscope colors are VISCOLOR entries 18...22, indexed by amplitude.
    private func scopeColor(for value: Float, colors: [Color]) -> Color {
        let band = min(4, Int(abs(value) * 5))
        return colors[18 + band]
    }

    // MARK: - Helpers

    /// Fills one skin-pixel cell (blocky at any scale).
    private func fillPixel(_ ctx: GraphicsContext, x: CGFloat, row: Int, w: CGFloat,
                           color: Color, scale: CGFloat) {
        let rect = CGRect(x: x, y: CGFloat(row) * scale, width: w * scale, height: scale)
        ctx.fill(Path(rect), with: .color(color))
    }
}
