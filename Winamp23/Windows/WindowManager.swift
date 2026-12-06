//
//  WindowManager.swift
//  Winamp23
//
//  Owns the borderless secondary windows (equalizer now; playlist to come) and
//  tracks their open state so the main-window toggle buttons can reflect it.
//  Injected into the environment by the AppDelegate.
//

import AppKit
import SwiftUI
import Observation

@MainActor
@Observable
final class WindowManager {
    private(set) var equalizerOpen = false
    private(set) var playlistOpen = false
    private(set) var milkdropOpen = false

    /// Set by the AppDelegate once the shared state and main window exist.
    @ObservationIgnored weak var mainWindow: NSWindow?
    @ObservationIgnored var skin: SkinManager?
    @ObservationIgnored var player: AudioPlayer?
    @ObservationIgnored var controller: PlaybackController?

    @ObservationIgnored private let dock = WindowDock()
    private var equalizerWindow: NSWindow?
    private var playlistWindow: NSWindow?
    private var milkdropWindow: NSWindow?
    @ObservationIgnored private var milkdropController: MilkdropController?
    @ObservationIgnored private var milkdropCloseObserver: (any NSObjectProtocol)?

    /// Registers the main window for docking/magnetism.
    func attachMainWindow(_ window: NSWindow) {
        mainWindow = window
        dock.setMain(window)
    }

    /// Entry point for the title-bar drag handles: runs a snapping, child-aware
    /// window drag so docked windows move together without chasing.
    func startWindowDrag(_ window: NSWindow, with event: NSEvent) {
        dock.drag(window, with: event)
    }

    func toggleEqualizer() {
        equalizerOpen ? closeEqualizer() : openEqualizer()
    }

    func togglePlaylist() {
        playlistOpen ? closePlaylist() : openPlaylist()
    }

    func toggleMilkdrop() {
        milkdropOpen ? closeMilkdrop() : openMilkdrop()
    }

    private func openMilkdrop() {
        guard let player else { return }
        let controller = MilkdropController()
        milkdropController = controller

        // A standard resizable window: fits the Metal view cleanly and supports
        // native full screen (green zoom button).
        let window = NSWindow(
            contentRect: CGRect(x: 0, y: 0, width: 640, height: 480),
            styleMask: [.titled, .closable, .resizable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        window.title = "Winamp23 — MilkDrop"
        window.collectionBehavior.insert(.fullScreenPrimary)
        window.contentView = NSHostingView(rootView: MilkdropContainer(player: player, controller: controller))
        window.isReleasedWhenClosed = false
        window.center()
        milkdropWindow = window

        // Closing via the titlebar resets our open state.
        milkdropCloseObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.willCloseNotification, object: window, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.milkdropOpen = false
                    self?.milkdropWindow = nil
                    self?.milkdropController = nil
                }
            }

        window.makeKeyAndOrderFront(nil)
        milkdropOpen = true
    }

    private func closeMilkdrop() {
        if let milkdropCloseObserver {
            NotificationCenter.default.removeObserver(milkdropCloseObserver)
        }
        milkdropCloseObserver = nil
        milkdropWindow?.orderOut(nil)
        milkdropWindow = nil
        milkdropController = nil
        milkdropOpen = false
    }

    // Preset navigation forwarded from the main window's Visualization menu.
    func milkdropNext() { milkdropController?.next() }
    func milkdropPrevious() { milkdropController?.previous() }
    func milkdropRandom() { milkdropController?.random() }
    func milkdropLoadPresets() { milkdropController?.loadFromDisk() }

    private func openEqualizer() {
        guard let skin, let player else { return }
        let root = EqualizerWindow()
            .environment(skin)
            .environment(player)
            .environment(player.equalizer)
            .environment(self)

        let window = BorderlessWindow(
            contentRect: CGRect(origin: .zero, size: EqWindowLayout.size),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        // Opaque rectangle: avoids transparent-layer recompositing while dragging.
        window.isOpaque = true
        window.backgroundColor = .black
        window.hasShadow = true
        window.level = .normal
        window.contentView = NSHostingView(rootView: root)
        stackBelowLowest(window, size: EqWindowLayout.size)
        equalizerWindow = window
        dock.addSecondary(window)
        window.makeKeyAndOrderFront(nil)
        dock.updateChildRelationships() // opens docked, so it follows the main
        equalizerOpen = true
    }

    private func closeEqualizer() {
        if let equalizerWindow { dock.removeSecondary(equalizerWindow) }
        equalizerWindow?.orderOut(nil)
        equalizerWindow = nil
        equalizerOpen = false
    }

    private func openPlaylist() {
        guard let skin, let controller else { return }
        let root = PlaylistWindow()
            .environment(skin)
            .environment(controller.playlist)
            .environment(controller)
            .environment(self)

        let window = BorderlessWindow(
            contentRect: CGRect(origin: .zero, size: PlaylistWindow.size),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        // Opaque rectangle: avoids transparent-layer recompositing while dragging.
        window.isOpaque = true
        window.backgroundColor = .black
        window.hasShadow = true
        window.level = .normal
        window.contentView = NSHostingView(rootView: root)
        stackBelowLowest(window, size: PlaylistWindow.size)
        playlistWindow = window
        dock.addSecondary(window)
        window.makeKeyAndOrderFront(nil)
        dock.updateChildRelationships() // opens docked, so it follows the main
        playlistOpen = true
    }

    private func closePlaylist() {
        if let playlistWindow { dock.removeSecondary(playlistWindow) }
        playlistWindow?.orderOut(nil)
        playlistWindow = nil
        playlistOpen = false
    }

    /// Positions a newly opened window flush beneath the lowest window already
    /// open in the stack (main + any open secondary), left-aligned to it, so
    /// windows never overlap and appear under whatever is already showing.
    private func stackBelowLowest(_ window: NSWindow, size logicalSize: CGSize, scaled: Bool = true) {
        let scale = scaled ? (skin?.scale ?? 1) : 1
        let size = CGSize(width: logicalSize.width * scale, height: logicalSize.height * scale)
        guard let main = mainWindow else {
            window.setFrame(NSRect(origin: .zero, size: size), display: false)
            window.center()
            return
        }
        let open = [main, equalizerWindow, playlistWindow, milkdropWindow].compactMap { $0 }.filter { $0 != window }
        let anchor = open.min(by: { $0.frame.minY < $1.frame.minY }) ?? main
        let origin = NSPoint(x: anchor.frame.minX, y: anchor.frame.minY - size.height)
        window.setFrame(NSRect(origin: origin, size: size), display: true)
    }
}
