//
//  SkinLoader.swift
//  Winamp23
//
//  Loads a `.wsz` skin archive into a `Skin`: unzips, decodes the BMP sprite
//  sheets via NSBitmapImageRep, and parses the `viscolor.txt` / `pledit.txt`
//  configuration files.
//

import AppKit
import SwiftUI

enum SkinLoader {

    enum LoadError: Error {
        case noBitmaps
    }

    /// Bitmaps the main window needs. We decode all present skin bitmaps, but
    /// require at least MAIN.BMP to consider the load successful.
    static let requiredBitmaps = ["MAIN.BMP"]

    static func load(data: Data) throws -> Skin {
        let archive = try ZipArchive(data: data)

        var bitmaps: [String: CGImage] = [:]
        for (name, bytes) in archive.entries where name.uppercased().hasSuffix(".BMP") {
            let key = (name as NSString).lastPathComponent.uppercased()
            if let image = decodeBMP(bytes) {
                bitmaps[key] = image
            }
        }

        guard requiredBitmaps.allSatisfy({ bitmaps[$0] != nil }) else {
            throw LoadError.noBitmaps
        }

        let visColors = parseVisColor(archive.data(named: "viscolor.txt"))
        let playlistStyle = parsePlEdit(archive.data(named: "pledit.txt"))

        return Skin(bitmaps: bitmaps, visColors: visColors, playlistStyle: playlistStyle)
    }

    /// Loads the skin bundled in the app's Resources, if present.
    static func loadBundled(named name: String = "base") -> Skin? {
        guard let url = Bundle.main.url(forResource: name, withExtension: "wsz")
                ?? Bundle.main.url(forResource: name, withExtension: "zip"),
              let data = try? Data(contentsOf: url) else { return nil }
        return try? load(data: data)
    }

    // MARK: - BMP decoding

    private static func decodeBMP(_ data: Data) -> CGImage? {
        guard let rep = NSBitmapImageRep(data: data) else { return nil }
        return rep.cgImage
    }

    // MARK: - viscolor.txt (24 RGB triples)

    private static func parseVisColor(_ data: Data?) -> [Color] {
        guard let data, let text = String(data: data, encoding: .utf8) else {
            return defaultVisColors
        }
        var colors: [Color] = []
        for rawLine in text.split(whereSeparator: \.isNewline) {
            // Each line is "r,g,b" with an optional "// comment".
            let line = rawLine.split(separator: "/").first.map(String.init) ?? String(rawLine)
            let parts = line.split(separator: ",").compactMap { Int($0.trimmingCharacters(in: .whitespaces)) }
            if parts.count >= 3 {
                colors.append(Color(red: Double(parts[0]) / 255,
                                    green: Double(parts[1]) / 255,
                                    blue: Double(parts[2]) / 255))
            }
            if colors.count == 24 { break }
        }
        return colors.count == 24 ? colors : defaultVisColors
    }

    // MARK: - pledit.txt ([Text] section with hex colors)

    private static func parsePlEdit(_ data: Data?) -> PlaylistStyle? {
        guard let data, let text = String(data: data, encoding: .utf8) else { return nil }
        var values: [String: String] = [:]
        for rawLine in text.split(whereSeparator: \.isNewline) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            guard let eq = line.firstIndex(of: "=") else { continue }
            let key = line[..<eq].trimmingCharacters(in: .whitespaces).lowercased()
            let value = line[line.index(after: eq)...].trimmingCharacters(in: .whitespaces)
            values[key] = value
        }
        func color(_ key: String, _ fallback: Color) -> Color {
            guard let hex = values[key] else { return fallback }
            return Color(hex: hex) ?? fallback
        }
        return PlaylistStyle(
            normal: color("normal", .green),
            current: color("current", .white),
            normalBackground: color("normalbg", .black),
            selectedBackground: color("selectedbg", Color(red: 0, green: 0, blue: 0.78)),
            font: values["font"]
        )
    }

    private static let defaultVisColors: [Color] = {
        // Classic green-to-orange spectrum fallback (base skin approximation).
        (0..<24).map { i -> Color in
            let red: Double = Double(min(255, i * 12)) / 255.0
            let green: Double = Double(max(0, 255 - i * 6)) / 255.0
            return Color(red: red, green: green, blue: 0.0)
        }
    }()
}

extension Color {
    /// Parses "#RRGGBB" / "RRGGBB" hex strings used by `pledit.txt`.
    init?(hex: String) {
        var s = hex.trimmingCharacters(in: .whitespaces)
        if s.hasPrefix("#") { s.removeFirst() }
        guard s.count == 6, let value = Int(s, radix: 16) else { return nil }
        self = Color(red: Double((value >> 16) & 0xFF) / 255,
                     green: Double((value >> 8) & 0xFF) / 255,
                     blue: Double(value & 0xFF) / 255)
    }
}
