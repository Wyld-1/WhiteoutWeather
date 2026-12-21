/* SpeechBubble.swift
 * Whiteout Weather
 *
 * Pet Whiteout and he thinks for a moment, then tells you something about your own resorts.
 * Touch what he said to go to that resort, on that day.
 */

import SwiftUI

@MainActor @Observable
final class WhiteoutTalk {
    enum Phase: Equatable {
        case quiet, thinking
        case saying(String, Highlight?)
    }

    private(set) var phase = Phase.quiet
    @ObservationIgnored private var work: Task<Void, Never>?
    // Kept between launches, so tomorrow doesn't open with today's line.
    @ObservationIgnored private var recent = UserDefaults.standard.stringArray(forKey: "whiteoutSaid") ?? []

    func ask(about places: [Place], units: Units) {
        guard phase != .thinking else { return }
        work?.cancel()
        withAnimation(.spring(duration: 0.3, bounce: 0.3)) { phase = .thinking }
        work = Task {
            let known = places.compactMap { p in p.forecast.map { (id: p.id, name: p.title, forecast: $0) } }
            let highlight = Highlight.pick(from: Highlight.find(in: known, units: units), avoiding: recent)
            // Long enough to look like a thought, even when the answer is instant.
            async let pause: Void? = try? Task.sleep(for: .milliseconds(1100))
            let line: String
            if let highlight {
                line = await WhiteoutVoice.say(highlight)
            } else if places.isEmpty {
                line = "Add a mountain to your list and I'll sniff out its snow."
            } else if known.isEmpty {
                line = "I'm still sniffing out the forecast. Ask me again in a minute."
            } else {
                line = "Nothing big on your mountains this week. I checked them all."
            }
            _ = await pause
            guard !Task.isCancelled else { return }
            if let highlight {
                recent = (recent + [highlight.id]).suffix(12)
                UserDefaults.standard.set(recent, forKey: "whiteoutSaid")
            }
            Haptics.tap()
            withAnimation(.spring(duration: 0.35, bounce: 0.25)) { phase = .saying(line, highlight) }
            AccessibilityNotification.Announcement(line).post()
            try? await Task.sleep(for: .seconds(UIAccessibility.isVoiceOverRunning ? 30 : 10))
            guard !Task.isCancelled else { return }
            hush()
        }
    }

    func hush() {
        work?.cancel()
        guard phase != .quiet else { return }
        withAnimation(.easeOut(duration: 0.2)) { phase = .quiet }
    }
}

struct SpeechBubble: View {
    let phase: WhiteoutTalk.Phase
    let open: (Highlight) -> Void

    var body: some View {
        Group {
            switch phase {
            case .quiet: EmptyView()
            case .thinking:
                TypingDots().padding(.horizontal, 20).frame(height: 48)
                    .modifier(Bubble())
                    .accessibilityElement().accessibilityLabel("Whiteout is thinking")
            case .saying(let line, let highlight):
                Button { if let highlight { open(highlight) } } label: {
                    HStack(spacing: 10) {
                        Text(line).type(18, .medium).multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                        if highlight != nil {
                            Image(systemName: "chevron.right").font(.system(size: 14, weight: .bold)).opacity(0.45)
                        }
                    }
                    .padding(.horizontal, 18).padding(.vertical, 13)
                    .frame(minHeight: 48)
                    .modifier(Bubble())
                }
                .buttonStyle(PressStyle(look: .white))
                .disabled(highlight == nil)
                .accessibilityIdentifier("What Whiteout said")
                .accessibilityHint(highlight == nil ? "" : "Opens the resort on that day")
            }
        }
        .transition(.scale(scale: 0.4, anchor: UnitPoint(x: 0.2, y: 1)).combined(with: .opacity))
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
    }
}

/* White with a small tail that points down at his head. */
private struct Bubble: ViewModifier {
    func body(content: Content) -> some View {
        content
            .foregroundStyle(Theme.board)
            .background {
                RoundedRectangle(cornerRadius: 24, style: .continuous).fill(.white)
                    .overlay(alignment: .bottomLeading) {
                        Tail().fill(.white).frame(width: 24, height: 16).offset(x: 46, y: 13)
                    }
                    .compositingGroup()
                    .shadow(color: .black.opacity(0.55), radius: 18, y: 6)
            }
    }
}

private nonisolated struct Tail: Shape {
    func path(in r: CGRect) -> Path {
        Path { p in
            p.move(to: CGPoint(x: 0, y: 0))
            p.addQuadCurve(to: CGPoint(x: r.width * 0.3, y: r.height), control: CGPoint(x: r.width * 0.3, y: r.height * 0.5))
            p.addQuadCurve(to: CGPoint(x: r.width, y: 0), control: CGPoint(x: r.width * 0.75, y: r.height * 0.75))
            p.closeSubpath()
        }
    }
}

/* Three dots taking turns, the way Messages does it. */
private struct TypingDots: View {
    var body: some View {
        TimelineView(.animation) { time in
            let t = time.date.timeIntervalSinceReferenceDate
            HStack(spacing: 6) {
                ForEach(0..<3) { i in
                    Circle().frame(width: 10, height: 10)
                        .opacity(0.25 + 0.45 * max(0, sin((t * 1.1 - Double(i) * 0.16) * 2 * .pi)))
                }
            }
        }
    }
}
