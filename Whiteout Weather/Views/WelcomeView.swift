/* WelcomeView.swift
 * Whiteout Weather
 *
 * Shown once. Units, time, go. Location is asked for afterwards, not on top of this.
 */

import SwiftUI

struct WelcomeView: View {
    let start: () -> Void

    var body: some View {
        @Bindable var settings = AppSettings.shared
        ScrollView {
            VStack(spacing: 0) {
                Image("WhiteoutGoggles").resizable().scaledToFit().frame(height: 220).accessibilityHidden(true)
                Text("Whiteout Weather").type(34, .heavy, .largeTitle).padding(.top, 24)
                Text("How much snow, which day, straight from NOAA.")
                    .type(19).foregroundStyle(Theme.muted).padding(.top, 8)
                VStack(spacing: 20) {
                    ChoiceRow(title: "Units", options: [("°F, inches", UnitSystem.us), ("°C, cm", .metric)],
                              selection: $settings.unitSystem)
                    ChoiceRow(title: "Time", options: [("12-hour", TimeFormat.twelve), ("24-hour", .twentyFour)],
                              selection: $settings.timeFormat)
                }
                .padding(.top, 40)
            }
            .multilineTextAlignment(.center)
            .padding(.horizontal, 24).padding(.top, 40).padding(.bottom, 24)
            .readableWidth()
        }
        .scrollBounceBehavior(.basedOnSize)
        .safeAreaInset(edge: .bottom) {
            WideButton(title: "Get started", isPrimary: true) { Haptics.success(); start() }
                .padding(.horizontal, 24).padding(.bottom, 12).readableWidth()
                .background(Theme.board)
        }
        .background(Theme.board)
        .foregroundStyle(.white)
    }
}
