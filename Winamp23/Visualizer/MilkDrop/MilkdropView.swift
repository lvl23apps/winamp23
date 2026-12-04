//
//  MilkdropView.swift
//  Winamp23
//
//  SwiftUI wrapper hosting the MTKView that the MilkdropRenderer drives.
//

import SwiftUI
import MetalKit

struct MilkdropView: NSViewRepresentable {
    let player: AudioPlayer

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> MTKView {
        let view = MTKView()
        view.colorPixelFormat = .bgra8Unorm
        view.framebufferOnly = false
        view.preferredFramesPerSecond = 60
        view.isPaused = false
        view.enableSetNeedsDisplay = false
        view.clearColor = MTLClearColorMake(0, 0, 0, 1)

        if let renderer = MilkdropRenderer(player: player, pixelFormat: view.colorPixelFormat) {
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
