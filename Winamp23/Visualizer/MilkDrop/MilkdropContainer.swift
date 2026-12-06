//
//  MilkdropContainer.swift
//  Winamp23
//
//  Hosts the MilkDrop Metal view with an overlaid control bar (preset browser,
//  auto-advance, prev/next/random) and a transient HUD showing the current
//  preset name. The control bar auto-hides and reappears on mouse movement.
//

import SwiftUI

struct MilkdropContainer: View {
    let player: AudioPlayer
    @Bindable var controller: MilkdropController

    @State private var showBrowser = false
    @State private var showControls = true
    @State private var hideTask: Task<Void, Never>?

    var body: some View {
        MilkdropView(player: player, controller: controller)
            .ignoresSafeArea()
            .overlay(alignment: .top) { if showControls { controlBar } }
            .overlay(alignment: .bottom) { if showControls { hud } }
            .onContinuousHover { phase in
                if case .active = phase { revealControls() }
            }
            .sheet(isPresented: $showBrowser) {
                PresetBrowser(controller: controller)
            }
            .onAppear { revealControls() }
    }

    private var controlBar: some View {
        HStack(spacing: 14) {
            Button { showBrowser = true } label: { Label("Presets", systemImage: "list.bullet") }
            Button { controller.previous() } label: { Image(systemName: "backward.fill") }
            Button { controller.random() } label: { Image(systemName: "shuffle") }
            Button { controller.next() } label: { Image(systemName: "forward.fill") }
            Toggle(isOn: $controller.autoAdvance) { Text("Auto") }
                .toggleStyle(.switch)
            ColorPicker("Color", selection: $controller.tint, supportsOpacity: false)
                .labelStyle(.titleAndIcon)
                .fixedSize()
            Spacer()
            Button { controller.loadFromDisk() } label: { Label("Load…", systemImage: "folder") }
        }
        .labelStyle(.titleAndIcon)
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(.ultraThinMaterial)
    }

    private var hud: some View {
        Text(controller.currentName)
            .font(.system(size: 13, weight: .semibold, design: .rounded))
            .foregroundStyle(.white)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(.black.opacity(0.4), in: Capsule())
            .padding(.bottom, 16)
    }

    /// Shows the controls, then hides them after a few idle seconds.
    private func revealControls() {
        showControls = true
        hideTask?.cancel()
        hideTask = Task {
            try? await Task.sleep(for: .seconds(3))
            if !Task.isCancelled, !showBrowser { showControls = false }
        }
    }
}

/// A searchable list of presets; tapping one selects it (with the usual blend).
struct PresetBrowser: View {
    @Bindable var controller: MilkdropController
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""

    private var matches: [(index: Int, name: String)] {
        controller.library.presets.enumerated()
            .map { ($0.offset, $0.element.name) }
            .filter { query.isEmpty || $0.1.localizedCaseInsensitiveContains(query) }
    }

    var body: some View {
        NavigationStack {
            List(matches, id: \.index) { item in
                Button {
                    controller.select(item.index)
                } label: {
                    HStack {
                        Text(item.name)
                        Spacer()
                        if item.index == controller.index {
                            Image(systemName: "checkmark").foregroundStyle(.tint)
                        }
                    }
                }
                .buttonStyle(.plain)
            }
            .searchable(text: $query)
            .navigationTitle("MilkDrop Presets")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .frame(minWidth: 340, minHeight: 440)
    }
}
