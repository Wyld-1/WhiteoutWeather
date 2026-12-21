import SwiftUI

/* A day's low to high on the week's scale, so the warm and cold days line up at a glance.
 * The color runs blue to red across the whole week, so a cold day's piece is blue and a warm day's red. */
struct TempBar: View {
    let low: Double
    let high: Double
    let scale: ClosedRange<Double>
    var thickness: CGFloat = 6

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let span = max(scale.upperBound - scale.lowerBound, 1)
            let from = CGFloat((min(low, high) - scale.lowerBound) / span) * w
            let to = CGFloat((max(low, high) - scale.lowerBound) / span) * w
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.12))
                LinearGradient(colors: [Theme.low, Theme.high], startPoint: .leading, endPoint: .trailing)
                    .frame(width: w)
                    .mask(alignment: .leading) {
                        Capsule().frame(width: max(to - from, thickness)).offset(x: min(from, w - thickness))
                    }
            }
        }
        .frame(height: thickness)
        .animation(.easeOut(duration: 0.32), value: low)
        .animation(.easeOut(duration: 0.32), value: high)
        .accessibilityHidden(true)
    }

    /* The coldest low to the warmest high of the days shown. */
    static func scale(_ days: [ForecastDay]) -> ClosedRange<Double> {
        let lo = days.map(\.low).min() ?? 0
        let hi = days.map(\.high).max() ?? lo + 1
        return lo...max(hi, lo + 1)
    }
}
