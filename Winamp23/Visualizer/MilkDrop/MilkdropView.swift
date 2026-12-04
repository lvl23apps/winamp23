//
//  MilkdropView.swift
//  Winamp23
//
//  SwiftUI wrapper hosting the MTKView that the MilkdropRenderer drives. The
//  view is a first responder so arrow keys / space navigate presets.
//

import SwiftUI
import MetalKit

struct MilkdropView: NSViewRepresentable {
    let player: AudioPlayer
    let controller: MilkdropController

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> MTKView {
        let view = KeyMTKView()
        view.controller = controller
        view.colorPixelFormat = .bgra8Unorm
        view.framebufferOnly = false
        view.preferredFramesPerSecond = 60
        view.isPaused = false
        view.enableSetNeedsDisplay = false
        view.clearColor = MTLClearColorMake(0, 0, 0, 1)

        if let renderer = MilkdropRenderer(player: player, controller: controller,
                                           pixelFormat: view.colorPixelFormat) {
            view.device = renderer.metalDevice
            view.delegate = renderer
            context.coordinator.renderer = renderer
        }
        return view
    }

    func updateNSView(_ nsView: MTKView, context: Context) {}

    final class Coordinator {
        var renderer: MilkdropRenderer?
    }
}

/// MTKView that forwards preset-navigation keys to the controller.
private final class KeyMTKView: MTKView {
    weak var controller: MilkdropController?

    override var acceptsFirstResponder: Bool { true }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        window?.makeFirstResponder(self)
    }

    override func keyDown(with event: NSEvent) {
        guard let controller else { super.keyDown(with: event); return }
        switch event.keyCode {
        case 123: controller.previous() // left arrow
        case 124: controller.next()     // right arrow
        case 49:  controller.random()   // space
        default:  super.keyDown(with: event)
        }
    }
}
