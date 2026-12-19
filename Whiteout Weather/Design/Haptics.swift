/* Haptics.swift
 * Whiteout Weather
 *
 * The whole vocabulary. Each feeling always means the same thing.
 */

import UIKit

@MainActor
enum Haptics {
    private static let selection = UISelectionFeedbackGenerator()
    private static let light = UIImpactFeedbackGenerator(style: .light)
    private static let soft = UIImpactFeedbackGenerator(style: .soft)
    private static let notice = UINotificationFeedbackGenerator()

    static func prepare() { selection.prepare(); light.prepare(); soft.prepare() }

    /* A different day or resort. */
    static func select() { selection.selectionChanged(); selection.prepare() }
    /* A button that opens or closes a screen. */
    static func tap() { light.impactOccurred(); light.prepare() }
    /* Something unrolling or folding away in place. */
    static func expand() { soft.impactOccurred(); soft.prepare() }
    static func success() { notice.notificationOccurred(.success) }
    static func remove() { notice.notificationOccurred(.warning) }
}
