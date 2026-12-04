//
//  SkinSprites.swift
//  Winamp23
//
//  Sprite coordinate tables and main-window element layout, ported from
//  webamp's `js/skinSprites.ts` and `css/main-window.css`. Coordinates are in
//  skin pixels (1x); the renderer applies the double-size scale factor.
//

import CoreGraphics

/// A rectangular region within a named bitmap sprite sheet.
struct SpriteRect: Hashable {
    let bitmap: String
    let x: Int
    let y: Int
    let w: Int
    let h: Int

    var size: CGSize { CGSize(width: w, height: h) }
    var cgRect: CGRect { CGRect(x: x, y: y, width: w, height: h) }
}

/// An element's position and size on the 275x116 main window (1x pixels).
struct ElementFrame {
    let x: CGFloat
    let y: CGFloat
    let w: CGFloat
    let h: CGFloat

    var origin: CGPoint { CGPoint(x: x, y: y) }
    var size: CGSize { CGSize(width: w, height: h) }
}

enum SkinSprites {

    // MARK: Bitmap filenames

    enum Bitmap {
        static let main = "MAIN.BMP"
        static let titlebar = "TITLEBAR.BMP"
        static let cbuttons = "CBUTTONS.BMP"
        static let shufrep = "SHUFREP.BMP"
        static let monoster = "MONOSTER.BMP"
        static let playpaus = "PLAYPAUS.BMP"
        static let numbers = "NUMBERS.BMP"
        static let numsEx = "NUMS_EX.BMP"
        static let text = "TEXT.BMP"
        static let volume = "VOLUME.BMP"
        static let balance = "BALANCE.BMP"
        static let posbar = "POSBAR.BMP"
        static let eqmain = "EQMAIN.BMP"
        static let pledit = "PLEDIT.BMP"
    }

