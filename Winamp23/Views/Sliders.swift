//
//  Sliders.swift
//  Winamp23
//
//  The three sprite-based sliders on the main window. Volume and balance draw a
//  value-indexed background sheet (28 frames of 15px) plus a draggable thumb;
//  the position bar draws a static track with a wide thumb. All coordinates are
//  in skin (1x) pixels, scaled by the SkinManager.
//

import SwiftUI

/// Volume fader (0...1). Background sheet row reflects the level.
struct VolumeSlider: View {
    @Environment(SkinManager.self) private var skin
    @Binding var value: Float
    @State private var dragging = false

    private let trackWidth: CGFloat = 68
    private let thumbWidth: CGFloat = 14

    var body: some View {
        let scale = skin.scale
        let frame = min(27, max(0, Int((value * 27).rounded())))
        ZStack(alignment: .topLeading) {
            if let bg = skin.region(bitmap: SkinSprites.Bitmap.volume, x: 0, y: frame * 15, w: 68, h: 15) {
                SpriteImageView(image: bg, scale: scale)
            }
            SpriteView(name: dragging ? "MAIN_VOLUME_THUMB_SELECTED" : "MAIN_VOLUME_THUMB")
                .offset(x: CGFloat(value) * (trackWidth - thumbWidth) * scale, y: 1 * scale)
        }
        .frame(width: trackWidth * scale, height: 15 * scale, alignment: .topLeading)
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { g in
                    dragging = true
                    let x = g.location.x / scale - thumbWidth / 2
                    value = Float(min(max(0, x / (trackWidth - thumbWidth)), 1))
                }
                .onEnded { _ in dragging = false }
        )
    }
}

/// Balance fader (-1...1). Background row reflects distance from center.
struct BalanceSlider: View {
    @Environment(SkinManager.self) private var skin
    @Binding var value: Float
    @State private var dragging = false

    private let trackWidth: CGFloat = 38
    private let thumbWidth: CGFloat = 14

    var body: some View {
        let scale = skin.scale
        let frame = min(27, max(0, Int((abs(value) * 27).rounded())))
        ZStack(alignment: .topLeading) {
            if let bg = skin.region(bitmap: SkinSprites.Bitmap.balance, x: 9, y: frame * 15, w: 38, h: 15) {
                SpriteImageView(image: bg, scale: scale)
            }
            SpriteView(name: dragging ? "MAIN_BALANCE_THUMB_ACTIVE" : "MAIN_BALANCE_THUMB")
                .offset(x: CGFloat((value + 1) / 2) * (trackWidth - thumbWidth) * scale, y: 1 * scale)
        }
        .frame(width: trackWidth * scale, height: 15 * scale, alignment: .topLeading)
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { g in
                    dragging = true
                    let x = g.location.x / scale - thumbWidth / 2
                    let normalized = x / (trackWidth - thumbWidth) // 0...1
                    var b = Float(normalized * 2 - 1)
                    if abs(b) < 0.12 { b = 0 } // snap to center like Winamp
                    value = min(max(-1, b), 1)
                }
                .onEnded { _ in dragging = false }
        )
    }
}

/// Seek bar (0...1). Reports scrubbing live and commits on release.
struct PositionSlider: View {
    @Environment(SkinManager.self) private var skin
    /// Current playback progress 0...1 (ignored while actively scrubbing).
    let progress: Double
    let enabled: Bool
    let onScrub: (Double) -> Void
    let onCommit: (Double) -> Void

    @State private var dragging = false
    @State private var scrubValue: Double = 0

    private let trackWidth: CGFloat = 248
    private let thumbWidth: CGFloat = 29

    var body: some View {
        let scale = skin.scale
        let value = dragging ? scrubValue : progress
        ZStack(alignment: .topLeading) {
            SpriteView(name: "MAIN_POSITION_SLIDER_BACKGROUND")
            if enabled {
                SpriteView(name: dragging ? "MAIN_POSITION_SLIDER_THUMB_SELECTED" : "MAIN_POSITION_SLIDER_THUMB")
                    .offset(x: CGFloat(value) * (trackWidth - thumbWidth) * scale, y: 0)
            }
        }
        .frame(width: trackWidth * scale, height: 10 * scale, alignment: .topLeading)
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { g in
                    guard enabled else { return }
                    dragging = true
                    let x = g.location.x / scale - thumbWidth / 2
                    scrubValue = Double(min(max(0, x / (trackWidth - thumbWidth)), 1))
                    onScrub(scrubValue)
                }
                .onEnded { _ in
                    guard enabled else { return }
                    dragging = false
                    onCommit(scrubValue)
                }
        )
    }
}
