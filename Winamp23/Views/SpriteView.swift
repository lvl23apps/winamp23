//
//  SpriteView.swift
//  Winamp23
//
//  Pixel-perfect SwiftUI building blocks for drawing skin sprites: a basic
//  sprite image, a two-state sprite button, the bitmap-font text/marquee, and
//  the NUMBERS time display. All scale by the SkinManager's double-size factor
//  using nearest-neighbor interpolation so pixels stay crisp.
//

import SwiftUI

/// Draws a single cropped sprite image at the current scale.
struct SpriteImageView: View {
    let image: SpriteImage
    let scale: CGFloat

    var body: some View {
        Image(decorative: image.cgImage, scale: 1, orientation: .up)
            .interpolation(.none)
            .antialiased(false)
            .resizable()
            .frame(width: image.size.width * scale, height: image.size.height * scale)
    }
}

/// Draws a named sprite resolved from the active skin.
struct SpriteView: View {
    @Environment(SkinManager.self) private var skin
    let name: String

    var body: some View {
        if let image = skin.sprite(name) {
            SpriteImageView(image: image, scale: skin.scale)
        }
    }
}

/// A clickable control backed by two sprites: a normal state and a
/// pressed/active state shown while the mouse is held down.
struct SpriteButton: View {
    @Environment(SkinManager.self) private var skin
    let normal: String
    let active: String
    let action: () -> Void

    @State private var pressed = false

    var body: some View {
        SpriteView(name: pressed ? active : normal)
            .contentShape(Rectangle())
            .highPriorityGesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { _ in pressed = true }
                    .onEnded { _ in
                        if pressed { action() }
                        pressed = false
                    }
            )
    }
}

/// Renders a string in the skin's TEXT.BMP bitmap font, auto-scrolling as a
/// marquee when the text is wider than the available region.
struct BitmapText: View {
    @Environment(SkinManager.self) private var skin
    let text: String
    /// Region width in skin (1x) pixels.
    let width: CGFloat
    var scroll: Bool = true

    private let separator = "  ***  "
    private let speed: Double = 30 // skin px / second

    var body: some View {
        let scale = skin.scale
        let charPts = CGFloat(SkinSprites.charWidth) * scale
        let contentPts = CGFloat(text.count) * charPts
        let regionPts = width * scale

        Group {
            if !scroll || contentPts <= regionPts {
                glyphRow(text)
            } else {
                marquee(charPts: charPts)
            }
        }
        .frame(width: regionPts,
               height: CGFloat(SkinSprites.charHeight) * scale,
               alignment: .leading)
        .clipped()
    }

    private func glyphRow(_ string: String) -> some View {
        HStack(spacing: 0) {
            ForEach(Array(string.enumerated()), id: \.offset) { _, ch in
                SpriteView(name: SkinSprites.textSprite(for: ch))
            }
        }
    }

    private func marquee(charPts: CGFloat) -> some View {
        let scrolling = text + separator
        let periodPts = CGFloat(scrolling.count) * charPts
        return TimelineView(.animation) { timeline in
            let t = timeline.date.timeIntervalSinceReferenceDate
            // speed is skin px/sec; charPts already folds in the scale factor.
            let travelPts = CGFloat(t * speed) * skin.scale
            let offset = travelPts.truncatingRemainder(dividingBy: max(1, periodPts))
            HStack(spacing: 0) {
                glyphRow(scrolling)
                glyphRow(scrolling)
            }
            .offset(x: -offset)
        }
    }
}

/// The MM:SS playback time, drawn from NUMBERS digit sprites at the exact
/// offsets webamp uses (colon gap is baked into MAIN.BMP).
struct TimeDisplay: View {
    @Environment(SkinManager.self) private var skin
    /// Seconds to display; negative renders a leading minus sign.
    let seconds: Int

    private let digitOffsets: [CGFloat] = [9, 21, 39, 51]

    var body: some View {
        let scale = skin.scale
        let value = abs(seconds)
        let minutes = min(99, value / 60)
        let secs = value % 60
        let digits = [minutes / 10, minutes % 10, secs / 10, secs % 10]

        ZStack(alignment: .topLeading) {
            if seconds < 0 {
                SpriteView(name: "MINUS_SIGN")
                    .offset(x: -1 * scale, y: 6 * scale)
            }
            ForEach(0..<4, id: \.self) { i in
                SpriteView(name: "DIGIT_\(digits[i])")
                    .offset(x: digitOffsets[i] * scale, y: 0)
            }
        }
        .frame(width: 59 * scale, height: 13 * scale, alignment: .topLeading)
    }
}
