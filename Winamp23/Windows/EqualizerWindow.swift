//
//  EqualizerWindow.swift
//  Winamp23
//
//  Pixel-perfect composition of the classic 275x116 equalizer window. The ON
//  button toggles the AVAudioUnitEQ; the preamp and ten band sliders drive the
//  Equalizer, each drawing the value-indexed colored well behind the thumb and
//  feeding the live response curve in the graph display. Hosted in a borderless
//  NSWindow by the WindowManager.
//

import SwiftUI
import AppKit
import UniformTypeIdentifiers

struct EqualizerWindow: View {
    @Environment(SkinManager.self) private var skin
    @Environment(Equalizer.self) private var eq
    @Environment(WindowManager.self) private var windows

    @State private var window: NSWindow?
    @State private var shaded = false

    private var scale: CGFloat { skin.scale }
    private var currentSize: CGSize { shaded ? EqWindowLayout.shadeSize : EqWindowLayout.size }

    var body: some View {
        Group {
            if shaded { shadeBar } else { fullWindow }
        }
        .frame(width: currentSize.width * scale,
               height: currentSize.height * scale,
               alignment: .topLeading)
        .background(WindowAccessor { window = $0 })
        .onChange(of: scale) { resizeWindow() }
        .onChange(of: shaded) { resizeWindow() }
    }

    private var shadeBar: some View {
        ZStack(alignment: .topLeading) {
            SpriteView(name: "EQ_TITLE_BAR_SELECTED")
            WindowDragHandle()
                .frame(width: EqWindowLayout.shadeSize.width * scale,
                       height: EqWindowLayout.shadeSize.height * scale)
            SpriteButton(normal: "EQ_SHADE_BUTTON", active: "EQ_SHADE_BUTTON") {
                shaded = false
            }
            .placed(EqWindowLayout.shadeButton, scale: scale)
            SpriteButton(normal: "EQ_CLOSE_BUTTON", active: "EQ_CLOSE_BUTTON_ACTIVE") {
                windows.toggleEqualizer()
            }
            .placed(EqWindowLayout.closeButton, scale: scale)
        }
    }

    private var fullWindow: some View {
        ZStack(alignment: .topLeading) {
            SpriteView(name: "EQ_WINDOW_BACKGROUND")

            // Title bar (draggable) + shade + close
            SpriteView(name: "EQ_TITLE_BAR_SELECTED")
                .placed(EqWindowLayout.titleBar, scale: scale)
            WindowDragHandle()
                .frame(width: EqWindowLayout.titleBar.w * scale,
                       height: EqWindowLayout.titleBar.h * scale)
                .placed(EqWindowLayout.titleBar, scale: scale)
            SpriteButton(normal: "EQ_SHADE_BUTTON", active: "EQ_SHADE_BUTTON") {
                shaded = true
            }
            .placed(EqWindowLayout.shadeButton, scale: scale)
            SpriteButton(normal: "EQ_CLOSE_BUTTON", active: "EQ_CLOSE_BUTTON_ACTIVE") {
                windows.toggleEqualizer()
            }
            .placed(EqWindowLayout.closeButton, scale: scale)

            // ON / AUTO / presets
            spriteToggle(on: eq.enabled, normal: "EQ_ON_BUTTON", selected: "EQ_ON_BUTTON_SELECTED") {
                eq.toggleEnabled()
            }
            .placed(EqWindowLayout.onButton, scale: scale)
            spriteToggle(on: eq.autoGain, normal: "EQ_AUTO_BUTTON", selected: "EQ_AUTO_BUTTON_SELECTED") {
                eq.autoGain.toggle()
            }
            .placed(EqWindowLayout.autoButton, scale: scale)
            presetsMenu
                .placed(EqWindowLayout.presetsButton, scale: scale)

            // Response curve
            EqGraph()
                .placed(EqWindowLayout.graph, scale: scale)

            // Preamp + 10 band sliders
            EqSlider(gain: eq.preamp) { eq.preamp = $0 }
                .offset(x: EqWindowLayout.preampX * scale, y: EqWindowLayout.trackTop * scale)
            ForEach(0..<10, id: \.self) { i in
                EqSlider(gain: eq.gain(at: i)) { eq.setGain($0, at: i) }
                    .offset(x: (EqWindowLayout.firstBandX + CGFloat(i) * EqWindowLayout.bandStep) * scale,
                            y: EqWindowLayout.trackTop * scale)
            }
        }
    }

    private var presetsMenu: some View {
        Menu {
            ForEach(EqPreset.builtins) { preset in
                Button(preset.name) { preset.apply(to: eq) }
            }
            Divider()
            Button("Load Preset…") { loadPreset() }
            Button("Save Preset…") { savePreset() }
        } label: {
            SpriteView(name: "EQ_PRESETS_BUTTON")
        }
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
    }

    private var eqfType: UTType { UTType(filenameExtension: "eqf") ?? .data }

    private func loadPreset() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [eqfType]
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url, let data = try? Data(contentsOf: url) {
            eq.importEQF(data: data)
        }
    }

    private func savePreset() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [eqfType]
        panel.nameFieldStringValue = "Preset.eqf"
        if panel.runModal() == .OK, let url = panel.url {
            try? eq.exportEQF(name: "Preset").write(to: url)
        }
    }

    private func spriteToggle(on: Bool, normal: String, selected: String,
                              action: @escaping () -> Void) -> some View {
        SpriteView(name: on ? selected : normal)
            .contentShape(Rectangle())
            .onTapGesture { action() }
    }

    private func resizeWindow() {
        guard let window else { return }
        let newSize = CGSize(width: currentSize.width * scale,
                             height: currentSize.height * scale)
        let top = window.frame.maxY
        var frame = window.frame
        frame.size = newSize
        frame.origin.y = top - newSize.height // keep the top-left anchored
        window.setFrame(frame, display: true)
    }
}

