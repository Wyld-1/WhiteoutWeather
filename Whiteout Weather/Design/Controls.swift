/* Controls.swift
 * Whiteout Weather
 *
 * The few buttons the app is made of. Nothing here is smaller than 48 points.
 */

import SwiftUI

/* Every button in the app presses the same way. */
struct PressStyle: ButtonStyle {
    var isDragging = false          // a pull that started on a button is not a press
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .contentShape(.rect)
            .opacity(configuration.isPressed && !isDragging ? 0.6 : 1)
            .scaleEffect(configuration.isPressed && !isDragging && !reduceMotion ? 0.97 : 1)
            .animation(.easeOut(duration: configuration.isPressed ? 0.05 : 0.2), value: configuration.isPressed)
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
        .buttonStyle(PressStyle())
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
                    .buttonStyle(PressStyle())
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            .padding(4)
            .background(Theme.raised, in: .rect(cornerRadius: 16))
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(title)
    }
}
