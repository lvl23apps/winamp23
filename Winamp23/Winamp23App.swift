//
//  Winamp23App.swift
//  Winamp23
//
//  Created by Scotland on 03/12/2026.
//

import SwiftUI
import AppKit

@main
struct Winamp23App: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        // The main window is a borderless NSWindow managed by AppDelegate, so
        // this scene only hosts the menu bar / Settings item.
        Settings { EmptyView() }
    }
}

/// Creates and owns the borderless main window and the shared skin/audio state.
final class AppDelegate: NSObject, NSApplicationDelegate {
    let skin = SkinManager()
    let player = AudioPlayer()
    let playlist = Playlist()
    lazy var controller = PlaybackController(player: player, playlist: playlist)
    let windows = WindowManager()
    private var mainWindow: BorderlessWindow?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSLog("Winamp23: applicationDidFinishLaunching, skin loaded = %@", skin.skin != nil ? "yes" : "no")
        NSApp.setActivationPolicy(.regular)

        // Connect the GPU now (before any audio plays) so first use of the
        // MilkDrop window doesn't trigger a connection that can click CoreAudio.
        DispatchQueue.global(qos: .userInitiated).async { VisualizerMetal.prewarm() }

        let root = MainWindow()
            .environment(skin)
            .environment(player)
            .environment(controller)
            .environment(windows)

        let size = MainWindowLayout.size
        let window = BorderlessWindow(
            contentRect: CGRect(origin: .zero, size: size),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        // The classic window is a solid rectangle fully covered by MAIN.BMP, so
        // an opaque window lets the server move the cached surface while dragging
        // instead of recompositing a transparent layer + shadow every frame.
        window.isOpaque = true
        window.backgroundColor = .black
        window.hasShadow = true
        // Dragging is restricted to the title bar (see WindowDragHandle in
        // MainWindow); the window background itself must not move the window.
        window.isMovableByWindowBackground = false
        window.level = .normal
        window.contentView = NSHostingView(rootView: root)
        window.center()
        mainWindow = window

        // Let the window manager build secondary windows (EQ, playlist) and
        // dock them relative to the main window.
        windows.skin = skin
        windows.player = player
        windows.controller = controller
        windows.attachMainWindow(window)

        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        window.orderFrontRegardless()
        NSLog("Winamp23: window shown, frame = %@, visible = %@",
              NSStringFromRect(window.frame), window.isVisible ? "yes" : "no")

        // TEMP: snapshot the content view to confirm SwiftUI is rendering.
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
            guard let view = window.contentView,
                  let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else {
                NSLog("Winamp23: snapshot failed (no rep)"); return
            }
            view.cacheDisplay(in: view.bounds, to: rep)
            if let png = rep.representation(using: .png, properties: [:]) {
                let dest = FileManager.default.temporaryDirectory.appendingPathComponent("winamp_content.png")
                do {
                    try png.write(to: dest)
                    NSLog("Winamp23: snapshot written to %@ size %.0fx%.0f", dest.path, view.bounds.width, view.bounds.height)
                } catch {
                    NSLog("Winamp23: snapshot write failed: %@", error.localizedDescription)
                }
            }
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }
}