    /// All named sprites, keyed by the webamp sprite name.
    static let registry: [String: SpriteRect] = {
        var r: [String: SpriteRect] = [:]
        func add(_ name: String, _ bmp: String, _ x: Int, _ y: Int, _ w: Int, _ h: Int) {
            r[name] = SpriteRect(bitmap: bmp, x: x, y: y, w: w, h: h)
        }

        // MAIN background
        add("MAIN_BACKGROUND", Bitmap.main, 0, 0, 275, 116)

        // CBUTTONS (transport)
        let cb = Bitmap.cbuttons
        add("MAIN_PREVIOUS_BUTTON", cb, 0, 0, 23, 18)
        add("MAIN_PREVIOUS_BUTTON_ACTIVE", cb, 0, 18, 23, 18)
        add("MAIN_PLAY_BUTTON", cb, 23, 0, 23, 18)
        add("MAIN_PLAY_BUTTON_ACTIVE", cb, 23, 18, 23, 18)
        add("MAIN_PAUSE_BUTTON", cb, 46, 0, 23, 18)
        add("MAIN_PAUSE_BUTTON_ACTIVE", cb, 46, 18, 23, 18)
        add("MAIN_STOP_BUTTON", cb, 69, 0, 23, 18)
        add("MAIN_STOP_BUTTON_ACTIVE", cb, 69, 18, 23, 18)
        add("MAIN_NEXT_BUTTON", cb, 92, 0, 23, 18)
        add("MAIN_NEXT_BUTTON_ACTIVE", cb, 92, 18, 22, 18)
        add("MAIN_EJECT_BUTTON", cb, 114, 0, 22, 16)
        add("MAIN_EJECT_BUTTON_ACTIVE", cb, 114, 16, 22, 16)

        // TITLEBAR
        let tb = Bitmap.titlebar
        add("MAIN_TITLE_BAR", tb, 27, 15, 275, 14)
        add("MAIN_TITLE_BAR_SELECTED", tb, 27, 0, 275, 14)
        add("MAIN_OPTIONS_BUTTON", tb, 0, 0, 9, 9)
        add("MAIN_OPTIONS_BUTTON_DEPRESSED", tb, 0, 9, 9, 9)
        add("MAIN_MINIMIZE_BUTTON", tb, 9, 0, 9, 9)
        add("MAIN_MINIMIZE_BUTTON_DEPRESSED", tb, 9, 9, 9, 9)
        add("MAIN_SHADE_BUTTON", tb, 0, 18, 9, 9)
        add("MAIN_SHADE_BUTTON_DEPRESSED", tb, 9, 18, 9, 9)
        add("MAIN_CLOSE_BUTTON", tb, 18, 0, 9, 9)
        add("MAIN_CLOSE_BUTTON_DEPRESSED", tb, 18, 9, 9, 9)

        // Clutterbar (O/A/I/D/V strip) + main shade mode
        add("MAIN_CLUTTER_BAR_BACKGROUND", tb, 304, 0, 8, 43)
        add("MAIN_CLUTTER_BAR_BUTTON_O_SELECTED", tb, 304, 47, 8, 8)
        add("MAIN_CLUTTER_BAR_BUTTON_A_SELECTED", tb, 312, 55, 8, 7)
        add("MAIN_CLUTTER_BAR_BUTTON_I_SELECTED", tb, 320, 62, 8, 7)
        add("MAIN_CLUTTER_BAR_BUTTON_D_SELECTED", tb, 328, 69, 8, 8)
        add("MAIN_CLUTTER_BAR_BUTTON_V_SELECTED", tb, 336, 77, 8, 7)
        add("MAIN_SHADE_BACKGROUND", tb, 27, 42, 275, 14)
        add("MAIN_SHADE_BACKGROUND_SELECTED", tb, 27, 29, 275, 14)
        add("MAIN_SHADE_POSITION_BACKGROUND", tb, 0, 36, 17, 7)
        add("MAIN_SHADE_POSITION_THUMB", tb, 20, 36, 3, 7)

        // SHUFREP (shuffle / repeat / eq / pl toggles)
        let sr = Bitmap.shufrep
        add("MAIN_SHUFFLE_BUTTON", sr, 28, 0, 47, 15)
        add("MAIN_SHUFFLE_BUTTON_DEPRESSED", sr, 28, 15, 47, 15)
        add("MAIN_SHUFFLE_BUTTON_SELECTED", sr, 28, 30, 47, 15)
        add("MAIN_SHUFFLE_BUTTON_SELECTED_DEPRESSED", sr, 28, 45, 47, 15)
        add("MAIN_REPEAT_BUTTON", sr, 0, 0, 28, 15)
        add("MAIN_REPEAT_BUTTON_DEPRESSED", sr, 0, 15, 28, 15)
        add("MAIN_REPEAT_BUTTON_SELECTED", sr, 0, 30, 28, 15)
        add("MAIN_REPEAT_BUTTON_SELECTED_DEPRESSED", sr, 0, 45, 28, 15)
        add("MAIN_EQ_BUTTON", sr, 0, 61, 23, 12)
        add("MAIN_EQ_BUTTON_SELECTED", sr, 0, 73, 23, 12)
        add("MAIN_EQ_BUTTON_DEPRESSED", sr, 46, 61, 23, 12)
        add("MAIN_EQ_BUTTON_DEPRESSED_SELECTED", sr, 46, 73, 23, 12)
        add("MAIN_PLAYLIST_BUTTON", sr, 23, 61, 23, 12)
        add("MAIN_PLAYLIST_BUTTON_SELECTED", sr, 23, 73, 23, 12)
        add("MAIN_PLAYLIST_BUTTON_DEPRESSED", sr, 69, 61, 23, 12)
        add("MAIN_PLAYLIST_BUTTON_DEPRESSED_SELECTED", sr, 69, 73, 23, 12)

        // MONOSTER
        let ms = Bitmap.monoster
        add("MAIN_STEREO", ms, 0, 12, 29, 12)
        add("MAIN_STEREO_SELECTED", ms, 0, 0, 29, 12)
        add("MAIN_MONO", ms, 29, 12, 27, 12)
        add("MAIN_MONO_SELECTED", ms, 29, 0, 27, 12)

        // PLAYPAUS indicators
        let pp = Bitmap.playpaus
        add("MAIN_PLAYING_INDICATOR", pp, 0, 0, 9, 9)
        add("MAIN_PAUSED_INDICATOR", pp, 9, 0, 9, 9)
        add("MAIN_STOPPED_INDICATOR", pp, 18, 0, 9, 9)
        add("MAIN_NOT_WORKING_INDICATOR", pp, 36, 0, 9, 9)
        add("MAIN_WORKING_INDICATOR", pp, 39, 0, 9, 9)

        // NUMBERS (time digits)
        let nb = Bitmap.numbers
        add("NO_MINUS_SIGN", nb, 9, 6, 5, 1)
        add("MINUS_SIGN", nb, 20, 6, 5, 1)
        for d in 0...9 {
            add("DIGIT_\(d)", nb, d * 9, 0, 9, 13)
        }

        // VOLUME / BALANCE (sprite-sheet backgrounds + thumbs)
        add("MAIN_VOLUME_BACKGROUND", Bitmap.volume, 0, 0, 68, 420)
        add("MAIN_VOLUME_THUMB", Bitmap.volume, 15, 422, 14, 11)
        add("MAIN_VOLUME_THUMB_SELECTED", Bitmap.volume, 0, 422, 14, 11)
        add("MAIN_BALANCE_BACKGROUND", Bitmap.balance, 9, 0, 38, 420)
        add("MAIN_BALANCE_THUMB", Bitmap.balance, 15, 422, 14, 11)
        add("MAIN_BALANCE_THUMB_ACTIVE", Bitmap.balance, 0, 422, 14, 11)

        // POSBAR
        add("MAIN_POSITION_SLIDER_BACKGROUND", Bitmap.posbar, 0, 0, 248, 10)
        add("MAIN_POSITION_SLIDER_THUMB", Bitmap.posbar, 248, 0, 29, 10)
        add("MAIN_POSITION_SLIDER_THUMB_SELECTED", Bitmap.posbar, 278, 0, 29, 10)

        // EQMAIN (equalizer window)
        let eq = Bitmap.eqmain
        add("EQ_WINDOW_BACKGROUND", eq, 0, 0, 275, 116)
        add("EQ_TITLE_BAR", eq, 0, 149, 275, 14)
        add("EQ_TITLE_BAR_SELECTED", eq, 0, 134, 275, 14)
        add("EQ_SLIDER_THUMB", eq, 0, 164, 11, 11)
        add("EQ_SLIDER_THUMB_SELECTED", eq, 0, 176, 11, 11)
        add("EQ_CLOSE_BUTTON", eq, 0, 116, 9, 9)
        add("EQ_CLOSE_BUTTON_ACTIVE", eq, 0, 125, 9, 9)
        add("EQ_ON_BUTTON", eq, 10, 119, 26, 12)
        add("EQ_ON_BUTTON_DEPRESSED", eq, 128, 119, 26, 12)
        add("EQ_ON_BUTTON_SELECTED", eq, 69, 119, 26, 12)
        add("EQ_ON_BUTTON_SELECTED_DEPRESSED", eq, 187, 119, 26, 12)
        add("EQ_AUTO_BUTTON", eq, 36, 119, 32, 12)
        add("EQ_AUTO_BUTTON_DEPRESSED", eq, 154, 119, 32, 12)
        add("EQ_AUTO_BUTTON_SELECTED", eq, 95, 119, 32, 12)
        add("EQ_AUTO_BUTTON_SELECTED_DEPRESSED", eq, 213, 119, 32, 12)
        add("EQ_PRESETS_BUTTON", eq, 224, 164, 44, 12)
        add("EQ_PRESETS_BUTTON_SELECTED", eq, 224, 176, 44, 12)
        add("EQ_SHADE_BUTTON", eq, 254, 152, 9, 9)

        // PLEDIT (playlist window frame)
        let pl = Bitmap.pledit
        add("PLAYLIST_TOP_LEFT_SELECTED", pl, 0, 0, 25, 20)
        add("PLAYLIST_TITLE_BAR_SELECTED", pl, 26, 0, 100, 20)
        add("PLAYLIST_TOP_TILE_SELECTED", pl, 127, 0, 25, 20)
        add("PLAYLIST_TOP_RIGHT_CORNER_SELECTED", pl, 153, 0, 25, 20)
        add("PLAYLIST_LEFT_TILE", pl, 0, 42, 12, 29)
        add("PLAYLIST_RIGHT_TILE", pl, 31, 42, 20, 29)
        add("PLAYLIST_BOTTOM_LEFT_CORNER", pl, 0, 72, 125, 38)
        add("PLAYLIST_BOTTOM_RIGHT_CORNER", pl, 126, 72, 150, 38)
        add("PLAYLIST_CLOSE_SELECTED", pl, 52, 42, 9, 9)
        add("PLAYLIST_SCROLL_HANDLE", pl, 52, 53, 8, 18)
        add("PLAYLIST_SCROLL_HANDLE_SELECTED", pl, 61, 53, 8, 18)
        add("PLAYLIST_SHADE_BACKGROUND_LEFT", pl, 72, 42, 25, 14)
        add("PLAYLIST_SHADE_BACKGROUND", pl, 72, 57, 25, 14)
        add("PLAYLIST_SHADE_BACKGROUND_RIGHT_SELECTED", pl, 99, 42, 50, 14)
        add("PLAYLIST_COLLAPSE_SELECTED", pl, 62, 42, 9, 9)
        add("PLAYLIST_EXPAND_SELECTED", pl, 150, 42, 9, 9)

        // TEXT.BMP bitmap font (5x6 glyphs), registered as "TEXT_<unicode>".
        for (code, pos) in fontMap {
            add("TEXT_\(code)", Bitmap.text, pos.0, pos.1, charWidth, charHeight)
        }

        return r
    }()

