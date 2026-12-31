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
    @AppStorage("showDetails") private var showDetails = false
    @AppStorage("landscapeLayout") private var landscapeLayout = ScreenLayout.sideBySide.rawValue
    @StateObject private var positions = PadPositions()
    @State private var selected = PadGroup.face
    @State private var pinchStart: CGFloat?
    @State private var enteredText = ""
    @State private var textError: String?

    var body: some View {
        #if PREVIEW
        // The simulator can't be turned from the command line.
        if UserDefaults.standard.bool(forKey: "landscape") {
            GeometryReader { geometry in
                content.frame(width: geometry.size.height, height: geometry.size.width)
                    .rotationEffect(.degrees(90))
                    .frame(width: geometry.size.width, height: geometry.size.height)
            }
            .background(Color.black.ignoresSafeArea())
        } else {
            content
        }
        #else
        content
        #endif
    }

    private var content: some View {
        GeometryReader { geometry in
            let play = PlayGeometry(size: geometry.size,
                                    landscapeLayout: ScreenLayout(rawValue: landscapeLayout) ?? .sideBySide,
                                    isPad: UIDevice.current.userInterfaceIdiom == .pad)
            // The game view must stay the same one when the device is turned. A new one would start
            // the game again.
            ZStack {
                Color.black.ignoresSafeArea()
                surface(play)
                    .frame(width: play.surface.width, height: play.surface.height)
                    .position(x: play.surface.midX, y: play.surface.midY)
                if model.isEditingPad {
                    Color.black.opacity(0.35).contentShape(Rectangle())
                        .gesture(MagnificationGesture()
                            .onChanged { value in
                                let start = pinchStart ?? positions.scale(of: selected, in: play)
                                pinchStart = start
                                positions.set(selected, in: play, scale: start * value)
                            }
                            .onEnded { _ in
                                pinchStart = nil
                                positions.save()
                            })
                }
                TouchControls(core: model.core, geometry: play, positions: positions,
                              isEditing: model.isEditingPad, selected: $selected)
                if model.isEditingPad {
                    PadEditorPanel(geometry: play, positions: positions, selected: selected) {
                        model.isEditingPad = false
                    }
                    .position(x: play.surface.midX, y: play.surface.midY)
                } else {
                    bar.position(play.barCenter)
                }
            }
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
        .onAppear {
            UIApplication.shared.isIdleTimerDisabled = true
            model.isInactive = false
        }
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
        .onChange(of: speed) { _ in model.core.applySettings() }
        .onChange(of: scenePhase) { phase in model.isInactive = phase != .active }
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

    private func surface(_ play: PlayGeometry) -> some View {
        GameSurface(game: game, layout: play.layout).overlay {
            #if PREVIEW
            PreviewScreens(layout: play.layout)
            #endif
        }
    }

    /// These stay in their place, so that they can't get lost.
    private var bar: some View {
        HStack(spacing: 18) {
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
            if showSpeed, let performance = model.performance {
                Text(verbatim: "\(performance.speed)%")
                    .font(.footnote.monospacedDigit())
                    .foregroundStyle(performance.lowPowerMode ? Color.yellow : Color.white.opacity(0.8))
                    .frame(minWidth: 42)
                    .accessibilityLabel("Current speed")
            }
        }
        .font(.title3)
        .frame(height: 36)
        .fixedSize()
        .overlay(alignment: .top) {
            if showSpeed, showDetails, let performance = model.performance {
                PerformanceDetails(performance: performance).fixedSize().offset(y: -26)
            }
        }
    }
}

/// The view the emulator draws into. It also forwards touches on the lower screen.
private struct GameSurface: UIViewRepresentable {
    @EnvironmentObject private var model: AppModel
    let game: Game
    let layout: ScreenLayout

    final class SurfaceView: UIView {
        override class var layerClass: AnyClass { CAMetalLayer.self }
        var core: EmulatorCore?
        var onFirstLayout: (() -> Void)?
        var screenLayout: ScreenLayout? {
            didSet {
                if let screenLayout, screenLayout != oldValue {
                    core?.setScreenLayout(screenLayout)
                }
            }
        }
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
        view.screenLayout = layout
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

    func updateUIView(_ view: SurfaceView, context: Context) { view.screenLayout = layout }
}

struct GameMenuView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    let game: Game
    @State private var confirmingExit = false
    @AppStorage("speed") private var speed = 100
    @AppStorage("showSpeed") private var showSpeed = true
    @AppStorage("landscapeLayout") private var landscapeLayout = ScreenLayout.sideBySide.rawValue

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Button { model.isPaused.toggle() } label: {
                        if model.isPaused {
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
                    Toggle("Show the current speed", isOn: $showSpeed)
                } header: {
                    Text("Speed")
                } footer: {
                    if model.room.connected {
                        Text("Rooms always run at normal speed.")
                    }
                }
                Section {
                    Picker(selection: $landscapeLayout) {
                        ForEach(ScreenLayout.allCases, id: \.rawValue) { Text($0.label).tag($0.rawValue) }
                    } label: {
                        Label("Screens in landscape", systemImage: "rectangle.split.2x1")
                    }
                    Button { dismiss(); model.isEditingPad = true } label: {
                        Label("Arrange buttons", systemImage: "hand.draw")
                    }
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

/// Shows what limits the speed.
private struct PerformanceDetails: View {
    let performance: Performance

    private func time(_ value: Double) -> String { String(format: "%.1f", value) }

    var body: some View {
        VStack(spacing: 0) {
            Text(verbatim: "\(performance.frameRate) FPS · C \(time(performance.processor))"
                + " · G \(time(performance.graphics)) · D \(time(performance.display)) ms")
            if performance.lowPowerMode {
                Text("Low Power Mode is on").foregroundStyle(.yellow)
            }
        }
        .font(.caption2.monospacedDigit())
        .foregroundStyle(.white)
        .padding(.horizontal, 6)
        .background(.black.opacity(0.6), in: RoundedRectangle(cornerRadius: 6))
        .allowsHitTesting(false)
    }
}

#if PREVIEW
/// Stands in for the picture of the game.
private struct PreviewScreens: View {
    let layout: ScreenLayout

    var body: some View {
        GeometryReader { geometry in
            let unit = geometry.size.width / (layout == .stacked ? 400 : layout == .sideBySide ? 720 : 588)
            let small: CGFloat = layout == .largeTop ? 1.7 : 1
            let alignment: Alignment = layout == .stacked ? .bottom : .bottomTrailing
            ZStack {
                screen("Top screen", 0.24, width: 400 * unit, height: 240 * unit)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                screen("Touch screen", 0.17, width: 320 * unit / small, height: 240 * unit / small)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: alignment)
            }
        }
        .foregroundStyle(.white)
        .allowsHitTesting(false)
    }

    private func screen(_ name: LocalizedStringKey, _ white: Double, width: CGFloat,
                        height: CGFloat) -> some View {
        Rectangle().fill(Color(white: white)).overlay(Text(name)).frame(width: width, height: height)
    }
}
#endif
