//
//  MainWindow.swift
//  Winamp23
//
//  Pixel-perfect composition of the classic 275x116 Winamp main window. Every
//  control is positioned using the absolute skin coordinates in
//  `MainWindowLayout` and wired to the AudioPlayer. Hosted inside a borderless
//  NSWindow (see AppDelegate); dragging the background moves the window.
//

import SwiftUI
import AppKit
import UniformTypeIdentifiers

struct MainWindow: View {
    @Environment(SkinManager.self) private var skin
    @Environment(AudioPlayer.self) private var player
    @Environment(PlaybackController.self) private var controller
    @Environment(WindowManager.self) private var windows

    @State private var window: NSWindow?
    /// While scrubbing the seek bar, the time display previews this position.
    @State private var scrubPreview: TimeInterval?
    /// Time display shows remaining (negative) instead of elapsed.
    @State private var showRemaining = false
    /// Window collapsed to its titlebar strip.
    @State private var shaded = false
    @State private var alwaysOnTop = false
    @State private var visualizerMode: VisualizerMode = .spectrum

    private var currentSize: CGSize { shaded ? MainWindowLayout.shadeSize : MainWindowLayout.size }

    private var displayedSeconds: Int {
        let base = scrubPreview ?? player.currentTime
        if showRemaining, player.hasTrack {
            return -Int((player.duration - base).rounded())
        }
        return Int(base)
    }

    private var scale: CGFloat { skin.scale }

    private var progress: Double {
        player.duration > 0 ? player.currentTime / player.duration : 0
    }

    private var indicatorSprite: String {
        if player.isPlaying { return "MAIN_PLAYING_INDICATOR" }
        if player.isPaused { return "MAIN_PAUSED_INDICATOR" }
        return "MAIN_STOPPED_INDICATOR"
    }

    private var titleText: String {
        player.hasTrack ? player.trackTitle : "WINAMP"
    }

    var body: some View {
        Group {
            if shaded { shadeBar } else { fullWindow }
        }
        .frame(width: currentSize.width * scale,
               height: currentSize.height * scale,
               alignment: .topLeading)
        .background(WindowAccessor { window = $0 })
        .onChange(of: scale) { resizeWindow() }
        .onChange(of: shaded) { resizeWindow() }
        .onDrop(of: [.fileURL], isTargeted: nil, perform: handleDrop)
        .contextMenu { optionsMenuItems }
    }

