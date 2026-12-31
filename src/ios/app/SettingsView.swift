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
    @AppStorage("showDetails") private var showDetails = false
    @AppStorage("landscapeLayout") private var landscapeLayout = ScreenLayout.sideBySide.rawValue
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
            Section {
                Picker("Screens in landscape", selection: $landscapeLayout) {
                    ForEach(ScreenLayout.allCases, id: \.rawValue) { Text($0.label).tag($0.rawValue) }
                }
            } header: {
                Text("Screens")
            } footer: {
                Text("In portrait the screens are always above each other.")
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
                if showSpeed {
                    Toggle("Show what limits the speed", isOn: $showDetails)
                }
            } footer: {
                Text("Rooms always run at normal speed.")
            }
            Section("Sound") {
                LabeledContent("Volume") { Slider(value: $volume) }
                Toggle("Microphone", isOn: $microphone)
            }
            Section {
                LabeledContent("Opacity") { Slider(value: $padOpacity, in: 0.2...1) }
                LabeledContent("Size") { Slider(value: $padScale, in: 0.8...1.2) }
                Toggle("Vibration", isOn: $haptics)
            } header: {
                Text("Touch controls")
            } footer: {
                Text("To move the buttons, choose Arrange buttons in the menu of a running game.")
            }
            Section {
                LabeledContent("App by") { Text(verbatim: "낙각 (NakGak)") }
                NavigationLink("Open source licenses") { LicensesView() }
                Link("Source code", destination: URL(string: "https://github.com/NakGak/AzaharPlus")!)
            } header: {
                Text("About")
            } footer: {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Made through vibe coding with Claude.")
                    Text("Based on Azahar and AzaharPlus, licensed under the GPL. Not affiliated with Nintendo.")
                    Text("The Korean system font contains glyphs of Noto Sans KR, licensed under the SIL Open Font License.")
                }
            }
        }
        .navigationTitle("Settings")
        .onDisappear { model.core.applySettings() }
    }
}

private struct LicensesView: View {
    var body: some View {
        List {
            NavigationLink("Libraries and fonts") {
                LicenseText(file: "THIRD-PARTY-LICENSES.md").navigationTitle("Libraries and fonts")
            }
            NavigationLink { LicenseText(file: "LICENSE.txt").navigationTitle(Text(verbatim: "GPL 3")) } label: {
                Text(verbatim: "GNU General Public License 3")
            }
        }
        .navigationTitle("Open source licenses")
    }
}

/// A text view, because Text is too slow for several thousand lines.
private struct LicenseText: UIViewRepresentable {
    let file: String

    func makeUIView(context: Context) -> UITextView {
        let view = UITextView()
        view.isEditable = false
        view.font = .monospacedSystemFont(ofSize: 11, weight: .regular)
        view.textColor = .label
        view.text = Bundle.main.url(forResource: file, withExtension: nil)
            .flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? file
        return view
    }

    func updateUIView(_ view: UITextView, context: Context) {}
}
