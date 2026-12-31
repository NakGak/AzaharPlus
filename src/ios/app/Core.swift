// Copyright Citra Emulator Project / Azahar Emulator Project
// Licensed under GPLv2 or any later version
// Refer to the license.txt file included.

import SwiftUI

struct Game: Identifiable, Hashable {
    let id: String
    var title: String
    var detail: String
    var url: URL?
    var titleID: UInt64 = 0
    /// Installed from a CIA file, so it is on the emulated SD card.
    var isInstalled = false
    var updateVersion: String?
    var addOnVersion: String?
    var icon: UIImage?

    /// A folder name for a copy of the save data made now.
    var saveName: String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH-mm-ss"
        let name = title.components(separatedBy: CharacterSet(charactersIn: "/\\:*?\"<>|\n\r"))
            .joined(separator: " ")
        return "\(name) \(formatter.string(from: Date()))"
    }
}

enum GamePart {
    case game, update, addOn
}

struct Performance: Equatable {
    /// In percent of the real console
    var speed: Int
    /// 0 means as fast as possible.
    var limit: Int
    var frameRate: Int
    /// In ms for each frame of the console, which has 16.7 ms at normal speed.
    var processor: Double
    var graphics: Double
    var display: Double
    var lowPowerMode: Bool
}

/// The choices for the game speed in percent. 0 means as fast as possible.
enum GameSpeed {
    static let all = [100, 150, 200, 300, 0]

    static func label(_ speed: Int) -> String {
        speed == 0 ? String(localized: "Max") : "\((Double(speed) / 100).formatted())x"
    }
}

/// A file that is being added to the library.
struct ImportProgress: Equatable {
    var name: String
    /// From 0 to 1, or nil if it is unknown.
    var fraction: Double?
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
    /// Copies a game, or installs a CIA file. Must not be called on the main thread. Returns a
    /// message for the user if there is something to say about it.
    func add(_ url: URL, progress: @escaping (Double?) -> Void) throws -> String?
    /// Keeps the save data.
    func delete(_ part: GamePart, of game: Game) throws
    /// A folder with the save data. The game must not be running.
    func exportSave(of game: Game) throws -> FileWrapper
    /// Replaces the save data with a folder or a single file and keeps a backup. Must not be called
    /// on the main thread. Returns a message for the user.
    func importSave(_ url: URL, for game: Game) throws -> String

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
    func setScreenLayout(_ layout: ScreenLayout)
    /// Returns nil if no game is running.
    func performance() -> Performance?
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
    @Published var running: Game? {
        didSet {
            if running == nil {
                isPaused = false
                isEditingPad = false
            }
        }
    }
    @Published var isPaused = false { didSet { updatePause() } }
    /// The user is moving the touch controls.
    @Published var isEditingPad = false { didSet { updatePause() } }
    /// The app is in the background or covered by the system.
    var isInactive = false { didSet { updatePause() } }
    @Published var room = RoomStatus()
    @Published var alert: String?
    @Published var notice: String?
    @Published var importing: ImportProgress?
    @Published var keyboard: KeyboardRequest?
    @Published var performance: Performance?

    init(core: EmulatorCore) {
        self.core = core
        reload()
        room = core.roomStatus()
        Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        }
    }

    private func updatePause() {
        core.setPaused(isPaused || isEditingPad || isInactive)
    }

    func reload() {
        games = core.games()
    }

    func addFiles(_ result: Result<[URL], Error>) {
        guard importing == nil else { return }
        let urls: [URL]
        do {
            urls = try result.get()
        } catch {
            alert = error.localizedDescription
            return
        }
        guard let first = urls.first else { return }
        importing = ImportProgress(name: first.lastPathComponent)
        // iOS stops the work of an app when the screen turns off.
        UIApplication.shared.isIdleTimerDisabled = true
        Task {
            var notices: [String] = []
            var errors: [String] = []
            for url in urls {
                let name = url.lastPathComponent
                importing = ImportProgress(name: name)
                do {
                    if let notice = try await add(url) {
                        notices.append("\(name)\n\(notice)")
                    }
                } catch {
                    errors.append("\(name)\n\(error.localizedDescription)")
                }
            }
            UIApplication.shared.isIdleTimerDisabled = false
            importing = nil
            reload()
            if errors.isEmpty {
                notice = notices.isEmpty ? nil : notices.joined(separator: "\n\n")
            } else {
                alert = (errors + notices).joined(separator: "\n\n")
            }
        }
    }

    func importSave(_ result: Result<URL, Error>, for game: Game) {
        guard importing == nil else { return }
        do {
            let url = try result.get()
            let core = self.core
            importing = ImportProgress(name: url.lastPathComponent)
            Task {
                do {
                    notice = try await Task.detached(priority: .userInitiated) {
                        let access = url.startAccessingSecurityScopedResource()
                        defer { if access { url.stopAccessingSecurityScopedResource() } }
                        return try core.importSave(url, for: game)
                    }.value
                } catch {
                    alert = error.localizedDescription
                }
                importing = nil
            }
        } catch {
            alert = error.localizedDescription
        }
    }

    private func add(_ url: URL) async throws -> String? {
        let core = self.core
        let name = url.lastPathComponent
        return try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let access = url.startAccessingSecurityScopedResource()
                defer { if access { url.stopAccessingSecurityScopedResource() } }
                continuation.resume(with: Result {
                    try core.add(url) { fraction in
                        DispatchQueue.main.async { [weak self] in
                            if self?.importing?.name == name {
                                self?.importing?.fraction = fraction
                            }
                        }
                    }
                })
            }
        }
    }

    func delete(_ part: GamePart, of game: Game) {
        do {
            try core.delete(part, of: game)
        } catch {
            alert = error.localizedDescription
        }
        reload()
    }

    private func refresh() {
        let current = running == nil ? nil : core.performance()
        if current != performance {
            performance = current
        }
        let status = core.roomStatus()
        if status != room {
            room = status
        }
    }
}