    private var fullWindow: some View {
        ZStack(alignment: .topLeading) {
            SpriteView(name: "MAIN_BACKGROUND")

            // Title bar + window buttons
            SpriteView(name: "MAIN_TITLE_BAR_SELECTED")
                .placed(MainWindowLayout.titleBar, scale: scale)
            // Only the title bar drags the window. Placed beneath the window
            // buttons below so they keep receiving clicks.
            WindowDragHandle()
                .frame(width: MainWindowLayout.titleBar.w * scale,
                       height: MainWindowLayout.titleBar.h * scale)
                .placed(MainWindowLayout.titleBar, scale: scale)
            optionsButton
                .placed(MainWindowLayout.optionsButton, scale: scale)
            SpriteButton(normal: "MAIN_MINIMIZE_BUTTON", active: "MAIN_MINIMIZE_BUTTON_DEPRESSED") {
                window?.miniaturize(nil)
            }
            .placed(MainWindowLayout.minimizeButton, scale: scale)
            SpriteButton(normal: "MAIN_SHADE_BUTTON", active: "MAIN_SHADE_BUTTON_DEPRESSED") {
                shaded = true
            }
            .placed(MainWindowLayout.shadeButton, scale: scale)
            SpriteButton(normal: "MAIN_CLOSE_BUTTON", active: "MAIN_CLOSE_BUTTON_DEPRESSED") {
                NSApp.terminate(nil)
            }
            .placed(MainWindowLayout.closeButton, scale: scale)

            clutterbar

            // Status + info
            SpriteView(name: indicatorSprite)
                .placed(MainWindowLayout.playIndicator, scale: scale)
            TimeDisplay(seconds: displayedSeconds)
                .contentShape(Rectangle())
                .onTapGesture { showRemaining.toggle() }
                .placed(MainWindowLayout.timeDisplay, scale: scale)
            Visualizer(mode: $visualizerMode)
                .placed(MainWindowLayout.visualizer, scale: scale)
            BitmapText(text: titleText, width: MainWindowLayout.marquee.w)
                .placed(MainWindowLayout.marquee, scale: scale)
            BitmapText(text: player.hasTrack ? "\(player.bitrateKbps)" : "", width: MainWindowLayout.kbps.w, scroll: false)
                .placed(MainWindowLayout.kbps, scale: scale)
            BitmapText(text: player.hasTrack ? "\(player.sampleRateHz / 1000)" : "", width: MainWindowLayout.khz.w, scroll: false)
                .placed(MainWindowLayout.khz, scale: scale)

            SpriteView(name: (!player.isStereo && player.hasTrack) ? "MAIN_MONO_SELECTED" : "MAIN_MONO")
                .placed(MainWindowLayout.mono, scale: scale)
            SpriteView(name: (player.isStereo && player.hasTrack) ? "MAIN_STEREO_SELECTED" : "MAIN_STEREO")
                .placed(MainWindowLayout.stereo, scale: scale)

            // Faders
            VolumeSlider(value: volumeBinding)
                .placed(MainWindowLayout.volume, scale: scale)
            BalanceSlider(value: balanceBinding)
                .placed(MainWindowLayout.balance, scale: scale)

            // EQ toggle opens/closes the equalizer window; Playlist arrives next.
            toggle(on: Binding(get: { windows.equalizerOpen }, set: { _ in windows.toggleEqualizer() }),
                   normal: "MAIN_EQ_BUTTON", selected: "MAIN_EQ_BUTTON_SELECTED")
                .placed(MainWindowLayout.eqButton, scale: scale)
            toggle(on: Binding(get: { windows.playlistOpen }, set: { _ in windows.togglePlaylist() }),
                   normal: "MAIN_PLAYLIST_BUTTON", selected: "MAIN_PLAYLIST_BUTTON_SELECTED")
                .placed(MainWindowLayout.playlistButton, scale: scale)

            // Seek bar
            PositionSlider(progress: progress, enabled: player.hasTrack,
                           onScrub: { v in scrubPreview = v * player.duration },
                           onCommit: { v in
                               player.seek(to: v * player.duration)
                               scrubPreview = nil
                           })
                .placed(MainWindowLayout.position, scale: scale)

            // Transport
            SpriteButton(normal: "MAIN_PREVIOUS_BUTTON", active: "MAIN_PREVIOUS_BUTTON_ACTIVE") {
                controller.playPrevious()
            }
            .placed(MainWindowLayout.previous, scale: scale)
            SpriteButton(normal: "MAIN_PLAY_BUTTON", active: "MAIN_PLAY_BUTTON_ACTIVE") {
                player.play()
            }
            .placed(MainWindowLayout.play, scale: scale)
            SpriteButton(normal: "MAIN_PAUSE_BUTTON", active: "MAIN_PAUSE_BUTTON_ACTIVE") {
                player.togglePlayPause()
            }
            .placed(MainWindowLayout.pause, scale: scale)
            SpriteButton(normal: "MAIN_STOP_BUTTON", active: "MAIN_STOP_BUTTON_ACTIVE") {
                player.stop()
            }
            .placed(MainWindowLayout.stop, scale: scale)
            SpriteButton(normal: "MAIN_NEXT_BUTTON", active: "MAIN_NEXT_BUTTON_ACTIVE") {
                controller.playNext()
            }
            .placed(MainWindowLayout.next, scale: scale)
            SpriteButton(normal: "MAIN_EJECT_BUTTON", active: "MAIN_EJECT_BUTTON_ACTIVE") {
                openAudioFile()
            }
            .placed(MainWindowLayout.eject, scale: scale)

            // Shuffle / Repeat toggles
            toggle(on: shuffleBinding, normal: "MAIN_SHUFFLE_BUTTON", selected: "MAIN_SHUFFLE_BUTTON_SELECTED")
                .placed(MainWindowLayout.shuffle, scale: scale)
            toggle(on: repeatBinding, normal: "MAIN_REPEAT_BUTTON", selected: "MAIN_REPEAT_BUTTON_SELECTED")
                .placed(MainWindowLayout.repeatButton, scale: scale)
        }
    }

