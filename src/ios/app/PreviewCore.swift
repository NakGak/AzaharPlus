// Copyright Citra Emulator Project / Azahar Emulator Project
// Licensed under GPLv2 or any later version
// Refer to the license.txt file included.

import SwiftUI

/// Sample data for checking the screens in the simulator.
final class PreviewCore: EmulatorCore {
    private var room = RoomStatus()

    init(inRoom: Bool) {
        if inRoom {
            fillRoom(name: "Trade room", nickname: "iPhone1")
        }
    }

    func games() -> [Game] {
        [Game(id: "1", title: "Sample Adventure", detail: "Homebrew · CCI", url: nil,
              updateVersion: "v7168", addOnVersion: "v0"),
         Game(id: "2", title: "Local Wireless Demo", detail: "Homebrew · 3DSX", url: nil),
         Game(id: "3", title: "Puzzle Sample", detail: "Homebrew · CIA", url: nil, isInstalled: true)]
    }
    func add(_ url: URL, progress: @escaping (Double?) -> Void) throws -> String? { nil }
    func delete(_ part: GamePart, of game: Game) throws {}
    func exportSave(of game: Game) throws -> FileWrapper { FileWrapper(directoryWithFileWrappers: [:]) }
    func importSave(_ url: URL, for game: Game) throws -> String { "" }
    func start(_ game: Game, on layer: CAMetalLayer, size: CGSize, scale: CGFloat) -> String? { nil }
    func resize(to size: CGSize, scale: CGFloat) {}
    func setPaused(_ paused: Bool) {}
    func stop() {}
    func set(_ button: PadButton, pressed: Bool) {}
    func setCirclePad(x: Float, y: Float) {}
    func setTouch(_ point: CGPoint?) {}
    func states() -> [StateSlot] {
        (1...5).map { StateSlot(id: $0, date: $0 < 3 ? Date(timeIntervalSince1970: 1_798_000_000) : nil) }
    }
    func saveState(_ slot: Int) -> String? { nil }
    func loadState(_ slot: Int) -> String? { nil }
    func swapScreens() {}
    func setScreenLayout(_ layout: ScreenLayout) {}
    func performance() -> Performance? {
        Performance(speed: 187, limit: 200, frameRate: 56, processor: 6.2, graphics: 1.4,
                    display: 0.8, lowPowerMode: true)
    }
    func applySettings() {}
    func roomConfig() -> RoomConfig { RoomConfig(address: "192.168.0.10", nickname: "iPhone1") }
    func joinRoom(_ config: RoomConfig) async -> String? {
        fillRoom(name: "Trade room", nickname: config.nickname)
        return nil
    }
    func createRoom(_ config: RoomConfig, name: String, maxMembers: Int) async -> String? {
        fillRoom(name: name, nickname: config.nickname)
        return nil
    }
    func leaveRoom() async { room = RoomStatus() }
    func sendChat(_ message: String) { room.chat.append("iPhone1: \(message)") }
    func roomStatus() -> RoomStatus { room }

    private func fillRoom(name: String, nickname: String) {
        room = RoomStatus(connected: true, hosting: false, name: name, slots: 8,
                          members: [RoomMember(nickname: nickname, game: "Local Wireless Demo"),
                                    RoomMember(nickname: "Windows-PC", game: "Local Wireless Demo"),
                                    RoomMember(nickname: "Galaxy", game: "")],
                          chat: ["* Galaxy joined", "Windows-PC: ready?", "\(nickname): yes"])
    }
}
