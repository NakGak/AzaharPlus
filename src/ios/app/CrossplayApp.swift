// Copyright Citra Emulator Project / Azahar Emulator Project
// Licensed under GPLv2 or any later version
// Refer to the license.txt file included.

import SwiftUI

@main
struct CrossplayApp: App {
    @StateObject private var model: AppModel
    @State private var tab: String

    init() {
        // "-screen <name>" opens a screen directly, for the simulator screenshots.
        let screen = UserDefaults.standard.string(forKey: "screen") ?? "library"
        #if PREVIEW
        let model = AppModel(core: PreviewCore(inRoom: screen == "room"))
        #else
        let model = AppModel(core: NativeCore.shared)
        NativeCore.shared.onStopped = { [weak model] error in
            model?.running = nil
            model?.keyboard = nil
            model?.alert = error
        }
        NativeCore.shared.onKeyboard = { [weak model] request in
            model?.keyboard = request
        }
        #endif
        #if PREVIEW
        if screen == "install" {
            model.importing = ImportProgress(name: "Sample update.cia", fraction: 0.42)
        }
        #endif
        #if PREVIEW
        if UserDefaults.standard.string(forKey: "screens") != nil {
            UserDefaults.standard.set(UserDefaults.standard.integer(forKey: "screens"),
                                      forKey: "landscapeLayout")
        }
        #endif
        if ["game", "menu", "edit"].contains(screen) {
            model.running = model.games.first
            model.isEditingPad = screen == "edit"
        }
        _model = StateObject(wrappedValue: model)
        _tab = State(initialValue: ["multiplayer", "room"].contains(screen) ? "multiplayer"
                     : screen == "settings" ? "settings" : "library")
    }

    var body: some Scene {
        WindowGroup {
            TabView(selection: $tab) {
                LibraryView()
                    .tabItem { Label("Games", systemImage: "square.grid.2x2") }.tag("library")
                NavigationStack { MultiplayerView() }
                    .tabItem { Label("Multiplayer", systemImage: "person.2") }.tag("multiplayer")
                    .badge(model.room.connected ? model.room.members.count : 0)
                NavigationStack { SettingsView() }
                    .tabItem { Label("Settings", systemImage: "gearshape") }.tag("settings")
            }
            .fullScreenCover(item: $model.running) { game in
                EmulationView(game: game).environmentObject(model)
            }
            .overlay {
                if let progress = model.importing {
                    ImportOverlay(progress: progress)
                }
            }
            .alert(model.alert == nil ? Text("Done") : Text("Error"),
                   isPresented: Binding(get: { model.alert != nil || model.notice != nil },
                                        set: { if !$0 { model.alert = nil; model.notice = nil } })) {
                Button("OK") {}
            } message: {
                Text(model.alert ?? model.notice ?? "")
            }
            .environmentObject(model)
        }
    }
}