    // MARK: - Shade mode

    private var shadeBar: some View {
        ZStack(alignment: .topLeading) {
            SpriteView(name: "MAIN_SHADE_BACKGROUND_SELECTED")
            WindowDragHandle()
                .frame(width: MainWindowLayout.shadeSize.width * scale,
                       height: MainWindowLayout.shadeSize.height * scale)
            BitmapText(text: titleText, width: MainWindowLayout.shadeTitle.w)
                .placed(MainWindowLayout.shadeTitle, scale: scale)
            SpriteButton(normal: "MAIN_SHADE_BUTTON", active: "MAIN_SHADE_BUTTON_DEPRESSED") {
                shaded = false
            }
            .placed(MainWindowLayout.shadeButton, scale: scale)
            SpriteButton(normal: "MAIN_CLOSE_BUTTON", active: "MAIN_CLOSE_BUTTON_DEPRESSED") {
                NSApp.terminate(nil)
            }
            .placed(MainWindowLayout.closeButton, scale: scale)
        }
    }

    // MARK: - Options menu + clutterbar

    @ViewBuilder private var optionsMenuItems: some View {
        Button("Open File…") { openAudioFile() }
        Button("Load Skin…") { openSkinFile() }
        Button("Reset to Default Skin") { skin.resetToDefaultSkin() }
        Divider()
        Button(scale == 1 ? "Double Size" : "Normal Size") { skin.toggleDoubleSize() }
        Button(shaded ? "Unshade" : "Windowshade Mode") { shaded.toggle() }
        Button(showRemaining ? "Time Elapsed" : "Time Remaining") { showRemaining.toggle() }
        Button(alwaysOnTop ? "✓ Always On Top" : "Always On Top") { toggleAlwaysOnTop() }
        Menu("Visualization") {
            ForEach(VisualizerMode.allCases) { mode in
                Button((visualizerMode == mode ? "✓ " : "") + mode.rawValue) {
                    visualizerMode = mode
                }
            }
            Divider()
            Button((windows.milkdropOpen ? "✓ " : "") + "MilkDrop…") { windows.toggleMilkdrop() }
            if windows.milkdropOpen {
                Button("Next Preset") { windows.milkdropNext() }
                Button("Previous Preset") { windows.milkdropPrevious() }
                Button("Random Preset") { windows.milkdropRandom() }
                Button("Load Presets…") { windows.milkdropLoadPresets() }
            }
        }
        Divider()
        Button("Quit Winamp23") { NSApp.terminate(nil) }
    }

    private var optionsButton: some View {
        Menu {
            optionsMenuItems
        } label: {
            SpriteView(name: "MAIN_OPTIONS_BUTTON")
        }
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
    }

