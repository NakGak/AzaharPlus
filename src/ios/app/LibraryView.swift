// Copyright Citra Emulator Project / Azahar Emulator Project
// Licensed under GPLv2 or any later version
// Refer to the license.txt file included.

import SwiftUI
import UniformTypeIdentifiers

struct LibraryView: View {
    @EnvironmentObject private var model: AppModel
    @State private var search = ""
    @State private var importing = false
    @State private var deleting: Deletion?

    private struct Deletion {
        var game: Game
        var part: GamePart
    }

    @State private var exportedSave: SaveDocument?
    @State private var exportName = ""
    @State private var exporting = false
    @State private var importingSave = false
    @State private var saveGame: Game?

    @ViewBuilder private func actions(for game: Game) -> some View {
        Button { model.running = game } label: { Label("Play", systemImage: "play") }
        Section("Save data") {
            Button { exportSave(of: game) } label: {
                Label("Export save data", systemImage: "square.and.arrow.up")
            }
            Button {
                saveGame = game
                importingSave = true
            } label: {
                Label("Import save data", systemImage: "square.and.arrow.down")
            }
        }
        if game.updateVersion != nil {
            Button(role: .destructive) { deleting = .init(game: game, part: .update) } label: {
                Label("Delete update", systemImage: "trash")
            }
        }
        if game.addOnVersion != nil {
            Button(role: .destructive) { deleting = .init(game: game, part: .addOn) } label: {
                Label("Delete add-on content", systemImage: "trash")
            }
        }
        Button(role: .destructive) { deleting = .init(game: game, part: .game) } label: {
            Label("Delete", systemImage: "trash")
        }
    }

    private func exportSave(of game: Game) {
        do {
            exportedSave = SaveDocument(folder: try model.core.exportSave(of: game))
            exportName = game.saveName
            exporting = true
        } catch {
            model.alert = error.localizedDescription
        }
    }

    private var visibleGames: [Game] {
        search.isEmpty ? model.games
            : model.games.filter { $0.title.localizedCaseInsensitiveContains(search) }
    }

    var body: some View {
        NavigationStack {
            List(visibleGames) { game in
                HStack(spacing: 10) {
                    Button { model.running = game } label: {
                        GameRow(game: game).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    Menu { actions(for: game) } label: {
                        Image(systemName: "ellipsis.circle").font(.title3).frame(width: 36, height: 44)
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel("Menu")
                }
                .contextMenu { actions(for: game) }
            }
            .overlay {
                if model.games.isEmpty {
                    VStack(spacing: 12) {
                        Image(systemName: "gamecontroller").font(.largeTitle)
                        Text("Add a game you dumped yourself, or homebrew.")
                            .multilineTextAlignment(.center)
                        Text("CIA files are installed, including updates and add-on content.")
                            .font(.caption)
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
                          allowsMultipleSelection: true) { model.addFiles($0) }
            .confirmationDialog("Delete this? The save data is kept.",
                                isPresented: Binding(get: { deleting != nil },
                                                     set: { if !$0 { deleting = nil } }),
                                titleVisibility: .visible, presenting: deleting) { item in
                Button("Delete", role: .destructive) { model.delete(item.part, of: item.game) }
            }
        }
        // A view can only have one of these, so they are attached to different ones.
        .background {
            Color.clear.fileExporter(isPresented: $exporting, document: exportedSave,
                                     contentType: .folder, defaultFilename: exportName) { result in
                if case .failure(let error) = result {
                    model.alert = error.localizedDescription
                }
                exportedSave = nil
            }
        }
        .background {
            Color.clear.fileImporter(isPresented: $importingSave,
                                     allowedContentTypes: [.folder, .data]) { result in
                if let saveGame {
                    model.importSave(result, for: saveGame)
                }
            }
        }
    }
}

/// A copy of the save data of a game.
private struct SaveDocument: FileDocument {
    static let readableContentTypes: [UTType] = [.folder]
    let folder: FileWrapper

    init(folder: FileWrapper) { self.folder = folder }
    init(configuration: ReadConfiguration) throws { folder = configuration.file }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { folder }
}

/// Covers the app while files are added, because the emulator can't be used at the same time.
struct ImportOverlay: View {
    let progress: ImportProgress

    var body: some View {
        ZStack {
            Color.black.opacity(0.45).ignoresSafeArea()
            VStack(spacing: 14) {
                Text("Adding").font(.headline)
                Text(progress.name).font(.footnote).foregroundStyle(.secondary)
                    .lineLimit(2).multilineTextAlignment(.center)
                if let fraction = progress.fraction {
                    ProgressView(value: fraction)
                    Text(fraction, format: .percent.precision(.fractionLength(0)))
                        .font(.footnote.monospacedDigit())
                } else {
                    ProgressView()
                }
                Text("Keep the app open until this is done.")
                    .font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center)
            }
            .padding(22)
            .frame(maxWidth: 300)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18))
        }
    }
}

private struct GameRow: View {
    let game: Game

    private var extras: String {
        var parts: [String] = []
        if let version = game.updateVersion {
            parts.append(String(localized: "Update \(version)"))
        }
        if game.addOnVersion != nil {
            parts.append(String(localized: "Add-on content"))
        }
        return parts.joined(separator: " · ")
    }

    var body: some View {
        HStack(spacing: 14) {
            if let icon = game.icon {
                Image(uiImage: icon).resizable().frame(width: 48, height: 48)
                    .clipShape(RoundedRectangle(cornerRadius: 10))
            } else {
                Image(systemName: "gamecontroller.fill")
                    .foregroundStyle(.tint)
                    .frame(width: 48, height: 48)
                    .background(Color.accentColor.opacity(0.14), in: RoundedRectangle(cornerRadius: 10))
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(game.title).foregroundColor(Color(uiColor: .label))
                Text(game.detail).font(.caption).foregroundColor(Color(uiColor: .secondaryLabel))
                if !extras.isEmpty {
                    Text(extras).font(.caption).foregroundStyle(.tint)
                }
            }
            Spacer()
        }
    }
}
