// Copyright Citra Emulator Project / Azahar Emulator Project
// Licensed under GPLv2 or any later version
// Refer to the license.txt file included.

import SwiftUI

struct TouchControls: View {
    let core: EmulatorCore
    let geometry: PlayGeometry
    @ObservedObject var positions: PadPositions
    /// The buttons can be moved instead of pressed.
    let isEditing: Bool
    @Binding var selected: PadGroup
    @AppStorage("padOpacity") private var opacity = 0.7
    @AppStorage("padScale") private var size = 1.0
    @State private var dragStart: CGPoint?

    var body: some View {
        ZStack {
            ForEach(PadGroup.allCases) { group in
                let position = positions.position(of: group, in: geometry, size: size)
                buttons(group, scale: position.scale)
                    .allowsHitTesting(!isEditing)
                    .overlay { if isEditing { editFrame(group, center: position.center) } }
                    .position(position.center)
            }
        }
        .coordinateSpace(name: "play")
        .opacity(isEditing ? 1 : opacity)
    }

    @ViewBuilder private func buttons(_ group: PadGroup, scale: CGFloat) -> some View {
        switch group {
        case .face: FaceButtons(core: core, scale: scale)
        case .cross: Cross(core: core, size: 112 * scale)
        case .circlePad: CirclePad(core: core, radius: 50 * scale)
        case .left:
            HStack(spacing: 8 * scale) {
                PadKey(core: core, button: .l, label: "L", width: 64 * scale, height: 34 * scale)
                PadKey(core: core, button: .zl, label: "ZL", width: 48 * scale, height: 34 * scale)
            }
        case .right:
            HStack(spacing: 8 * scale) {
                PadKey(core: core, button: .zr, label: "ZR", width: 48 * scale, height: 34 * scale)
                PadKey(core: core, button: .r, label: "R", width: 64 * scale, height: 34 * scale)
            }
        case .system:
            HStack(spacing: 12 * scale) {
                PadKey(core: core, button: .select, label: "SELECT", width: 72 * scale, height: 30 * scale)
                PadKey(core: core, button: .start, label: "START", width: 72 * scale, height: 30 * scale)
            }
        }
    }

    private func editFrame(_ group: PadGroup, center: CGPoint) -> some View {
        let color = group == selected ? Color.yellow : Color.white.opacity(0.7)
        return RoundedRectangle(cornerRadius: 10)
            .strokeBorder(color, style: StrokeStyle(lineWidth: 2, dash: [6, 4]))
            .padding(-6)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .named("play"))
                .onChanged { value in
                    if dragStart == nil {
                        selected = group
                        dragStart = center
                    }
                    guard let start = dragStart, value.translation != .zero else { return }
                    let moved = PadPosition(center: CGPoint(x: start.x + value.translation.width,
                                                            y: start.y + value.translation.height),
                                            scale: positions.position(of: group, in: geometry, size: size).scale)
                    positions.set(group, in: geometry, center: geometry.limit(moved, of: group).center)
                }
                .onEnded { _ in
                    dragStart = nil
                    positions.save()
                })
            .accessibilityLabel(Text(group.label))
    }
}

/// Changes the size of the selected buttons. Two fingers on the game work as well.
struct PadEditorPanel: View {
    let geometry: PlayGeometry
    @ObservedObject var positions: PadPositions
    let selected: PadGroup
    let onDone: () -> Void

    var body: some View {
        VStack(spacing: 10) {
            Text("Drag the buttons to move them.").font(.footnote).foregroundStyle(.secondary)
            Text(selected.label).font(.headline)
            HStack {
                Image(systemName: "minus.magnifyingglass")
                Slider(value: Binding(get: { positions.scale(of: selected, in: geometry) },
                                      set: { positions.set(selected, in: geometry, scale: $0) }),
                       in: PadPositions.scales) { isChanging in
                    if !isChanging { positions.save() }
                }
                .accessibilityLabel("Size")
                Image(systemName: "plus.magnifyingglass")
            }
            HStack {
                Button("Reset") { positions.reset(geometry) }.buttonStyle(.bordered)
                Spacer()
                Button("Done", action: onDone).buttonStyle(.borderedProminent)
            }
        }
        .padding(14)
        .frame(width: 280)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
    }
}

