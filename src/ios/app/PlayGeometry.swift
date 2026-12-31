// Copyright Citra Emulator Project / Azahar Emulator Project
// Licensed under GPLv2 or any later version
// Refer to the license.txt file included.

import SwiftUI

/// How the two screens are arranged. The values are those of `AZCore.setScreenLayout`.
enum ScreenLayout: Int, CaseIterable {
    case stacked = 0, sideBySide = 1, largeTop = 2

    /// Of both screens together. They have 400x240 and 320x240 pixels, and the lower one is 1.7
    /// times smaller next to a large upper one.
    var aspectRatio: CGFloat {
        switch self {
        case .stacked: return 400 / 480
        case .sideBySide: return 720 / 240
        case .largeTop: return 588 / 240
        }
    }

    var label: LocalizedStringKey {
        switch self {
        case .stacked: return "Above each other"
        case .sideBySide: return "Side by side"
        case .largeTop: return "Large top screen"
        }
    }
}

/// Buttons that are moved and resized together.
enum PadGroup: String, CaseIterable, Identifiable {
    case face, cross, circlePad, right, left, system

    var id: String { rawValue }

    /// In points at scale 1.
    var size: CGSize {
        switch self {
        case .face: return CGSize(width: 142, height: 142)
        case .cross: return CGSize(width: 112, height: 112)
        case .circlePad: return CGSize(width: 100, height: 100)
        case .left, .right: return CGSize(width: 120, height: 34)
        case .system: return CGSize(width: 156, height: 30)
        }
    }

    var label: LocalizedStringKey {
        switch self {
        case .face: return "A, B, X, Y"
        case .cross: return "D-pad"
        case .circlePad: return "Circle pad"
        case .left: return "L, ZL"
        case .right: return "R, ZR"
        case .system: return "START, SELECT"
        }
    }
}

struct PadPosition {
    var center: CGPoint
    var scale: CGFloat
}

/// Where everything is on the game screen, unless the user has moved it.
struct PlayGeometry {
    let size: CGSize
    let layout: ScreenLayout
    let isPortrait: Bool
    let surface: CGRect
    let barCenter: CGPoint
    private var defaults: [PadGroup: PadPosition] = [:]

    /// Every arrangement of the screens has its own button positions.
    var key: String { isPortrait ? "portrait" : "landscape\(layout.rawValue)" }

    init(size: CGSize, landscapeLayout: ScreenLayout, isPad: Bool) {
        let width = max(size.width, 1), height = max(size.height, 1)
        self.size = CGSize(width: width, height: height)
        isPortrait = height > width
        layout = isPortrait ? .stacked : landscapeLayout

        var available = height
        if isPortrait {
            available = max(min(height * (isPad ? 0.62 : 0.56), height - 300), height * 0.3)
        }
        let surfaceWidth = min(width, available * layout.aspectRatio)
        let surfaceHeight = surfaceWidth / layout.aspectRatio
        let isBesideButtons = !isPortrait && layout == .stacked
        surface = CGRect(x: (width - surfaceWidth) / 2,
                         y: isBesideButtons ? (height - surfaceHeight) / 2 : 0,
                         width: surfaceWidth, height: surfaceHeight)

        let bar: CGFloat = 40
        let below = height - surface.maxY
        let maxScale: CGFloat = isPad ? 1.4 : 1
        let side = surface.minX
        barCenter = CGPoint(x: isBesideButtons ? max(side / 2, 100) : width / 2, y: height - bar / 2)

        if isBesideButtons {
            let scale = min(max(min((side - 16) / 144, (height - bar) / 280), 0.75), maxScale)
            setColumns(center: max(side / 2, 71 * scale + 8), top: (height - bar - 274 * scale) / 2,
                       scale: scale)
        } else if isPortrait || below >= 240 {
            let space = below - bar - 8
            let scale = min(max(space / 280, 0.75), maxScale)
            setColumns(center: (isPad ? 24 : 14) + 71 * scale,
                       top: surface.maxY + 8 + max(0, (space - 274 * scale) / 2), scale: scale)
        } else {
            setRow(scale: min(max((below - 8) / 142, 0.85), maxScale))
        }
    }

