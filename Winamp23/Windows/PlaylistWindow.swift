//
//  PlaylistWindow.swift
//  Winamp23
//
//  Classic playlist editor: a frame tiled from PLEDIT.BMP corner/edge sprites
//  around a manually-scrolled track list. Click to select, double-click to
//  play; the bottom Add/Rem/Sel/Misc/List buttons open real menus; the right
//  edge has a draggable scroll handle; the collapse button / double-clicking
//  the title bar shades it to a thin strip. Hosted in a borderless NSWindow.
//

import SwiftUI
import AppKit
import UniformTypeIdentifiers

struct PlaylistWindow: View {
    @Environment(SkinManager.self) private var skin
    @Environment(Playlist.self) private var playlist
    @Environment(PlaybackController.self) private var controller
    @Environment(WindowManager.self) private var windows

    @State private var window: NSWindow?
    @State private var shaded = false
    @State private var scrollOffset: CGFloat = 0
    @State private var handleDragging = false
    @State private var handleDragStart: CGFloat?

    static let size = CGSize(width: 275, height: 186)
    static let shadeSize = CGSize(width: 275, height: 14)

    private var scale: CGFloat { skin.scale }
    private var style: PlaylistStyle? { skin.playlistStyle }
    private var currentSize: CGSize { shaded ? Self.shadeSize : Self.size }

    // Frame metrics (skin px).
    private let topH: CGFloat = 20
    private let bottomH: CGFloat = 38
    private let leftW: CGFloat = 12
    private let rightW: CGFloat = 20
    private let rowHeight: CGFloat = 9
    private let menuButtonY: CGFloat = 156

    var body: some View {
        Group {
            if shaded { shadeBar } else { fullWindow }
        }
        .frame(width: currentSize.width * scale, height: currentSize.height * scale, alignment: .topLeading)
        .background(WindowAccessor { window = $0 })
        .onChange(of: scale) { resizeWindow() }
        .onChange(of: shaded) { resizeWindow() }
        .contextMenu {
            Button("Add File…") { addFiles() }
            Button("Remove Selected") { playlist.removeSelected() }
            Button("Clear Playlist") { playlist.removeAll() }
        }
    }

    private var fullWindow: some View {
        let w = Self.size.width
        let h = Self.size.height
        return ZStack(alignment: .topLeading) {
            frame(width: w, height: h)
            trackList(width: w, height: h)
            scrollHandle(width: w, height: h)
            menuButtons

            // Draggable title + collapse (shade) + close
            WindowDragHandle()
                .frame(width: w * scale, height: topH * scale)
            SpriteButton(normal: "PLAYLIST_COLLAPSE_SELECTED", active: "PLAYLIST_COLLAPSE_SELECTED") {
                shaded = true
            }
            .offset(x: 254 * scale, y: 3 * scale)
            SpriteButton(normal: "PLAYLIST_CLOSE_SELECTED", active: "PLAYLIST_CLOSE_SELECTED") {
                windows.togglePlaylist()
            }
            .offset(x: 264 * scale, y: 3 * scale)
        }
    }

    // MARK: - Shade mode

    private var shadeBar: some View {
        let w = Self.shadeSize.width
        return ZStack(alignment: .topLeading) {
            sprite("PLAYLIST_SHADE_BACKGROUND_LEFT", x: 0, y: 0)
            ForEach(Array(stride(from: 25.0, to: w - 50, by: 25)), id: \.self) { x in
                sprite("PLAYLIST_SHADE_BACKGROUND", x: x, y: 0)
            }
            sprite("PLAYLIST_SHADE_BACKGROUND_RIGHT_SELECTED", x: w - 50, y: 0)
            WindowDragHandle()
                .frame(width: w * scale, height: Self.shadeSize.height * scale)
            SpriteButton(normal: "PLAYLIST_EXPAND_SELECTED", active: "PLAYLIST_EXPAND_SELECTED") {
                shaded = false
            }
            .offset(x: 254 * scale, y: 3 * scale)
            SpriteButton(normal: "PLAYLIST_CLOSE_SELECTED", active: "PLAYLIST_CLOSE_SELECTED") {
                windows.togglePlaylist()
            }
            .offset(x: 264 * scale, y: 3 * scale)
        }
    }