/// A button that stays pressed for as long as the finger is on it. Several work at the same time.
struct PadKey: View {
    let core: EmulatorCore
    let button: PadButton
    let label: String
    var width: CGFloat = 48
    var height: CGFloat = 48
    @AppStorage("haptics") private var haptics = true
    @GestureState private var pressed = false

    var body: some View {
        Text(verbatim: label)
            .font(.system(size: min(width, height) * 0.4, weight: .medium))
            .foregroundStyle(.white)
            .frame(width: width, height: height)
            .background(Color.white.opacity(pressed ? 0.45 : 0.14),
                        in: RoundedRectangle(cornerRadius: height / 2))
            .overlay(RoundedRectangle(cornerRadius: height / 2).strokeBorder(.white.opacity(0.5)))
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).updating($pressed) { _, state, _ in state = true })
            .onChange(of: pressed) { isPressed in
                core.set(button, pressed: isPressed)
                if isPressed && haptics {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                }
            }
            .accessibilityLabel(label)
    }
}

private struct FaceButtons: View {
    let core: EmulatorCore
    let scale: CGFloat

    var body: some View {
        ZStack {
            key(.x, "X", x: 0, y: -1)
            key(.b, "B", x: 0, y: 1)
            key(.y, "Y", x: -1, y: 0)
            key(.a, "A", x: 1, y: 0)
        }
        .frame(width: 142 * scale, height: 142 * scale)
    }

    private func key(_ button: PadButton, _ label: String, x: CGFloat, y: CGFloat) -> some View {
        PadKey(core: core, button: button, label: label, width: 48 * scale, height: 48 * scale)
            .offset(x: x * 46 * scale, y: y * 46 * scale)
    }
}

/// One gesture for all directions, so that the thumb can slide between them and press diagonals.
private struct Cross: View {
    let core: EmulatorCore
    @State private var active: Set<PadButton> = []
    let size: CGFloat

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 7).frame(width: size / 3, height: size)
            RoundedRectangle(cornerRadius: 7).frame(width: size, height: size / 3)
        }
        .foregroundStyle(.white.opacity(active.isEmpty ? 0.28 : 0.5))
        .frame(width: size, height: size)
        .contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance: 0)
            .onChanged { update(x: $0.location.x - size / 2, y: $0.location.y - size / 2) }
            .onEnded { _ in update(x: 0, y: 0) })
        .onDisappear { update(x: 0, y: 0) }
        .accessibilityLabel("D-pad")
    }

    private func update(x: CGFloat, y: CGFloat) {
        let deadZone = size / 7
        var next: Set<PadButton> = []
        if x < -deadZone { next.insert(.left) }
        if x > deadZone { next.insert(.right) }
        if y < -deadZone { next.insert(.up) }
        if y > deadZone { next.insert(.down) }
        for button in active.subtracting(next) { core.set(button, pressed: false) }
        for button in next.subtracting(active) { core.set(button, pressed: true) }
        active = next
    }
}

private struct CirclePad: View {
    let core: EmulatorCore
    @State private var knob = CGSize.zero
    let radius: CGFloat

    var body: some View {
        Circle()
            .fill(.white.opacity(0.12))
            .overlay(Circle().strokeBorder(.white.opacity(0.5)))
            .overlay(Circle().fill(.white.opacity(0.45))
                .frame(width: radius * 0.92, height: radius * 0.92).offset(knob))
            .frame(width: radius * 2, height: radius * 2)
            .contentShape(Circle())
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { value in
                    var x = value.location.x - radius
                    var y = value.location.y - radius
                    let length = max(hypot(x, y), 0.001)
                    if length > radius {
                        x *= radius / length
                        y *= radius / length
                    }
                    move(x: x, y: y)
                }
                .onEnded { _ in move(x: 0, y: 0) })
            .onDisappear { move(x: 0, y: 0) }
            .accessibilityLabel("Circle pad")
    }

    private func move(x: CGFloat, y: CGFloat) {
        knob = CGSize(width: x, height: y)
        core.setCirclePad(x: Float(x / radius), y: Float(-y / radius))
    }
}
