// Copyright Citra Emulator Project / Azahar Emulator Project
// Licensed under GPLv2 or any later version
// Refer to the license.txt file included.

import SwiftUI

struct EmulationView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.scenePhase) private var scenePhase
    let game: Game
    @State private var showingMenu = UserDefaults.standard.string(forKey: "screen") == "menu"
    @State private var showingRoom = false
    @AppStorage("speed") private var speed = 100
    @AppStorage("showSpeed") private var showSpeed = true
    @State private var enteredText = ""
    @State private var textError: String?

    var body: some View {
        GeometryReader { geometry in
            let portrait = geometry.size.height > geometry.size.width
            ZStack {
                Color.black.ignoresSafeArea()
                if portrait {
                    VStack(spacing: 0) {
                        // Both screens stacked: 400x240 above 320x240.
                        surface.aspectRatio(400 / 480, contentMode: .fit)
                            .frame(maxHeight: geometry.size.height * 0.56)
                        TouchControls(core: model.core, portrait: true)
                    }
                } else {
                    surface.aspectRatio(400 / 480, contentMode: .fit)
                    TouchControls(core: model.core, portrait: false)
                }
            }
            .overlay(alignment: .bottom) { bottomBar }
        }
        .persistentSystemOverlays(.hidden)
        .statusBarHidden()
        // The translucent menu is hard to read over the black background in light mode.
        .preferredColorScheme(.dark)
        .sheet(isPresented: $showingMenu) {
            GameMenuView(game: game).environmentObject(model)
        }
        .sheet(isPresented: $showingRoom) {
            NavigationStack {
                MultiplayerView().toolbar { Button("Done") { showingRoom = false } }
            }
            .environmentObject(model)
        }
        .alert(keyboardTitle, isPresented: Binding(get: { model.keyboard != nil }, set: { _ in })) {
            TextField("Text", text: $enteredText).autocorrectionDisabled()
            let buttons = model.keyboard?.buttons ?? []
            ForEach(buttons.indices, id: \.self) { index in
                Button(buttons[index]) { submitText(button: index, confirms: index == buttons.count - 1) }
            }
        } message: {
            Text(textError ?? "")
        }
        .onAppear { UIApplication.shared.isIdleTimerDisabled = true }
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
        .onChange(of: speed) { _ in model.core.applySettings() }
        .onChange(of: scenePhase) { phase in model.core.setPaused(phase != .active) }
    }

    private var keyboardTitle: String {
        guard let hint = model.keyboard?.hint, !hint.isEmpty else {
            return String(localized: "Enter text")
        }
        return hint
    }

    private func submitText(button: Int, confirms: Bool) {
        guard let request = model.keyboard else { return }
        textError = request.submit(confirms ? enteredText : "", button)
        // The alert closes itself with every button, so it has to be opened again after an error.
        model.keyboard = nil
        if textError == nil {
            enteredText = ""
        } else {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { model.keyboard = request }
        }
    }

    private var surface: some View {
        GameSurface(game: game).overlay {
            #if PREVIEW
            VStack(spacing: 0) {
                Rectangle().fill(Color(white: 0.24)).overlay(Text("Top screen"))
                    .aspectRatio(400 / 240, contentMode: .fit)
                Rectangle().fill(Color(white: 0.17)).overlay(Text("Touch screen"))
                    .aspectRatio(320 / 240, contentMode: .fit)
            }
            .foregroundStyle(.white)
            .allowsHitTesting(false)
            #endif
        }
        .overlay(alignment: .topLeading) {
            if showSpeed, let performance = model.performance {
                PerformanceLabel(performance: performance)
            }
        }
    }

    private var bottomBar: some View {
        HStack(spacing: 20) {
            PadKey(core: model.core, button: .select, label: "SELECT", width: 72, height: 30)
            Button { showingRoom = true } label: {
                Image(systemName: model.room.connected ? "person.2.fill" : "person.2")
                    .foregroundStyle(model.room.connected ? Color.green : Color.white)
            }
            .accessibilityLabel("Multiplayer")
            Button { showingMenu = true } label: {
                Image(systemName: "line.3.horizontal").foregroundStyle(.white)
            }
            .accessibilityLabel("Menu")
            Button {
                let next = (GameSpeed.all.firstIndex(of: speed) ?? 0) + 1
                speed = GameSpeed.all[next % GameSpeed.all.count]
            } label: {
                Text(GameSpeed.label(model.room.connected ? 100 : speed))
                    .font(.footnote.bold())
                    .foregroundStyle(speed == 100 || model.room.connected ? Color.white : Color.orange)
                    .frame(minWidth: 34, minHeight: 30)
            }
            .disabled(model.room.connected)
            .accessibilityLabel("Speed")
            PadKey(core: model.core, button: .start, label: "START", width: 72, height: 30)
        }
        .font(.title3)
        .padding(.bottom, 6)
    }
}

/// The view the emulator draws into. It also forwards touches on the lower screen.
private struct GameSurface: UIViewRepresentable {
    @EnvironmentObject private var model: AppModel
    let game: Game

    final class SurfaceView: UIView {
        override class var layerClass: AnyClass { CAMetalLayer.self }
        var core: EmulatorCore?
        var onFirstLayout: (() -> Void)?
        private var trackedTouch: UITouch?