/// A vertical EQ fader. Gain is -12...+12 dB; the thumb travels top (max) to
/// bottom (min) over `trackTravel` skin pixels, and the colored well behind it
/// is the value-indexed cell from EQMAIN's 14x2 background grid (15x65 cells).
struct EqSlider: View {
    @Environment(SkinManager.self) private var skin
    let gain: Float
    let onChange: (Float) -> Void

    @State private var dragging = false

    var body: some View {
        let scale = skin.scale
        let travel = EqWindowLayout.trackTravel
        let thumb = EqWindowLayout.thumbSize
        let well = EqWindowLayout.wellWidth
        let inset = (well - thumb) / 2
        let fraction = CGFloat((12 - gain) / 24) // 0 at +12 (top) … 1 at -12 (bottom)

        // Background cell: value 0…27 selects a cell in the 14-col x 2-row grid.
        let cell = min(27, max(0, Int(((gain + 12) / 24 * 27).rounded())))
        let col = cell % 14
        let row = cell / 14

        ZStack(alignment: .topLeading) {
            if let bg = skin.region(bitmap: SkinSprites.Bitmap.eqmain,
                                    x: 13 + col * 15, y: 164 + row * 65,
                                    w: Int(well), h: Int(travel + thumb)) {
                SpriteImageView(image: bg, scale: scale)
            }
            SpriteView(name: dragging ? "EQ_SLIDER_THUMB_SELECTED" : "EQ_SLIDER_THUMB")
                .offset(x: inset * scale, y: fraction * travel * scale)
        }
        .frame(width: well * scale, height: (travel + thumb) * scale, alignment: .topLeading)
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { g in
                    dragging = true
                    let y = g.location.y / scale - thumb / 2
                    let clamped = min(max(0, y), travel)
                    onChange(12 - Float(clamped / travel) * 24)
                }
                .onEnded { _ in dragging = false }
        )
    }
}

/// Draws the EQ response curve across the 113x19 graph area, interpolating the
/// ten band gains and coloring each column by EQMAIN's graph gradient.
struct EqGraph: View {
    @Environment(SkinManager.self) private var skin
    @Environment(Equalizer.self) private var eq

    private let width = 113
    private let height = 19

    var body: some View {
        let scale = skin.scale
        let colors = skin.graphLineColors
        let gains = eq.gains
        Canvas { ctx, _ in
            guard colors.count == height, gains.count > 1 else { return }
            for px in 0..<width {
                let g = interpolatedGain(at: px, gains: gains)
                let yf = (1 - (g + 12) / 24) * Float(height - 1) // +12 → top, -12 → bottom
                let y = min(height - 1, max(0, Int(yf.rounded())))
                let rect = CGRect(x: CGFloat(px) * scale, y: CGFloat(y) * scale,
                                  width: scale, height: scale)
                ctx.fill(Path(rect), with: .color(colors[y]))
            }
        }
        .frame(width: CGFloat(width) * scale, height: CGFloat(height) * scale, alignment: .topLeading)
    }

    private func interpolatedGain(at px: Int, gains: [Float]) -> Float {
        let t = Float(px) / Float(width - 1) * Float(gains.count - 1)
        let i0 = Int(t.rounded(.down))
        let i1 = min(i0 + 1, gains.count - 1)
        let frac = t - Float(i0)
        return gains[i0] * (1 - frac) + gains[i1] * frac
    }
}

/// A named graphic-EQ preset: a preamp plus ten band gains in dB (-12...+12).
struct EqPreset: Identifiable {
    let name: String
    let preamp: Float
    let gains: [Float]
    var id: String { name }

    func apply(to eq: Equalizer) {
        eq.preamp = preamp
        for (i, g) in gains.enumerated() { eq.setGain(g, at: i) }
    }

    /// Built-in presets, shaped to the ±12 dB range. Bands are
    /// 60, 170, 310, 600, 1k, 3k, 6k, 12k, 14k, 16k Hz.
    static let builtins: [EqPreset] = [
        EqPreset(name: "Flat", preamp: 0, gains: [0, 0, 0, 0, 0, 0, 0, 0, 0, 0]),
        EqPreset(name: "Rock", preamp: 0, gains: [6, 4, -5, -8, -3, 2, 5, 7, 7, 7]),
        EqPreset(name: "Pop", preamp: 0, gains: [-2, 4, 6, 6, 3, -1, -2, -2, -2, -2]),
        EqPreset(name: "Dance", preamp: 0, gains: [8, 6, 2, 0, 0, -5, -6, -6, 0, 0]),
        EqPreset(name: "Classical", preamp: 0, gains: [0, 0, 0, 0, 0, 0, -6, -6, -6, -8]),
        EqPreset(name: "Bass Boost", preamp: -2, gains: [9, 7, 5, 2, 0, 0, 0, 0, 0, 0]),
        EqPreset(name: "Treble Boost", preamp: -2, gains: [0, 0, 0, 0, 0, 2, 5, 7, 9, 9]),
        EqPreset(name: "Vocal", preamp: 0, gains: [-3, -2, 2, 4, 5, 5, 4, 2, -1, -2]),
        EqPreset(name: "Soft", preamp: 0, gains: [4, 2, 0, -2, -1, 2, 5, 6, 7, 8]),
        EqPreset(name: "Techno", preamp: 0, gains: [8, 6, 0, -5, -4, 0, 7, 9, 9, 8]),
    ]
}
