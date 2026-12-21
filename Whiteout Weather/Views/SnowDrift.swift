/* SnowDrift.swift
 * Whiteout Weather
 *
 * The week as one snowbank lying along the bar. Solid up to the low end of NOAA's range, faint up to the high end.
 * The chosen day is white, in a column of light, so even a dry day shows which one it is.
 */

import SwiftUI

struct SnowDrift: View {
    let days: [ForecastDay]
    let selected: Int
    let forecast: Forecast
    let units: Units
    let isShowing: Bool         // a covered page has nothing to touch, or for VoiceOver to read
    let pick: (Int) -> Void

    static func height(on screen: CGFloat) -> CGFloat { min(160, max(80, screen * 0.116)) }
    private static let labelRoom: CGFloat = 25

    var body: some View {
        // A quiet week keeps a low bank instead of blowing one inch up to full height.
        let top = max(8, days.map(\.snow.high).max() ?? 0)
        let lows = Bank(levels: days.map { $0.snow.low / top }, headroom: Self.labelRoom)
        let highs = Bank(levels: days.map { $0.snow.high / top }, headroom: Self.labelRoom)
        let blue = Theme.snowBar

        GeometryReader { geo in
            let each = geo.size.width / CGFloat(days.count)
            ZStack(alignment: .topLeading) {
                LinearGradient(colors: [.white.opacity(0), .white.opacity(0.17)], startPoint: .top, endPoint: .bottom)
                    .frame(width: each)
                    .offset(x: each * CGFloat(selected))
                highs.fill(blue).opacity(0.4)
                lows.fill(blue)
                ZStack {
                    highs.fill(.white.opacity(0.4))
                    lows.fill(.white)
                }
                .mask(alignment: .topLeading) { Rectangle().frame(width: each).offset(x: each * CGFloat(selected)) }

                ForEach(Array(days.enumerated()), id: \.element.id) { i, day in
                    Text(units.snow(day)).type(15, i == selected ? .bold : .medium).tracking(-0.3)
                        .foregroundStyle(i == selected ? .white : Theme.muted)
                        .lineLimit(1).minimumScaleFactor(0.65)
                        .frame(width: each - 2)
                        .position(x: each * (CGFloat(i) + 0.5), y: highs.y(day.snow.high / top, in: geo.size.height) - 12)
                        .accessibilityHidden(true)
                }
                if isShowing {
                    HStack(spacing: 0) {
                        ForEach(Array(days.enumerated()), id: \.element.id) { i, day in
                            Button { pick(i) } label: { Color.clear.contentShape(.rect) }
                                .buttonStyle(.plain)
                                .accessibilityLabel("\(Units.dayName(day.date, in: forecast, short: false)), \(units.spoken(day))\(day.isEstimate ? ", estimate" : "")")
                                .accessibilityAddTraits(i == selected ? .isSelected : [])
                        }
                    }
                }
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
    }
}

/* A smooth line through each day's level, flat at every day so no day looks higher than it is. */
private nonisolated struct Bank: Shape {
    let levels: [Double]
    let headroom: CGFloat

    func y(_ level: Double, in height: CGFloat) -> CGFloat { height - 3 - level * (height - 3 - headroom) }

    func path(in rect: CGRect) -> Path {
        guard let first = levels.first, let last = levels.last else { return Path() }
        let each = rect.width / CGFloat(levels.count)
        var points = [CGPoint(x: 0, y: y(first * 0.8, in: rect.height))]
        points += levels.enumerated().map { CGPoint(x: each * (CGFloat($0) + 0.5), y: y($1, in: rect.height)) }
        points.append(CGPoint(x: rect.width, y: y(last * 0.8, in: rect.height)))
        return Path { p in
            p.move(to: CGPoint(x: 0, y: rect.height))
            p.addLine(to: points[0])
            for (a, b) in zip(points, points.dropFirst()) {
                let middle = (a.x + b.x) / 2
                p.addCurve(to: b, control1: CGPoint(x: middle, y: a.y), control2: CGPoint(x: middle, y: b.y))
            }
            p.addLine(to: CGPoint(x: rect.width, y: rect.height))
            p.closeSubpath()
        }
    }
}
