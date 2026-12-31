// Copyright Citra Emulator Project / Azahar Emulator Project
// Licensed under GPLv2 or any later version
// Refer to the license.txt file included.

import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var model: AppModel
    @AppStorage("resolution") private var resolution = 1
    @AppStorage("language") private var language = 7
    @AppStorage("region") private var region = -1
    @AppStorage("new3ds") private var new3DS = true
    @AppStorage("asyncShaders") private var asyncShaders = true
    @AppStorage("speed") private var speed = 100
    @AppStorage("showSpeed") private var showSpeed = true
    @AppStorage("volume") private var volume = 1.0
    @AppStorage("microphone") private var microphone = false
    @AppStorage("padOpacity") private var padOpacity = 0.7
    @AppStorage("padScale") private var padScale = 1.0
    @AppStorage("haptics") private var haptics = true

    private let languages: [(Int, String)] = [(0, "日本語"), (1, "English"), (2, "Français"),
                                              (3, "Deutsch"), (4, "Italiano"), (5, "Español"),
                                              (7, "한국어")]

    var body: some View {
        Form {
            Section("System") {
                Picker("Console language", selection: $language) {
                    ForEach(languages, id: \.0) { Text($0.1).tag($0.0) }
                }
                Picker("Region", selection: $region) {
                    Text("Automatic").tag(-1)
                    Text("Japan").tag(0)
                    Text("Americas").tag(1)
                    Text("Europe").tag(2)
                    Text("Korea").tag(5)
                }
                Toggle("New 3DS mode", isOn: $new3DS)
            }
            Section("Graphics") {
                Picker("Resolution", selection: $resolution) {
                    ForEach(1..<5) { Text("\($0)x").tag($0) }
                }
                Toggle("Compile shaders in the background", isOn: $asyncShaders)
            }
            Section {
                Picker("Speed", selection: $speed) {
                    ForEach(GameSpeed.all, id: \.self) { Text(GameSpeed.label($0)).tag($0) }
                }
                Toggle("Show the current speed", isOn: $showSpeed)
            } footer: {
                Text("Rooms always run at normal speed.")
            }
            Section("Sound") {
                LabeledContent("Volume") { Slider(value: $volume) }
                Toggle("Microphone", isOn: $microphone)
            }
            Section("Touch controls") {
                LabeledContent("Opacity") { Slider(value: $padOpacity, in: 0.2...1) }
                LabeledContent("Size") { Slider(value: $padScale, in: 0.8...1.2) }
                Toggle("Vibration", isOn: $haptics)
            }
            Section {
                Link("Source code", destination: URL(string: "https://github.com/NakGak/AzaharPlus")!)
            } header: {
                Text("About")
            } footer: {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Based on Azahar and AzaharPlus, licensed under the GPL. Not affiliated with Nintendo.")
                    Text("The Korean system font contains glyphs of Noto Sans KR, licensed under the SIL Open Font License.")
                }
            }
        }
        .navigationTitle("Settings")
        .onDisappear { model.core.applySettings() }
    }
}
