import BBBarCore
import SwiftUI

/// «Ваша прибыль за [Ноябрь 2026]»: месяц на пастельной плашке, чтобы сразу было видно, за какой он.
public struct ProfitTitleView: View {
    let font: Font
    let date: Date

    public init(font: Font = .headline, date: Date = Date()) {
        self.font = font
        self.date = date
    }

    public var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 5) {
            Text(ProfitTitle.prefix)
            Text(ProfitTitle.month(of: date))
                .padding(.horizontal, 7)
                .padding(.vertical, 1)
                .background(Palette.marker.opacity(0.55), in: Capsule())
                .overlay(Capsule().stroke(Palette.markerStroke.opacity(0.35), lineWidth: 0.5))
        }
        .font(font)
        .lineLimit(1)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(ProfitTitle.text(for: date))
    }
}
