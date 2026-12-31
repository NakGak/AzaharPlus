// Copyright Citra Emulator Project / Azahar Emulator Project
// Licensed under GPLv2 or any later version
// Refer to the license.txt file included.

import SwiftUI

/// Connects the screens to the emulator.
final class NativeCore: EmulatorCore {
    static let shared = NativeCore()

    /// Called on the main thread when a game ends by itself, with a message if it failed.
    var onStopped: ((String?) -> Void)?
    /// Called on the main thread when the game asks for text.
    var onKeyboard: ((KeyboardRequest) -> Void)?

    private let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    private var gamesDirectory: URL { documents.appendingPathComponent("Games", isDirectory: true) }
    private let extensions: Set<String> = ["3ds", "cci", "cxi", "3dsx", "app", "zcci", "zcxi", "z3dsx"]
    private let roomQueue = DispatchQueue(label: "room")
    private var scale: CGFloat = 1
    private var session = 0

    private init() {
        try? FileManager.default.createDirectory(at: gamesDirectory, withIntermediateDirectories: true)
        let korean = Bundle.main.preferredLocalizations.first?.hasPrefix("ko") ?? false
        AZCore.setUp(directory: documents.appendingPathComponent("Emulator").path, korean: korean)
        AZCore.setKeyboardHandler { [weak self] request in
            self?.onKeyboard?(KeyboardRequest(hint: request.hint, buttons: request.buttons) {
                request.submit($0, button: $1)
            })
        }
        applySettings()
    }

    // Library

    func games() -> [Game] {
        let files = (try? FileManager.default.contentsOfDirectory(
            at: gamesDirectory, includingPropertiesForKeys: nil)) ?? []
        let copied = files
            .filter { extensions.contains($0.pathExtension.lowercased()) }
            .map { game(at: $0, isInstalled: false) }
        let installed = AZCore.installedGames()
            .map { game(at: URL(fileURLWithPath: $0), isInstalled: true) }
        return (copied + installed)
            .sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
    }

    private func game(at url: URL, isInstalled: Bool) -> Game {
        let info = AZCore.gameInfo(path: url.path)
        let parts = [info?.publisher ?? "", isInstalled ? "CIA" : url.pathExtension.uppercased()]
        return Game(id: isInstalled ? url.path : url.lastPathComponent,
                    title: info?.title ?? url.deletingPathExtension().lastPathComponent,
                    detail: parts.filter { !$0.isEmpty }.joined(separator: " · "), url: url,
                    titleID: info?.titleID ?? 0, isInstalled: isInstalled,
                    updateVersion: info?.updateVersion, addOnVersion: info?.addOnVersion,
                    icon: info?.icon.flatMap { icon(from: $0) })
    }

    private func icon(from pixels: Data) -> UIImage? {
        guard pixels.count == 48 * 48 * 4, let provider = CGDataProvider(data: pixels as CFData),
              let image = CGImage(width: 48, height: 48, bitsPerComponent: 8, bitsPerPixel: 32,
                                  bytesPerRow: 48 * 4, space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
                                  provider: provider, decode: nil, shouldInterpolate: true,
                                  intent: .defaultIntent) else { return nil }
        return UIImage(cgImage: image)
    }

    func add(_ url: URL, progress: @escaping (Double?) -> Void) throws -> String? {
        let type = url.pathExtension.lowercased()
        let isCIA = ["cia", "zcia", "bcia"].contains(type)
        guard isCIA || extensions.contains(type) else {
            throw failure(String(localized: "This file type is not supported."))
        }

        // Waits until iCloud Drive has downloaded the file.
        var coordinationError: NSError?
        var result: Result<String?, Error> = .success(nil)
        NSFileCoordinator().coordinate(readingItemAt: url, error: &coordinationError) { file in
            result = Result {
                try checkSpace(for: file)
                return isCIA ? try install(file, progress: progress) : try copy(file)
            }
        }
        if let coordinationError { throw coordinationError }
        return try result.get()
    }

    private func install(_ file: URL, progress: @escaping (Double?) -> Void) throws -> String? {
        let kind = AZCore.kindOfCIA(path: file.path)
        if let message = AZCore.installCIA(path: file.path, progress: { progress($0) }) {
            throw failure(message)
        }
        switch kind {
        case .update:
            return String(localized: "The update is installed. It is used when you start the game.")
        case .addOn:
            return String(localized: "The add-on content is installed.")
        default:
            return String(localized: "Installed.")
        }
    }

    private func copy(_ file: URL) throws -> String? {
        let manager = FileManager.default
        let target = gamesDirectory.appendingPathComponent(file.lastPathComponent)
        if file.standardizedFileURL == target.standardizedFileURL { return nil }
        if manager.fileExists(atPath: target.path) {
            throw failure(String(localized: "A game with this file name was already added."))
        }
        // An incomplete copy must not show up as a game.
        let partial = target.appendingPathExtension("part")
        try? manager.removeItem(at: partial)
        do {
            try manager.copyItem(at: file, to: partial)
            try manager.moveItem(at: partial, to: target)
        } catch {
            try? manager.removeItem(at: partial)
            throw error
        }
        return nil
    }