    // MARK: - Frame

    @ViewBuilder
    private func frame(width w: CGFloat, height h: CGFloat) -> some View {
        sprite("PLAYLIST_TOP_LEFT_SELECTED", x: 0, y: 0)
        ForEach(Array(stride(from: 25.0, to: w - 25, by: 25)), id: \.self) { x in
            sprite("PLAYLIST_TOP_TILE_SELECTED", x: x, y: 0)
        }
        sprite("PLAYLIST_TOP_RIGHT_CORNER_SELECTED", x: w - 25, y: 0)
        sprite("PLAYLIST_TITLE_BAR_SELECTED", x: (w - 100) / 2, y: 0)

        ForEach(Array(stride(from: topH, to: h - bottomH, by: 29)), id: \.self) { y in
            sprite("PLAYLIST_LEFT_TILE", x: 0, y: y)
            sprite("PLAYLIST_RIGHT_TILE", x: w - rightW, y: y)
        }

        sprite("PLAYLIST_BOTTOM_LEFT_CORNER", x: 0, y: h - bottomH)
        sprite("PLAYLIST_BOTTOM_RIGHT_CORNER", x: 125, y: h - bottomH)
    }

    private func sprite(_ name: String, x: CGFloat, y: CGFloat) -> some View {
        SpriteView(name: name).offset(x: x * scale, y: y * scale)
    }

    // MARK: - Track list (manual scrolling)

