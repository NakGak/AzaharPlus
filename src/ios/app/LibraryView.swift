// Copyright Citra Emulator Project / Azahar Emulator Project
// Licensed under GPLv2 or any later version
// Refer to the license.txt file included.

import SwiftUI
import UniformTypeIdentifiers

struct LibraryView: View {
    @EnvironmentObject private var model: AppModel
    @State private var search = ""
    @State private var importing = false
    @State private var deleting: Game?

    private var visibleGames: [Game] {
        search.isEmpty ? model.games
            : model.games.filter { $0.title.localizedCaseInsensitiveContains(search) }
    }

    var body: some View {
        NavigationStack {
            List(visibleGames) { game in
                Button { model.running = game } label: { GameRow(game: game) }
                    .contextMenu {
                        Button { model.running = game } label: { Label("Play", systemImage: "play") }
                        Button(role: .destructive) { deleting = game } label: {
                            Label("Delete", systemImage: "trash")
                        }
                    }
            }
            .overlay {
                if model.games.isEmpty {
                    VStack(spacing: 12) {
                        Image(systemName: "gamecontroller").font(.largeTitle)
                        Text("Add a game you dumped yourself, or homebrew.")
                            .multilineTextAlignment(.center)
                        Button("Add game") { importing = true }.buttonStyle(.borderedProminent)
                    }
                    .foregroundStyle(.secondary)
                    .padding()
                }
            }
            .searchable(text: $search, prompt: "Search games")
            .navigationTitle("Games")
            .toolbar {
                Button { importing = true } label: { Label("Add game", systemImage: "plus") }
            }
            .fileImporter(isPresented: $importing, allowedContentTypes: [.data],
                          allowsMultipleSelection: true) { model.importGames($0) }
            .confirmationDialog("Delete this game? Its save data is kept.",
                                isPresented: Binding(get: { deleting != nil },
                                                     set: { if !$0 { deleting = nil } }),
                                titleVisibility: .visible, presenting: deleting) { game in
                Button("Delete", role: .destructive) { model.delete(game) }
            }
        }
    }
}

private struct GameRow: View {
    let game: Game

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: "gamecontroller.fill")
                .foregroundStyle(.tint)
                .frame(width: 48, height: 48)
                .background(Color.accentColor.opacity(0.14), in: RoundedRectangle(cornerRadius: 10))
            VStack(alignment: .leading, spacing: 3) {
                Text(game.title).foregroundColor(Color(uiColor: .label))
                Text(game.detail).font(.caption).foregroundColor(Color(uiColor: .secondaryLabel))
            }
            Spacer()
            Image(systemName: "play.circle").foregroundStyle(.tint).font(.title3)
        }
    }
}