    static func rect(_ name: String) -> SpriteRect? { registry[name] }

    // MARK: - Bitmap font

    static let charWidth = 5
    static let charHeight = 6

    /// Unicode scalar value → (x, y) in TEXT.BMP. Letters live in the a–z slots,
    /// so uppercase input is lowercased before lookup.
    static let fontMap: [Int: (Int, Int)] = {
        var m: [Int: (Int, Int)] = [:]
        for i in 0..<26 { m[97 + i] = (i * 5, 0) }        // a–z
        m[34] = (130, 0); m[64] = (135, 0); m[32] = (150, 0)  // "  @  space
        for i in 0...9 { m[48 + i] = (i * 5, 6) }         // 0–9
        let rowTwo: [(Int, Int)] = [
            (8230, 50), (46, 55), (58, 60), (40, 65), (41, 70), (45, 75), (39, 80),
            (33, 85), (95, 90), (43, 95), (92, 100), (47, 105), (91, 110), (93, 115),
            (94, 120), (38, 125), (37, 130), (44, 135), (61, 140), (36, 145), (35, 150),
        ]
        for (code, x) in rowTwo { m[code] = (x, 6) }
        let rowThree: [(Int, Int)] = [(197, 0), (214, 5), (196, 10), (63, 15), (42, 20)]
        for (code, x) in rowThree { m[code] = (x, 12) }
        return m
    }()

