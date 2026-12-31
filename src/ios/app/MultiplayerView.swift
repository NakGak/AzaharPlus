// Copyright Citra Emulator Project / Azahar Emulator Project
// Licensed under GPLv2 or any later version
// Refer to the license.txt file included.

import SwiftUI

struct MultiplayerView: View {
    @EnvironmentObject private var model: AppModel
    @State private var config = RoomConfig()
    @State private var roomName = "Room"
    @State private var maxMembers = 8
    @State private var busy = false
    @State private var error: String?
    @State private var message = ""
    @State private var loaded = false

    var body: some View {
        Form {
            if model.room.connected {
                connectedSections
            } else {
                joinSections
            }
        }
        .navigationTitle("Multiplayer")
        .onAppear {
            if !loaded {
                config = model.core.roomConfig()
                loaded = true
            }
        }
    }

    @ViewBuilder private var joinSections: some View {
        Section("Server") {
            field("Address", text: $config.address, prompt: "IP or host name").keyboardType(.URL)
            LabeledContent("Port") {
                TextField("24872", value: $config.port, format: .number.grouping(.never))
                    .keyboardType(.numberPad).multilineTextAlignment(.trailing)
            }
            field("Nickname", text: $config.nickname, prompt: "3-20 letters or digits")
            LabeledContent("Password") {
                SecureField("None", text: $config.password).multilineTextAlignment(.trailing)
            }
        }
        Section {
            Button { run { await model.core.joinRoom(config) } } label: {
                HStack {
                    Text("Join room")
                    if busy { Spacer(); ProgressView() }
                }
            }
        } footer: {
            if let error { Text(error).foregroundStyle(.red) }
        }
        Section {
            field("Room name", text: $roomName, prompt: "Room")
            Stepper("Players: \(maxMembers)", value: $maxMembers, in: 2...16)
            Button("Create room") {
                run { await model.core.createRoom(config, name: roomName, maxMembers: maxMembers) }
            }
        } header: {
            Text("Host on this iPhone")
        } footer: {
            Text("The room closes when the app is in the background.")
        }
        .disabled(busy)
    }

    @ViewBuilder private var connectedSections: some View {
        Section("Room") {
            LabeledContent(model.room.name, value: "\(model.room.members.count) / \(model.room.slots)")
        }
        Section("Players") {
            ForEach(model.room.members) { member in
                LabeledContent(member.nickname) {
                    if member.game.isEmpty { Text("Not playing") } else { Text(member.game) }
                }
            }
        }
        Section("Chat") {
            ForEach(Array(model.room.chat.suffix(30).enumerated()), id: \.offset) { _, line in
                Text(line).foregroundStyle(line.hasPrefix("*") ? .secondary : .primary)
            }
            HStack {
                TextField("Message", text: $message).onSubmit(send)
                Button(action: send) { Label("Send", systemImage: "paperplane.fill") }
                    .labelStyle(.iconOnly).disabled(message.isEmpty)
            }
        }
        Section {
            Button("Leave room", role: .destructive) {
                run { await model.core.leaveRoom(); return nil }
            }
        }
    }

    private func field(_ title: LocalizedStringKey, text: Binding<String>,
                       prompt: LocalizedStringKey) -> some View {
        LabeledContent(title) {
            TextField(prompt, text: text)
                .multilineTextAlignment(.trailing)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
        }
    }

    private func send() {
        model.core.sendChat(message)
        message = ""
    }

    private func run(_ action: @escaping () async -> String?) {
        guard !busy else { return }
        busy = true
        error = nil
        Task {
            error = await action()
            busy = false
        }
    }
}
