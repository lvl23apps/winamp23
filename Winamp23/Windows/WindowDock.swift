//
//  WindowDock.swift
//  Winamp23
//
//  Winamp-style window magnetism. Acts as the NSWindowDelegate for the main,
//  equalizer, and playlist windows. Docked secondaries are made AppKit child
//  windows of the main window, so the window server moves them in lockstep with
//  the parent (no per-frame "chase"). Dragging a secondary snaps its edges to
//  the others and re-evaluates whether it's docked.
//

import AppKit

@MainActor
final class WindowDock: NSObject, NSWindowDelegate {
    /// Distance (pts) within which edges snap together while dragging.
    private let threshold: CGFloat = 15
    /// Slack (pts) for treating two already-snapped edges as "touching".
    private let tolerance: CGFloat = 2

    private weak var main: NSWindow?
    private var secondaries: [NSWindow] = []
    /// The window the user is actively dragging (nil otherwise).
    private weak var activeDrag: NSWindow?

    func setMain(_ window: NSWindow) {
        main = window
        window.delegate = self
    }

    func addSecondary(_ window: NSWindow) {
        if !secondaries.contains(window) { secondaries.append(window) }
        window.delegate = self
    }

    func removeSecondary(_ window: NSWindow) {
        if let main, main.childWindows?.contains(window) == true {
            main.removeChildWindow(window)
        }
        secondaries.removeAll { $0 == window }
    }

    /// Drives a window drag with edge-snapping. Because docked secondaries are
    /// child windows, dragging the main carries them along server-side with no
    /// repositioning here, so they never lag behind.
    func drag(_ window: NSWindow, with event: NSEvent) {
        activeDrag = window
        // Free a dragged secondary from its parent so it moves independently.
        if window != main, let main, main.childWindows?.contains(window) == true {
            main.removeChildWindow(window)
        }
        window.performDrag(with: event) // blocks until the mouse is released
        activeDrag = nil
        updateChildRelationships()
    }

    /// Re-establishes parent/child links: every secondary docked to the main's
    /// cluster becomes its child (and thus follows it); detached ones are freed.
    func updateChildRelationships() {
        guard let main else { return }
        let cluster = clusterMembers()
        for secondary in secondaries {
            let isChild = main.childWindows?.contains(secondary) ?? false
            let shouldBeChild = cluster.contains(ObjectIdentifier(secondary))
            if shouldBeChild && !isChild {
                main.addChildWindow(secondary, ordered: .above)
            } else if !shouldBeChild && isChild {
                main.removeChildWindow(secondary)
            }
        }
    }

    // MARK: - NSWindowDelegate

    func windowDidMove(_ notification: Notification) {
        // Only react to the window the user is dragging; child windows moved by
        // the server (following the parent) must be ignored.
        guard let window = notification.object as? NSWindow, window == activeDrag else { return }
        if window != main { snap(window) }
    }

    // MARK: - Snapping

    private func snap(_ window: NSWindow) {
        let others = ([main].compactMap { $0 } + secondaries).filter { $0 != window }
        let wf = window.frame
        var x = wf.minX
        var y = wf.minY

        for other in others {
            let of = other.frame
            // Dock side-by-side (requires vertical overlap within threshold).
            if overlap(wf.minY, wf.maxY, of.minY, of.maxY, pad: threshold) {
                if abs(wf.minX - of.maxX) <= threshold { x = of.maxX }
                else if abs(wf.maxX - of.minX) <= threshold { x = of.minX - wf.width }
            }
            // Dock stacked (requires horizontal overlap within threshold).
            if overlap(wf.minX, wf.maxX, of.minX, of.maxX, pad: threshold) {
                if abs(wf.minY - of.maxY) <= threshold { y = of.maxY }
                else if abs(wf.maxY - of.minY) <= threshold { y = of.minY - wf.height }
            }
            // Align flush edges so stacked/side windows line up.
            if abs(wf.minX - of.minX) <= threshold { x = of.minX }
            if abs(wf.maxX - of.maxX) <= threshold { x = of.maxX - wf.width }
            if abs(wf.minY - of.minY) <= threshold { y = of.minY }
            if abs(wf.maxY - of.maxY) <= threshold { y = of.maxY - wf.height }
        }

        if x != wf.minX || y != wf.minY {
            window.setFrameOrigin(NSPoint(x: x, y: y))
        }
    }

    // MARK: - Geometry

    /// Secondaries transitively docked to the main window (breadth-first).
    private func clusterMembers() -> Set<ObjectIdentifier> {
        guard let main else { return [] }
        var frames: [NSRect] = [main.frame]
        var result: Set<ObjectIdentifier> = []
        var remaining = secondaries
        var changed = true
        while changed {
            changed = false
            for window in remaining where frames.contains(where: { docked($0, window.frame) }) {
                result.insert(ObjectIdentifier(window))
                frames.append(window.frame)
                remaining.removeAll { $0 == window }
                changed = true
            }
        }
        return result
    }

    /// True when two frames share a touching edge with overlap on the other axis.
    private func docked(_ a: NSRect, _ b: NSRect) -> Bool {
        let verticallyTouching = (abs(a.maxY - b.minY) <= tolerance || abs(a.minY - b.maxY) <= tolerance)
            && overlap(a.minX, a.maxX, b.minX, b.maxX, pad: -tolerance)
        let horizontallyTouching = (abs(a.maxX - b.minX) <= tolerance || abs(a.minX - b.maxX) <= tolerance)
            && overlap(a.minY, a.maxY, b.minY, b.maxY, pad: -tolerance)
        return verticallyTouching || horizontallyTouching
    }

    private func overlap(_ a0: CGFloat, _ a1: CGFloat, _ b0: CGFloat, _ b1: CGFloat, pad: CGFloat) -> Bool {
        a0 < b1 + pad && b0 < a1 + pad
    }
}