    /// Sprite name for a character, or the space glyph for anything unmapped.
    static func textSprite(for character: Character) -> String {
        let lowered = Character(character.lowercased())
        guard let scalar = lowered.unicodeScalars.first else { return "TEXT_32" }
        let code = Int(scalar.value)
        return fontMap[code] != nil ? "TEXT_\(code)" : "TEXT_32"
    }
}

/// Absolute positions of every element on the main window (webamp
/// `css/main-window.css`). The window itself is 275x116.
enum MainWindowLayout {
    static let size = CGSize(width: 275, height: 116)
    static let shadeSize = CGSize(width: 275, height: 14)

    static let titleBar = ElementFrame(x: 0, y: 0, w: 275, h: 14)
    static let optionsButton = ElementFrame(x: 6, y: 3, w: 9, h: 9)
    static let minimizeButton = ElementFrame(x: 244, y: 3, w: 9, h: 9)
    static let shadeButton = ElementFrame(x: 254, y: 3, w: 9, h: 9)
    static let closeButton = ElementFrame(x: 264, y: 3, w: 9, h: 9)

    static let clutterBar = ElementFrame(x: 10, y: 22, w: 8, h: 43)
    static let clutterO = ElementFrame(x: 10, y: 22, w: 8, h: 8)
    static let clutterA = ElementFrame(x: 10, y: 31, w: 8, h: 7)
    static let clutterI = ElementFrame(x: 10, y: 40, w: 8, h: 7)
    static let clutterD = ElementFrame(x: 10, y: 49, w: 8, h: 8)
    static let clutterV = ElementFrame(x: 10, y: 57, w: 8, h: 7)

