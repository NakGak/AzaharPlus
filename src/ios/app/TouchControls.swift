// Copyright Citra Emulator Project / Azahar Emulator Project
// Licensed under GPLv2 or any later version
// Refer to the license.txt file included.

import SwiftUI

struct TouchControls: View {
    let core: EmulatorCore
    let portrait: Bool
    @AppStorage("padOpacity") private var opacity = 0.7
    @AppStorage("padScale") private var scale = 1.0

    var body: some View {
        VStack(spacing: portrait ? 10 : 0) {
            HStack {
                PadKey(core: core, button: .l, label: "L", width: 64, height: 34)
                PadKey(core: core, button: .zl, label: "ZL", width: 48, height: 34)
                Spacer()
                PadKey(core: core, button: .zr, label: "ZR", width: 48, height: 34)
                PadKey(core: core, button: .r, label: "R", width: 64, height: 34)
            }
            Spacer(minLength: 0)
            HStack(alignment: .center) {
                VStack(spacing: 12) {
                    CirclePad(core: core)
                    Cross(core: core)
                }
                Spacer()
                FaceButtons(core: core)
            }
            Spacer(minLength: 0)
        }
        .scaleEffect(scale, anchor: .bottom)
        .opacity(opacity)
        .padding(.horizontal, 14)
        .padding(.top, 8)
        .padding(.bottom, 44)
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
    private let offset: CGFloat = 46

    var body: some View {
        ZStack {
            PadKey(core: core, button: .x, label: "X").offset(y: -offset)
            PadKey(core: core, button: .b, label: "B").offset(y: offset)
            PadKey(core: core, button: .y, label: "Y").offset(x: -offset)
            PadKey(core: core, button: .a, label: "A").offset(x: offset)
        }
        .frame(width: 142, height: 142)
    }
}

/// One gesture for all directions, so that the thumb can slide between them and press diagonals.
private struct Cross: View {
    let core: EmulatorCore
    @State private var active: Set<PadButton> = []
    private let size: CGFloat = 96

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
    private let radius: CGFloat = 50

    var body: some View {
        Circle()
            .fill(.white.opacity(0.12))
            .overlay(Circle().strokeBorder(.white.opacity(0.5)))
            .overlay(Circle().fill(.white.opacity(0.45)).frame(width: 46, height: 46).offset(knob))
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
