/* Theme.swift
 * Whiteout Weather
 *
 * Solid surfaces only. Three heights: the board, panels raised above it, and controls.
 * Black, with a navy bar and cyan for snow. The one red is Whiteout's barrel, saved for things that matter.
 */

import SwiftUI

extension Color {
    nonisolated init(hex: UInt32) {
        self.init(.sRGB, red: Double(hex >> 16 & 0xff) / 255, green: Double(hex >> 8 & 0xff) / 255,
                  blue: Double(hex & 0xff) / 255)
    }
}

nonisolated enum Theme {
    static let board = Color.black
    static let raised = Color(hex: 0x1C1C1E)
    static let control = Color(hex: 0x2F2F33)
    static let sheet = Color(hex: 0x16181B)       // everything about the day, under its headline
    static let line = Color(hex: 0x2C2C2E)
    static let muted = Color(hex: 0xBFC3C9)
    static let faint = Color(hex: 0x7C7C82)

    // Nearly black at rest. It lightens as the week opens, so the rows stand clear of the page behind.
    static let bar = Color(hex: 0x0B1626)
    static let barOpen = Color(hex: 0x0F2138)
    static let barControl = Color(hex: 0x1F3350)
    static let onBar = Color.white
    static let barMuted = Color(hex: 0xAFC3D6)
    static let barFaint = Color(hex: 0x5F7C99)

    static let barrel = Color(hex: 0x8C2529)
    static let alert = Color(hex: 0x5A1E23)      // the barrel in shade: a panel of it doesn't shout
    static let warning = Color(hex: 0xFF8F87)     // the barrel's red, light enough to read as text

    // Snow bars are one flat color each. White is the chosen one, so nothing needs an outline.
    static let snow = Color(hex: 0x62D2F2)
    static let snowBar = Color(hex: 0x2F9BCB)

    // The day's warmest and coldest, read at a glance in the morning. Clear of the snow's cyan and the warning's pink.
    static let high = Color(hex: 0xFF7B5C)
    static let low = Color(hex: 0x6E9CFF)

    static let margin: CGFloat = 20
    static let maxWidth: CGFloat = 620
}

// MARK: - Type

private struct ScaledFont: ViewModifier {
    @ScaledMetric private var size: CGFloat
    let weight: Font.Weight

    init(_ size: CGFloat, _ weight: Font.Weight, _ style: Font.TextStyle) {
        _size = ScaledMetric(wrappedValue: size, relativeTo: style)
        self.weight = weight
    }
    func body(content: Content) -> some View { content.font(.system(size: size, weight: weight)) }
}

extension View {
    /* An exact size that still follows the reader's text size setting. */
    func type(_ size: CGFloat, _ weight: Font.Weight = .regular, _ style: Font.TextStyle = .body) -> some View {
        modifier(ScaledFont(size, weight, style))
    }

    func readableWidth() -> some View {
        frame(maxWidth: Theme.maxWidth).frame(maxWidth: .infinity)
    }
}

// MARK: - Settling

/* A number that changes drifts down into place out of a soft blur, like snow landing, instead of rolling like a counter. */
extension View {
    func settles<Key: Hashable>(on key: Key, alignment: Alignment = .leading) -> some View {
        modifier(Settle(key: key, alignment: alignment))
    }
}

private struct Settle<Key: Hashable>: ViewModifier {
    let key: Key
    let alignment: Alignment
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        ZStack(alignment: alignment) {
            content.id(key).transition(reduceMotion ? .opacity : .settle)
        }
        .animation(.easeOut(duration: 0.32), value: key)
    }
}

private struct Flurry: ViewModifier {
    let amount: CGFloat
    func body(content: Content) -> some View {
        content.blur(radius: 5 * amount).opacity(1 - amount).offset(y: -7 * amount)
    }
}

extension AnyTransition {
    static var settle: AnyTransition {
        .asymmetric(insertion: .modifier(active: Flurry(amount: 1), identity: Flurry(amount: 0)),
                    removal: .opacity.animation(.easeOut(duration: 0.12)))
    }
}