    private func trackList(width w: CGFloat, height h: CGFloat) -> some View {
        let bodyW = w - leftW - rightW
        let bodyH = h - topH - bottomH
        let maxOffset = max(0, CGFloat(playlist.tracks.count) * rowHeight - bodyH)
        let offset = min(scrollOffset, maxOffset)
        return ZStack(alignment: .topLeading) {
            (style?.normalBackground ?? .black)
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(playlist.tracks.enumerated()), id: \.element.id) { index, track in
                    row(index: index, track: track, width: bodyW)
                }
            }
            .offset(y: -offset * scale)
        }
        .frame(width: bodyW * scale, height: bodyH * scale, alignment: .topLeading)
        .clipped()
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 6)
                .onChanged { g in
                    scrollOffset = min(max(0, offset - g.translation.height / scale), maxOffset)
                }
        )
        .offset(x: leftW * scale, y: topH * scale)
    }

    private func row(index: Int, track: Playlist.Track, width: CGFloat) -> some View {
        let isCurrent = playlist.currentIndex == index
        let isSelected = playlist.selection.contains(track.id)
        let textColor = isCurrent ? (style?.current ?? .white) : (style?.normal ?? .green)
        return HStack(spacing: 4 * scale) {
            Text("\(index + 1). \(track.title)")
                .lineLimit(1)
                .truncationMode(.tail)
            Spacer(minLength: 0)
            Text(durationText(track.duration))
        }
        .font(.system(size: 8 * scale, weight: .regular, design: .monospaced))
        .foregroundStyle(textColor)
        .padding(.horizontal, 3 * scale)
        .frame(width: width * scale, height: rowHeight * scale, alignment: .leading)
        .background(isSelected ? (style?.selectedBackground ?? .blue) : .clear)
        .contentShape(Rectangle())
        .onTapGesture(count: 2) { controller.play(at: index) }
        .onTapGesture { playlist.selection = [track.id] }
    }

    private func durationText(_ duration: TimeInterval?) -> String {
        guard let duration else { return "" }
        let total = Int(duration.rounded())
        return String(format: "%d:%02d", total / 60, total % 60)
    }

    // MARK: - Scrollbar

    @ViewBuilder
    private func scrollHandle(width w: CGFloat, height h: CGFloat) -> some View {
        let bodyH = h - topH - bottomH
        let maxOffset = max(0, CGFloat(playlist.tracks.count) * rowHeight - bodyH)
        if maxOffset > 0 {
            let handleH: CGFloat = 18
            let travel = bodyH - handleH
            let fraction = min(scrollOffset, maxOffset) / maxOffset
            SpriteView(name: handleDragging ? "PLAYLIST_SCROLL_HANDLE_SELECTED" : "PLAYLIST_SCROLL_HANDLE")
                .offset(x: (w - rightW + 5) * scale, y: (topH + fraction * travel) * scale)
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { g in
                            handleDragging = true
                            let start = handleDragStart ?? min(scrollOffset, maxOffset)
                            if handleDragStart == nil { handleDragStart = start }
                            let perPixel = maxOffset / max(1, travel)
                            scrollOffset = min(max(0, start + g.translation.height / scale * perPixel), maxOffset)
                        }
                        .onEnded { _ in handleDragging = false; handleDragStart = nil }
                )
        }
    }

    // MARK: - Bottom menu buttons

    @ViewBuilder private var menuButtons: some View {
        menuButton(x: 14) {
            Button("Add File(s)…") { addFiles() }
            Button("Add Folder…") { addFolder() }
        }
        menuButton(x: 43) {
            Button("Remove Selected") { playlist.removeSelected() }
            Button("Crop (remove others)") { playlist.crop() }
            Button("Remove All") { playlist.removeAll() }
        }
        menuButton(x: 72) {
            Button("Select All") { playlist.selectAll() }
            Button("Select None") { playlist.selectNone() }
            Button("Invert Selection") { playlist.invertSelection() }
        }
        menuButton(x: 101) {
            Button("Sort by Title") { playlist.sortByTitle() }
        }
        menuButton(x: 231) {
            Button("New List") { playlist.removeAll() }
            Button("Save List…") { saveList() }
            Button("Load List…") { loadList() }
        }
    }

    private func menuButton(x: CGFloat, @ViewBuilder content: () -> some View) -> some View {
        Menu {
            content()
        } label: {
            Color.clear
                .frame(width: 22 * scale, height: 18 * scale)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .offset(x: x * scale, y: menuButtonY * scale)
    }

    // MARK: - File actions

    private func addFiles() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.audio, .mp3, .mpeg4Audio, .wav, .aiff]
        panel.allowsMultipleSelection = true
        if panel.runModal() == .OK { playlist.add(urls: panel.urls) }
    }

    private func addFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let dir = panel.url else { return }
        let exts: Set<String> = ["mp3", "m4a", "aac", "wav", "aif", "aiff", "flac"]
        let urls = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil))?
            .filter { exts.contains($0.pathExtension.lowercased()) }
            .sorted { $0.lastPathComponent.localizedCaseInsensitiveCompare($1.lastPathComponent) == .orderedAscending } ?? []
        playlist.add(urls: urls)
    }

    private var m3uType: UTType { UTType(filenameExtension: "m3u") ?? .plainText }

    private func saveList() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [m3uType]
        panel.nameFieldStringValue = "Playlist.m3u"
        if panel.runModal() == .OK, let url = panel.url {
            try? playlist.exportM3U().data(using: .utf8)?.write(to: url)
        }
    }

    private func loadList() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [m3uType]
        if panel.runModal() == .OK, let url = panel.url,
           let text = try? String(contentsOf: url, encoding: .utf8) {
            playlist.importM3U(text, relativeTo: url)
        }
    }

    private func resizeWindow() {
        guard let window else { return }
        let newSize = CGSize(width: currentSize.width * scale, height: currentSize.height * scale)
        let top = window.frame.maxY
        var frame = window.frame
        frame.size = newSize
        frame.origin.y = top - newSize.height
        window.setFrame(frame, display: true)
    }
}