        override func layoutSubviews() {
            super.layoutSubviews()
            guard bounds.width > 0, bounds.height > 0 else { return }
            let scale = window?.screen.scale ?? UIScreen.main.scale
            layer.contentsScale = scale
            if let start = onFirstLayout {
                onFirstLayout = nil
                start()
            } else {
                core?.resize(to: bounds.size, scale: scale)
            }
        }

        override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
            if trackedTouch == nil, let touch = touches.first {
                trackedTouch = touch
                core?.setTouch(touch.location(in: self))
            }
        }

        override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
            if let touch = trackedTouch, touches.contains(touch) {
                core?.setTouch(touch.location(in: self))
            }
        }

        override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
            if let touch = trackedTouch, touches.contains(touch) {
                trackedTouch = nil
                core?.setTouch(nil)
            }
        }

        override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
            touchesEnded(touches, with: event)
        }
    }

    func makeUIView(context: Context) -> SurfaceView {
        let view = SurfaceView()
        view.core = model.core
        view.onFirstLayout = { [weak view, model, game] in
            guard let view, let layer = view.layer as? CAMetalLayer else { return }
            if let error = model.core.start(game, on: layer, size: view.bounds.size,
                                            scale: layer.contentsScale) {
                DispatchQueue.main.async {
                    model.running = nil
                    model.alert = error
                }
            }
        }
        return view
    }

    func updateUIView(_ view: SurfaceView, context: Context) {}
}

struct GameMenuView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    let game: Game
    @State private var paused = false
    @State private var confirmingExit = false
    @AppStorage("speed") private var speed = 100

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Button { paused.toggle(); model.core.setPaused(paused) } label: {
                        if paused {
                            Label("Resume", systemImage: "play")
                        } else {
                            Label("Pause", systemImage: "pause")
                        }
                    }
                    NavigationLink { StatesView() } label: {
                        Label("Save states", systemImage: "square.and.arrow.down.on.square")
                    }
                    NavigationLink { MultiplayerView() } label: {
                        Label("Multiplayer", systemImage: "person.2")
                            .badge(model.room.connected ? model.room.members.count : 0)
                    }
                }
                Section {
                    Picker("Speed", selection: $speed) {
                        ForEach(GameSpeed.all, id: \.self) { Text(GameSpeed.label($0)).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .disabled(model.room.connected)
                } header: {
                    Text("Speed")
                } footer: {
                    if model.room.connected {
                        Text("Rooms always run at normal speed.")
                    }
                }
                Section {
                    Button { model.core.swapScreens(); dismiss() } label: {
                        Label("Swap screens", systemImage: "arrow.up.arrow.down")
                    }
                    NavigationLink { SettingsView() } label: {
                        Label("Settings", systemImage: "gearshape")
                    }
                }
                Section {
                    Button("Close game", role: .destructive) { confirmingExit = true }
                }
            }
            .navigationTitle(game.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Done") { dismiss() } }
            .confirmationDialog("Unsaved progress will be lost.", isPresented: $confirmingExit,
                                titleVisibility: .visible) {
                Button("Close game", role: .destructive) {
                    model.core.stop()
                    dismiss()
                    model.running = nil
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

private struct StatesView: View {
    @EnvironmentObject private var model: AppModel
    @State private var slots: [StateSlot] = []

    var body: some View {
        List {
            Section {
                ForEach(slots) { slot in
                    HStack {
                        VStack(alignment: .leading) {
                            Text("Slot \(slot.id)")
                            if let date = slot.date {
                                Text(date, format: .dateTime).font(.caption).foregroundStyle(.secondary)
                            } else {
                                Text("Empty").font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        Spacer()
                        Button("Save") { finish(model.core.saveState(slot.id)) }
                        Button("Load") { finish(model.core.loadState(slot.id)) }
                            .disabled(slot.date == nil || model.room.connected)
                    }
                    .buttonStyle(.bordered)
                }
            } footer: {
                if model.room.connected {
                    Text("States can't be loaded while you are in a room.")
                }
            }
        }
        .navigationTitle("Save states")
        .onAppear { slots = model.core.states() }
    }

    private func finish(_ error: String?) {
        model.alert = error
        slots = model.core.states()
    }
}

/// Shows the speed and what limits it.
private struct PerformanceLabel: View {
    let performance: Performance

    private var limit: String {
        performance.limit == 0 ? String(localized: "Max") : "\(performance.limit)%"
    }

    private func time(_ value: Double) -> String { String(format: "%.1f", value) }

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(verbatim: "\(performance.speed)% / \(limit) · \(performance.frameRate) FPS")
            Text(verbatim: "C \(time(performance.processor)) · G \(time(performance.graphics))"
                + " · D \(time(performance.display)) ms")
            if performance.lowPowerMode {
                Text("Low Power Mode is on").foregroundStyle(.yellow)
            }
        }
        .font(.caption2.monospacedDigit())
        .foregroundStyle(.white)
        .padding(.horizontal, 6)
        .padding(.vertical, 2)
        .background(.black.opacity(0.6), in: RoundedRectangle(cornerRadius: 6))
        .padding(4)
        .allowsHitTesting(false)
    }
}