    /// Shoulder buttons at the top, everything else below them.
    private mutating func setColumns(center: CGFloat, top: CGFloat, scale: CGFloat) {
        let right = size.width - center
        func position(_ x: CGFloat, _ y: CGFloat) -> PadPosition {
            PadPosition(center: CGPoint(x: x, y: top + y * scale), scale: scale)
        }
        defaults = [.left: position(center, 17), .circlePad: position(center, 98),
                    .cross: position(center, 218), .right: position(right, 17),
                    .face: position(right, 119), .system: position(min(right, size.width - 78 * scale - 10), 221)]
    }

    /// For the narrow space below the screens of a phone.
    private mutating func setRow(scale: CGFloat) {
        let margin: CGFloat = 14, gap: CGFloat = 14
        let y = size.height - 4 - 71 * scale
        let shoulder = y - 71 * scale - 8 - 17 * scale
        func position(_ x: CGFloat, _ y: CGFloat) -> PadPosition {
            PadPosition(center: CGPoint(x: x, y: y), scale: scale)
        }
        defaults = [.left: position(margin + 60 * scale, shoulder),
                    .right: position(size.width - margin - 60 * scale, shoulder),
                    .circlePad: position(margin + 50 * scale, y),
                    .cross: position(margin + 156 * scale + gap, y),
                    .face: position(size.width - margin - 71 * scale, y),
                    .system: position(size.width - margin - 220 * scale - gap, y)]
    }

    func defaultPosition(of group: PadGroup) -> PadPosition {
        defaults[group] ?? PadPosition(center: CGPoint(x: size.width / 2, y: size.height / 2), scale: 1)
    }

    /// Keeps a group completely on the screen.
    func limit(_ position: PadPosition, of group: PadGroup) -> PadPosition {
        let halfWidth = min(group.size.width * position.scale, size.width) / 2
        let halfHeight = min(group.size.height * position.scale, size.height) / 2
        return PadPosition(
            center: CGPoint(x: min(max(position.center.x, halfWidth), size.width - halfWidth),
                            y: min(max(position.center.y, halfHeight), size.height - halfHeight)),
            scale: position.scale)
    }
}

/// The positions the user has chosen.
final class PadPositions: ObservableObject {
    /// Relative to the size of the screen and to the default size of the buttons.
    private struct Entry: Codable {
        var x, y, scale: Double
    }

    static let scales: ClosedRange<CGFloat> = 0.6...2
    private static let storageKey = "padPositions"
    @Published private var entries: [String: [String: Entry]] = [:]

    init() {
        if let data = UserDefaults.standard.data(forKey: Self.storageKey),
           let stored = try? JSONDecoder().decode([String: [String: Entry]].self, from: data) {
            entries = stored
        }
    }

    func position(of group: PadGroup, in geometry: PlayGeometry, size: CGFloat) -> PadPosition {
        var position = geometry.defaultPosition(of: group)
        position.scale *= size
        if let entry = entries[geometry.key]?[group.rawValue] {
            position.center = CGPoint(x: entry.x * geometry.size.width, y: entry.y * geometry.size.height)
            position.scale *= entry.scale
        }
        return geometry.limit(position, of: group)
    }

    /// Relative to the default size.
    func scale(of group: PadGroup, in geometry: PlayGeometry) -> CGFloat {
        CGFloat(entries[geometry.key]?[group.rawValue]?.scale ?? 1)
    }

    func set(_ group: PadGroup, in geometry: PlayGeometry, center: CGPoint? = nil, scale: CGFloat? = nil) {
        let old = entries[geometry.key]?[group.rawValue]
        let start = geometry.defaultPosition(of: group).center
        let x = center.map { $0.x / geometry.size.width } ?? old.map { CGFloat($0.x) }
            ?? start.x / geometry.size.width
        let y = center.map { $0.y / geometry.size.height } ?? old.map { CGFloat($0.y) }
            ?? start.y / geometry.size.height
        let newScale = min(max(scale ?? CGFloat(old?.scale ?? 1), Self.scales.lowerBound),
                           Self.scales.upperBound)
        entries[geometry.key, default: [:]][group.rawValue] =
            Entry(x: Double(x), y: Double(y), scale: Double(newScale))
    }

    func reset(_ geometry: PlayGeometry) {
        entries[geometry.key] = nil
        save()
    }

    func save() {
        UserDefaults.standard.set(try? JSONEncoder().encode(entries), forKey: Self.storageKey)
    }
}