    @ViewBuilder private var clutterbar: some View {
        SpriteView(name: "MAIN_CLUTTER_BAR_BACKGROUND")
            .placed(MainWindowLayout.clutterBar, scale: scale)
        // O: options menu
        Menu {
            optionsMenuItems
        } label: {
            SpriteView(name: "MAIN_CLUTTER_BAR_BUTTON_O_SELECTED").opacity(0.001)
                .frame(width: MainWindowLayout.clutterO.w * scale,
                       height: MainWindowLayout.clutterO.h * scale)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
        .placed(MainWindowLayout.clutterO, scale: scale)
        // A: always on top
        clutterToggle(MainWindowLayout.clutterA, sprite: "MAIN_CLUTTER_BAR_BUTTON_A_SELECTED", on: alwaysOnTop) {
            toggleAlwaysOnTop()
        }
        // D: double size
        clutterToggle(MainWindowLayout.clutterD, sprite: "MAIN_CLUTTER_BAR_BUTTON_D_SELECTED", on: scale == 2) {
            skin.toggleDoubleSize()
        }
    }

    private func clutterToggle(_ frame: ElementFrame, sprite: String, on: Bool,
                               action: @escaping () -> Void) -> some View {
        ZStack(alignment: .topLeading) {
            Color.clear
            if on { SpriteView(name: sprite) }
        }
        .frame(width: frame.w * scale, height: frame.h * scale, alignment: .topLeading)
        .contentShape(Rectangle())
        .onTapGesture(perform: action)
        .placed(frame, scale: scale)
    }

    private func toggleAlwaysOnTop() {
        alwaysOnTop.toggle()
        window?.level = alwaysOnTop ? .floating : .normal
    }

    // MARK: - Bindings

    private var volumeBinding: Binding<Float> {
        Binding(get: { player.volume }, set: { player.volume = $0 })
    }
    private var balanceBinding: Binding<Float> {
        Binding(get: { player.balance }, set: { player.balance = $0 })
    }
    private var shuffleBinding: Binding<Bool> {
        Binding(get: { player.shuffleEnabled }, set: { player.shuffleEnabled = $0 })
    }
    private var repeatBinding: Binding<Bool> {
        Binding(get: { player.repeatEnabled }, set: { player.repeatEnabled = $0 })
    }

    // MARK: - Toggle control

    private func toggle(on: Binding<Bool>, normal: String, selected: String) -> some View {
        SpriteView(name: on.wrappedValue ? selected : normal)
            .contentShape(Rectangle())
            .onTapGesture { on.wrappedValue.toggle() }
    }

    // MARK: - File handling

    private func resizeWindow() {
        guard let window else { return }
        let newSize = CGSize(width: currentSize.width * scale,
                             height: currentSize.height * scale)
        let top = window.frame.maxY
        var frame = window.frame
        frame.size = newSize
        frame.origin.y = top - newSize.height // keep the top-left anchored
        window.setFrame(frame, display: true)
    }

    private func openAudioFile() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.audio, .mp3, .mpeg4Audio, .wav, .aiff]
        panel.allowsMultipleSelection = true
        if panel.runModal() == .OK {
            controller.openAndPlay(urls: panel.urls)
        }
    }

    private func openSkinFile() {
        let panel = NSOpenPanel()
        let wszType = UTType(filenameExtension: "wsz") ?? .zip
        panel.allowedContentTypes = [wszType, .zip]
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url {
            skin.loadSkin(at: url)
        }
    }

    private func handleDrop(_ providers: [NSItemProvider]) -> Bool {
        guard let provider = providers.first else { return false }
        _ = provider.loadObject(ofClass: URL.self) { url, _ in
            guard let url else { return }
            Task { @MainActor in
                let ext = url.pathExtension.lowercased()
                if ext == "wsz" || ext == "zip" {
                    skin.loadSkin(at: url)
                } else {
                    controller.openAndPlay(urls: [url])
                }
            }
        }
        return true
    }
}

/// Positions a child at an absolute skin-pixel location within its window.
extension View {
    func placed(_ frame: ElementFrame, scale: CGFloat) -> some View {
        self.offset(x: frame.x * scale, y: frame.y * scale)
    }
}

/// A transparent region that drags its hosting NSWindow when clicked, matching
/// the classic Winamp behaviour where only the title bar moves the window. The
/// drag is routed through the WindowManager so docking/snapping applies.
struct WindowDragHandle: NSViewRepresentable {
    @Environment(WindowManager.self) private var windows

    func makeNSView(context: Context) -> NSView { DragView() }

    func updateNSView(_ nsView: NSView, context: Context) {
        (nsView as? DragView)?.windows = windows
    }

    private final class DragView: NSView {
        weak var windows: WindowManager?

        override func mouseDown(with event: NSEvent) {
            guard let window else { return }
            if let windows {
                windows.startWindowDrag(window, with: event)
            } else {
                window.performDrag(with: event)
            }
        }
    }
}

/// Grabs the hosting NSWindow so SwiftUI can drive AppKit window operations.
struct WindowAccessor: NSViewRepresentable {
    let onResolve: (NSWindow) -> Void

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        DispatchQueue.main.async {
            if let window = view.window { onResolve(window) }
        }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        DispatchQueue.main.async {
            if let window = nsView.window { onResolve(window) }
        }
    }
}
