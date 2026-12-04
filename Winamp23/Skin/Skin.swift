//
//  Skin.swift
//  Winamp23
//
//  In-memory representation of a loaded classic Winamp skin: decoded bitmap
//  sprite sheets plus parsed `viscolor.txt` / `pledit.txt` configuration. Call
//  `sprite(_:)` to resolve a webamp sprite name to a cropped, ready-to-draw
//  image.
//

import AppKit
import SwiftUI

/// A single cropped sprite ready for pixel-perfect drawing.
struct SpriteImage {
    let cgImage: CGImage
    /// Native sprite size in skin (1x) pixels.
    let size: CGSize
}

/// Playlist editor colors/font parsed from `pledit.txt` (stored for a later
/// milestone; parsed now so skin loading is complete).
struct PlaylistStyle {
    var normal: Color
    var current: Color
    var normalBackground: Color
    var selectedBackground: Color
    var font: String?
}

final class Skin {
    /// Decoded sprite sheets keyed by uppercased filename (e.g. "MAIN.BMP").
    private let bitmaps: [String: CGImage]
    /// 24 visualizer colors from `viscolor.txt`.
    let visColors: [Color]
    let playlistStyle: PlaylistStyle?

    private var spriteCache: [String: SpriteImage] = [:]

    init(bitmaps: [String: CGImage], visColors: [Color], playlistStyle: PlaylistStyle?) {
        self.bitmaps = bitmaps
        self.visColors = visColors
        self.playlistStyle = playlistStyle
    }

    /// Resolves a named sprite (from `SkinSprites`) to a cropped image.
    func sprite(_ name: String) -> SpriteImage? {
        if let cached = spriteCache[name] { return cached }
        guard let def = SkinSprites.rect(name),
              let sheet = bitmaps[def.bitmap.uppercased()] ?? fallbackSheet(for: def.bitmap) else { return nil }

        // CGImage uses a top-left origin, matching webamp's sprite coordinates.
        // Clamp the crop so an undersized/non-standard sheet can't crash us.
        let crop = CGRect(x: def.x, y: def.y, width: def.w, height: def.h)
            .intersection(CGRect(x: 0, y: 0, width: sheet.width, height: sheet.height))
        guard !crop.isNull, crop.width > 0, crop.height > 0,
              let cropped = sheet.cropping(to: crop) else { return nil }

        let image = SpriteImage(cgImage: cropped, size: def.size)
        spriteCache[name] = image
        return image
    }

    /// Supplies an alternate sheet when a skin omits the expected one. Many
    /// skins ship the extended digit sheet NUMS_EX.BMP instead of NUMBERS.BMP;
    /// the digit crops are laid out identically, so the time display still works.
    private func fallbackSheet(for bitmap: String) -> CGImage? {
        switch bitmap.uppercased() {
        case "NUMBERS.BMP": return bitmaps["NUMS_EX.BMP"]
        default: return nil
        }
    }

    /// The full decoded sheet for a bitmap (used by sliders whose "background"
    /// is itself a tall sprite sheet indexed by value).
    func bitmap(_ filename: String) -> CGImage? {
        bitmaps[filename.uppercased()]
    }

    /// The equalizer graph's vertical color gradient (EQ_GRAPH_LINE_COLORS),
    /// read top-to-bottom. Cached since it never changes for a loaded skin.
    lazy var graphLineColors: [Color] =
        verticalColors(bitmap: "EQMAIN.BMP", x: 115, y: 294, height: 19)

    /// Reads a 1px-wide vertical strip of a bitmap into an array of Colors,
    /// ordered top (y) to bottom (y + height - 1).
    private func verticalColors(bitmap filename: String, x: Int, y: Int, height: Int) -> [Color] {
        guard let sheet = bitmaps[filename.uppercased()],
              let strip = sheet.cropping(to: CGRect(x: x, y: y, width: 1, height: height)) else { return [] }
        var data = [UInt8](repeating: 0, count: height * 4)
        guard let ctx = CGContext(data: &data, width: 1, height: height,
                                  bitsPerComponent: 8, bytesPerRow: 4,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return [] }
        ctx.draw(strip, in: CGRect(x: 0, y: 0, width: 1, height: height))
        // CGContext is bottom-left origin, so reverse rows to read top→bottom.
        return (0..<height).map { row in
            let i = (height - 1 - row) * 4
            return Color(red: Double(data[i]) / 255,
                         green: Double(data[i + 1]) / 255,
                         blue: Double(data[i + 2]) / 255)
        }
    }

    /// Crops an arbitrary region from a bitmap. Used by the volume/balance
    /// sliders, whose background is a tall sheet indexed by the current value.
    func region(bitmap filename: String, x: Int, y: Int, w: Int, h: Int) -> SpriteImage? {
        guard let sheet = bitmaps[filename.uppercased()] else { return nil }
        let crop = CGRect(x: x, y: y, width: w, height: h)
            .intersection(CGRect(x: 0, y: 0, width: sheet.width, height: sheet.height))
        guard !crop.isNull, crop.width > 0, crop.height > 0,
              let cropped = sheet.cropping(to: crop) else { return nil }
        return SpriteImage(cgImage: cropped, size: CGSize(width: w, height: h))
    }
}