    // Shade-mode (collapsed) elements.
    static let shadeTitle = ElementFrame(x: 79, y: 4, w: 150, h: 6)
    static let shadeTime = ElementFrame(x: 130, y: 4, w: 15, h: 6)
    static let playIndicator = ElementFrame(x: 26, y: 28, w: 9, h: 9)
    static let timeDisplay = ElementFrame(x: 39, y: 26, w: 59, h: 13)
    static let visualizer = ElementFrame(x: 24, y: 43, w: 76, h: 16)
    static let marquee = ElementFrame(x: 111, y: 24, w: 154, h: 6)
    static let kbps = ElementFrame(x: 111, y: 43, w: 15, h: 6)
    static let khz = ElementFrame(x: 156, y: 43, w: 10, h: 6)

    static let monoStereo = ElementFrame(x: 212, y: 41, w: 57, h: 12)
    static let mono = ElementFrame(x: 212, y: 41, w: 27, h: 12)
    static let stereo = ElementFrame(x: 239, y: 41, w: 29, h: 12)

    static let volume = ElementFrame(x: 107, y: 57, w: 68, h: 13)
    static let balance = ElementFrame(x: 177, y: 57, w: 38, h: 13)
    static let eqButton = ElementFrame(x: 219, y: 58, w: 23, h: 12)
    static let playlistButton = ElementFrame(x: 242, y: 58, w: 23, h: 12)

    static let position = ElementFrame(x: 16, y: 72, w: 248, h: 10)

    static let previous = ElementFrame(x: 16, y: 88, w: 23, h: 18)
    static let play = ElementFrame(x: 39, y: 88, w: 23, h: 18)
    static let pause = ElementFrame(x: 62, y: 88, w: 23, h: 18)
    static let stop = ElementFrame(x: 85, y: 88, w: 23, h: 18)
    static let next = ElementFrame(x: 108, y: 88, w: 22, h: 18)
    static let eject = ElementFrame(x: 136, y: 89, w: 22, h: 16)

    static let shuffle = ElementFrame(x: 164, y: 89, w: 47, h: 15)
    static let repeatButton = ElementFrame(x: 211, y: 89, w: 28, h: 15)
}

/// Absolute positions of every element on the 275x116 equalizer window
/// (webamp `css/equalizer-window.css`).
enum EqWindowLayout {
    static let size = CGSize(width: 275, height: 116)
    static let shadeSize = CGSize(width: 275, height: 14)

    static let titleBar = ElementFrame(x: 0, y: 0, w: 275, h: 14)
    static let shadeButton = ElementFrame(x: 254, y: 3, w: 9, h: 9)
    static let closeButton = ElementFrame(x: 264, y: 3, w: 9, h: 9)
    static let onButton = ElementFrame(x: 14, y: 18, w: 26, h: 12)
    static let autoButton = ElementFrame(x: 40, y: 18, w: 32, h: 12)
    static let presetsButton = ElementFrame(x: 217, y: 18, w: 44, h: 12)
    static let graph = ElementFrame(x: 86, y: 17, w: 113, h: 19)

    /// Vertical slider geometry. The 11px thumb travels `trackTravel` px, so its
    /// top ranges `trackTop ... trackTop + trackTravel` (max gain → min gain).
    static let trackTop: CGFloat = 38
    static let trackTravel: CGFloat = 52
    static let thumbSize: CGFloat = 11
    /// Width of each slider well (the value-indexed colored background cell).
    static let wellWidth: CGFloat = 15
    static let preampX: CGFloat = 21
    static let firstBandX: CGFloat = 78
    static let bandStep: CGFloat = 18
}
