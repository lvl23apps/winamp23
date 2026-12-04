//
//  SkinManager.swift
//  Winamp23
//
//  Observable holder for the currently loaded skin and the double-size scale
//  factor. Injected into the environment so every window re-renders when the
//  skin changes.
//

import SwiftUI
import Observation

@Observable
final class SkinManager {
    /// The active skin, or `nil` until one loads.
    private(set) var skin: Skin?
    /// Render scale: 1 for normal, 2 for Winamp's "double size" mode.
    var scale: CGFloat = 1

    init() {
        skin = SkinLoader.loadBundled()
    }

    /// The 24 `viscolor.txt` entries of the active skin (empty until loaded).
    var visColors: [Color] { skin?.visColors ?? [] }

    /// The equalizer graph's 19-color vertical gradient (empty until loaded).
    var graphLineColors: [Color] { skin?.graphLineColors ?? [] }

    /// Parsed playlist-editor colors/font (`pledit.txt`), if available.
    var playlistStyle: PlaylistStyle? { skin?.playlistStyle }

    /// Resolves a named sprite from the active skin.
    func sprite(_ name: String) -> SpriteImage? { skin?.sprite(name) }

    /// Crops an arbitrary bitmap region from the active skin (value-indexed
    /// slider backgrounds).
    func region(bitmap: String, x: Int, y: Int, w: Int, h: Int) -> SpriteImage? {
        skin?.region(bitmap: bitmap, x: x, y: y, w: w, h: h)
    }

    /// Loads a skin from a `.wsz` file on disk, replacing the current one.
    func loadSkin(at url: URL) {
        guard let data = try? Data(contentsOf: url),
              let loaded = try? SkinLoader.load(data: data) else { return }
        skin = loaded
    }

    /// Restores the classic skin bundled with the app.
    func resetToDefaultSkin() {
        if let bundled = SkinLoader.loadBundled() { skin = bundled }
    }

    func toggleDoubleSize() {
        scale = scale == 1 ? 2 : 1
    }
}
