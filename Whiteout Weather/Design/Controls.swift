/* Controls.swift
 * Whiteout Weather
 *
 * The few buttons the app is made of. Nothing here is smaller than 48 points.
 */

import SwiftUI

/* Every button lights up when touched and stays the same size. */
struct PressStyle: ButtonStyle {
    enum Look {
        case solid      // has its own colored surface, which brightens
        case white      // can't get brighter, so it picks up a tint of cyan
        case row        // bare words, so a soft light comes up behind them
        case listRow    // a whole list row, lit edge to edge like the row the list lifts to move
    }
    var look: Look = .solid

    func makeBody(configuration: Configuration) -> some View {
        let on = configuration.isPressed
        configuration.label
            .contentShape(.rect)
            .saturation(on && look == .solid ? 1.3 : 1)
            .brightness(on && look == .solid ? 0.14 : 0)
            .colorMultiply(on && look == .white ? Color(hex: 0xA9E6F8) : .white)
            .background {
                if look == .row {
                    RoundedRectangle(cornerRadius: 16).fill(Theme.snow.opacity(on ? 0.16 : 0)).padding(.horizontal, -10)
                } else if look == .listRow {
                    RoundedRectangle(cornerRadius: 24, style: .continuous).fill(Theme.control.opacity(on ? 1 : 0)).padding(.horizontal, -Theme.margin)
                }
            }
            // On at once, off slowly enough that a quick tap is still seen.
            .animation(on ? nil : .easeOut(duration: 0.3), value: on)
    }
}

struct IconButton: View {
    let symbol: String
    let label: String
    var width: CGFloat = 56
    var height: CGFloat = 56
    var fill: Color = Theme.control
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 22, weight: .semibold))
                .frame(width: width, height: height)
                .background(fill, in: .rect(cornerRadius: 18))
        }
        .buttonStyle(PressStyle())
        .accessibilityLabel(label)
    }
}

struct WideButton: View {
    let title: String
    var isPrimary = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .type(18, .bold)
                .foregroundStyle(isPrimary ? Theme.board : .white)
                .frame(maxWidth: .infinity, minHeight: 60)
                .background(isPrimary ? .white : Theme.control, in: .rect(cornerRadius: 18))
        }
        .buttonStyle(PressStyle(look: isPrimary ? .white : .solid))
    }
}

/* Two or three choices side by side, each a full-size target. */
struct ChoiceRow<Value: Hashable>: View {
    let title: String
    let options: [(String, Value)]
    @Binding var selection: Value

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).type(16, .semibold).foregroundStyle(Theme.muted)
            HStack(spacing: 4) {
                ForEach(options, id: \.1) { name, value in
                    let on = value == selection
                    Button {
                        guard !on else { return }
                        Haptics.select()
                        withAnimation(.snappy(duration: 0.2)) { selection = value }
                    } label: {
                        Text(name).type(17, .bold)
                            .foregroundStyle(on ? Theme.board : .white)
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: .infinity, minHeight: 48, maxHeight: .infinity)
                            .background(on ? .white : .clear, in: .rect(cornerRadius: 12))
                    }
                    .buttonStyle(PressStyle(look: on ? .white : .row))
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            .padding(4)
            .background(Theme.board, in: .rect(cornerRadius: 16))
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(title)
    }
}
