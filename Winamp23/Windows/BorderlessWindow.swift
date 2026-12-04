//
//  BorderlessWindow.swift
//  Winamp23
//
//  A chromeless, transparent NSWindow that can still become key/main so its
//  controls receive input. Winamp windows have no system titlebar.
//

import AppKit

final class BorderlessWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}