    private func checkSpace(for file: URL) throws {
        let size = try file.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
        let free = try documents.resourceValues(
            forKeys: [.volumeAvailableCapacityForImportantUsageKey])
            .volumeAvailableCapacityForImportantUsage ?? .max
        if Int64(size) > free {
            throw failure(String(localized: "There is not enough free space."))
        }
    }

    private func failure(_ message: String) -> Error {
        CocoaError(.featureUnsupported, userInfo: [NSLocalizedDescriptionKey: message])
    }

    func delete(_ part: GamePart, of game: Game) throws {
        let message: String?
        switch part {
        case .game:
            guard game.isInstalled else {
                if let url = game.url {
                    try FileManager.default.removeItem(at: url)
                }
                return
            }
            message = AZCore.uninstall(.game, ofGame: game.titleID)
        case .update:
            message = AZCore.uninstall(.update, ofGame: game.titleID)
        case .addOn:
            message = AZCore.uninstall(.addOn, ofGame: game.titleID)
        }
        if let message {
            throw failure(message)
        }
    }

    // Save data

    private func saveDirectory(of game: Game) throws -> URL {
        let directory = URL(fileURLWithPath: AZCore.saveDirectory(ofGame: game.titleID), isDirectory: true)
        // Without the game's own format information the game would erase imported save data.
        guard game.titleID != 0, try !visibleFiles(in: directory).isEmpty else {
            throw failure(String(localized: "This game has no save data yet. Start it once first."))
        }
        return directory
    }

