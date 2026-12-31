// Copyright Citra Emulator Project / Azahar Emulator Project
// Licensed under GPLv2 or any later version
// Refer to the license.txt file included.

import SwiftUI

struct Game: Identifiable, Hashable {
    let id: String
    var title: String
    var detail: String
    var url: URL?
}

enum PadButton: Int, CaseIterable {
    case a, b, x, y, up, down, left, right, l, r, zl, zr, start, select, home
}

struct RoomConfig: Equatable {
    var address = ""
    var port = 24872
    var nickname = ""
    var password = ""
}

struct RoomMember: Identifiable, Equatable {
    var id: String { nickname }
    var nickname: String
    var game: String
}

struct RoomStatus: Equatable {
    var connected = false
    var hosting = false
    var name = ""
    var slots = 0
    var members: [RoomMember] = []
    var chat: [String] = []
}

struct StateSlot: Identifiable {
    let id: Int
    var date: Date?
}

/// The game waits until `submit` accepts the text. It gets the text and the index of the button and
/// returns a message if the text isn't allowed. The last button confirms, the others cancel.
struct KeyboardRequest {
    var hint: String
    var buttons: [String]
    var submit: (String, Int) -> String?
}

/// Everything the screens need from the emulator. The app uses the native core; the preview build
/// uses `PreviewCore`, so that the screens can be checked without building the emulator.
protocol EmulatorCore: AnyObject {
    func games() -> [Game]
    func importGame(from url: URL) throws
    func delete(_ game: Game) throws

    func start(_ game: Game, on layer: CAMetalLayer, size: CGSize, scale: CGFloat) -> String?
    func resize(to size: CGSize, scale: CGFloat)
    func setPaused(_ paused: Bool)
    func stop()

    func set(_ button: PadButton, pressed: Bool)
    func setCirclePad(x: Float, y: Float)
    /// A position in the game view in points, or nil when the finger is lifted.
    func setTouch(_ point: CGPoint?)

    func states() -> [StateSlot]
    func saveState(_ slot: Int) -> String?
    func loadState(_ slot: Int) -> String?
    func swapScreens()
    func applySettings()

    func roomConfig() -> RoomConfig
    /// These return a message for the user if they fail.
    func joinRoom(_ config: RoomConfig) async -> String?
    func createRoom(_ config: RoomConfig, name: String, maxMembers: Int) async -> String?
    func leaveRoom() async
    func sendChat(_ message: String)
    func roomStatus() -> RoomStatus
}

@MainActor
final class AppModel: ObservableObject {
    let core: EmulatorCore
    @Published var games: [Game] = []
    @Published var running: Game?
    @Published var room = RoomStatus()
    @Published var alert: String?
    @Published var keyboard: KeyboardRequest?

    init(core: EmulatorCore) {
        self.core = core
        reload()
        room = core.roomStatus()
        Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refreshRoom() }
        }
    }

    func reload() {
        games = core.games()
    }

    func importGames(_ result: Result<[URL], Error>) {
        do {
            for url in try result.get() {
                let access = url.startAccessingSecurityScopedResource()
                defer { if access { url.stopAccessingSecurityScopedResource() } }
                try core.importGame(from: url)
            }
        } catch {
            alert = error.localizedDescription
        }
        reload()
    }

    func delete(_ game: Game) {
        do {
            try core.delete(game)
        } catch {
            alert = error.localizedDescription
        }
        reload()
    }

    private func refreshRoom() {
        let status = core.roomStatus()
        if status != room {
            room = status
        }
    }
}
