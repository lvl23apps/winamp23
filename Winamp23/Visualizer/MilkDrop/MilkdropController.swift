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
import Observation
import UniformTypeIdentifiers

@MainActor
@Observable
final class MilkdropController {
    let library = PresetLibrary()
    private(set) var index = 0
    private(set) var current: MilkdropPreset

    init() {
        current = MilkdropPreset(library.presets[0].milk)
    }

    var currentName: String { library.presets[index].name }

    func select(_ newIndex: Int) {
        guard library.presets.indices.contains(newIndex) else { return }
        index = newIndex
        current = MilkdropPreset(library.presets[newIndex].milk)
    }

    func next() { select((index + 1) % library.presets.count) }

    func previous() {
        select((index - 1 + library.presets.count) % library.presets.count)
    }

    func random() {
        guard library.presets.count > 1 else { return }
        var pick = index
        while pick == index { pick = Int.random(in: library.presets.indices) }
        select(pick)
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