    private func visibleFiles(in directory: URL) throws -> [URL] {
        guard FileManager.default.fileExists(atPath: directory.path) else { return [] }
        return try FileManager.default.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: [.isDirectoryKey, .fileSizeKey],
            options: .skipsHiddenFiles)
    }

    func exportSave(of game: Game) throws -> FileWrapper {
        // Reads everything now, so that the copy doesn't change while the user picks a place.
        try FileWrapper(url: saveDirectory(of: game), options: .immediate)
    }

    func importSave(_ url: URL, for game: Game) throws -> String {
        // Waits until iCloud Drive has downloaded the files.
        var coordinationError: NSError?
        var result: Result<Void, Error> = .success(())
        NSFileCoordinator().coordinate(readingItemAt: url, error: &coordinationError) { source in
            result = Result { try replaceSave(of: game, with: source) }
        }
        if let coordinationError { throw coordinationError }
        try result.get()
        return String(localized: "The save data was replaced. The previous one is in the Files app under NakGak EMU, Save backups.")
    }

    private func replaceSave(of game: Game, with source: URL) throws {
        let manager = FileManager.default
        let current = try saveDirectory(of: game)
        let currentFiles = try visibleFiles(in: current)
        let mismatch = failure(String(localized: "This doesn't look like save data of this game."))

        var files: [(source: URL, name: String)]
        if try source.resourceValues(forKeys: [.isDirectoryKey]).isDirectory == true {
            files = try visibleFiles(in: source).map { ($0, $0.lastPathComponent) }
            let names = Set(currentFiles.map(\.lastPathComponent))
            guard files.contains(where: { names.contains($0.name) }) else { throw mismatch }
        } else {
            // A single file may have been renamed, so it has to have the size of the current one.
            guard currentFiles.count == 1,
                  let size = try currentFiles[0].resourceValues(forKeys: [.fileSizeKey]).fileSize,
                  try source.resourceValues(forKeys: [.fileSizeKey]).fileSize == size else {
                throw mismatch
            }
            files = [(source, currentFiles[0].lastPathComponent)]
        }

        // The current save data is only moved away once the new one is complete.
        let new = current.deletingLastPathComponent().appendingPathComponent("import", isDirectory: true)
        try? manager.removeItem(at: new)
        defer { try? manager.removeItem(at: new) }
        try manager.createDirectory(at: new, withIntermediateDirectories: true)
        for file in files {
            try manager.copyItem(at: file.source, to: new.appendingPathComponent(file.name))
        }

        let backups = documents.appendingPathComponent("Save backups", isDirectory: true)
        try manager.createDirectory(at: backups, withIntermediateDirectories: true)
        let backup = backups.appendingPathComponent(game.saveName, isDirectory: true)
        try manager.moveItem(at: current, to: backup)
        do {
            try manager.moveItem(at: new, to: current)
        } catch {
            try? manager.moveItem(at: backup, to: current)
            throw error
        }
    }

    // Emulation

    func start(_ game: Game, on layer: CAMetalLayer, size: CGSize, scale: CGFloat) -> String? {
        guard let url = game.url else { return nil }
        self.scale = scale
        applySettings()
        session += 1
        let current = session
        AZCore.startGame(path: url.path, layer: layer, width: Int(size.width * scale),
                         height: Int(size.height * scale)) { [weak self] error in
            // Ignores the end of an earlier game, which stop() has already dealt with.
            if let self, self.session == current {
                self.onStopped?(error)
            }
        }
        return nil
    }

    func resize(to size: CGSize, scale: CGFloat) {
        self.scale = scale
        AZCore.resize(width: Int(size.width * scale), height: Int(size.height * scale))
    }

    func setPaused(_ paused: Bool) { AZCore.setPaused(paused) }

    func stop() {
        session += 1
        AZCore.stop()
    }

    func set(_ button: PadButton, pressed: Bool) {
        // The values of Settings::NativeButton.
        let index: Int
        switch button {
        case .a: index = 0
        case .b: index = 1
        case .x: index = 2
        case .y: index = 3
        case .up: index = 4
        case .down: index = 5
        case .left: index = 6
        case .right: index = 7
        case .l: index = 8
        case .r: index = 9
        case .start: index = 10
        case .select: index = 11
        case .zl: index = 14
        case .zr: index = 15
        case .home: index = 16
        }
        AZCore.setButton(index, pressed: pressed)
    }

    func setCirclePad(x: Float, y: Float) { AZCore.setCirclePad(x: x, y: y) }

    func setTouch(_ point: CGPoint?) {
        if let point {
            AZCore.touchAt(x: Int(point.x * scale), y: Int(point.y * scale))
        } else {
            AZCore.releaseTouch()
        }
    }

    func states() -> [StateSlot] {
        let saved = Dictionary(AZCore.states().map { ($0.slot, $0.date) }) { first, _ in first }
        return (1...10).map { StateSlot(id: $0, date: saved[$0]) }
    }

    func saveState(_ slot: Int) -> String? { AZCore.saveState(slot) }
    func loadState(_ slot: Int) -> String? { AZCore.loadState(slot) }
    func swapScreens() { AZCore.swapScreens() }
    func setScreenLayout(_ layout: ScreenLayout) { AZCore.setScreenLayout(layout.rawValue) }

    func performance() -> Performance? {
        let speed = AZCore.currentSpeed()
        guard speed > 0 else { return nil }
        return Performance(speed: Int(speed.rounded()), limit: Int(AZCore.speedLimit()),
                           frameRate: Int(AZCore.currentFrameRate().rounded()),
                           processor: AZCore.processorTime(), graphics: AZCore.graphicsTime(),
                           display: AZCore.displayTime(),
                           lowPowerMode: ProcessInfo.processInfo.isLowPowerModeEnabled)
    }

    func applySettings() {
        let stored = UserDefaults.standard
        let settings = AZSettings()
        settings.resolution = stored.object(forKey: "resolution") as? Int ?? 1
        settings.language = stored.object(forKey: "language") as? Int ?? 7
        settings.region = stored.object(forKey: "region") as? Int ?? -1
        settings.new3DS = stored.object(forKey: "new3ds") as? Bool ?? true
        settings.asyncShaders = stored.object(forKey: "asyncShaders") as? Bool ?? true
        settings.speed = stored.object(forKey: "speed") as? Int ?? 100
        settings.volume = stored.object(forKey: "volume") as? Float ?? 1
        AZCore.applySettings(settings)
    }

    // Multiplayer

    func roomConfig() -> RoomConfig {
        let config = AZCore.roomConfig()
        return RoomConfig(address: config.address, port: config.port, nickname: config.nickname,
                          password: config.password)
    }

    func joinRoom(_ config: RoomConfig) async -> String? {
        let native = convert(config)
        return await onRoomQueue { AZCore.joinRoom(native) }
    }

    func createRoom(_ config: RoomConfig, name: String, maxMembers: Int) async -> String? {
        let native = convert(config)
        return await onRoomQueue { AZCore.createRoom(native, name: name, maxMembers: maxMembers) }
    }

    func leaveRoom() async {
        _ = await onRoomQueue { AZCore.leaveRoom(); return nil }
    }

    func sendChat(_ message: String) { AZCore.sendChat(message) }

    func roomStatus() -> RoomStatus {
        let status = AZCore.roomStatus()
        return RoomStatus(connected: status.connected, hosting: status.hosting, name: status.name,
                          slots: status.slots,
                          members: zip(status.nicknames, status.games).map {
                              RoomMember(nickname: $0, game: $1)
                          },
                          chat: status.chat)
    }

    private func convert(_ config: RoomConfig) -> AZRoomConfig {
        let native = AZRoomConfig()
        native.address = config.address.trimmingCharacters(in: .whitespaces)
        native.port = config.port
        native.nickname = config.nickname.trimmingCharacters(in: .whitespaces)
        native.password = config.password
        return native
    }

    /// Joining blocks for several seconds if the server doesn't answer.
    private func onRoomQueue(_ work: @escaping () -> String?) async -> String? {
        await withCheckedContinuation { continuation in
            roomQueue.async { continuation.resume(returning: work()) }
        }
    }
}
