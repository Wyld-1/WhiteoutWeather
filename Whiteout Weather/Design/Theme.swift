/* Theme.swift
 * Whiteout Weather
 *
 * Solid surfaces only. Three heights: the board, panels raised above it, and controls.
 */

import SwiftUI

extension Color {
    nonisolated init(hex: UInt32) {
        self.init(.sRGB, red: Double(hex >> 16 & 0xff) / 255, green: Double(hex >> 8 & 0xff) / 255,
                  blue: Double(hex & 0xff) / 255)
    }
}

nonisolated enum Theme {
    static let board = Color(hex: 0x16191C)
    static let raised = Color(hex: 0x2B3137)
    static let control = Color(hex: 0x3A4148)
    static let line = Color(hex: 0x353C43)
    static let muted = Color(hex: 0xC3CCD3)
    static let faint = Color(hex: 0x75808A)
    static let warning = Color(hex: 0xFF9A8F)

    // Snow bars are one flat color each. White is the chosen one, so nothing needs an outline.
    static let snow = Color(hex: 0x9CC3DA)
    static let snowBar = Color(hex: 0x678A9F)
    static let estimate = Color(hex: 0x566C79)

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
