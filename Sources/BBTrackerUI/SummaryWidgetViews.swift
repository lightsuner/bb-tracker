import BBTrackerCore
import SwiftUI

/// Содержимое виджета iPhone «Ваша прибыль». Здесь, а не в расширении, чтобы рисовать в тестах.
/// Маленький (пол-ширины): месяц, итог, время; если в плюсе не все точки — дробь `7/11` рядом с «ваша прибыль».
/// Средний (вся ширина): месяц, итог, время + до трёх точек.
public struct SummaryWidgetView: View {
    public enum Size: Sendable { case small, medium }

    let summary: SharedSummary?
    let size: Size
    let now: Date
    /// Перерисовать при смене языка (тексты — из `L`).
    @Environment(\.appLanguage) private var language
    @Environment(\.colorScheme) private var colorScheme

    public static let pointLimit = 3

    public init(summary: SharedSummary?, size: Size, now: Date = Date()) {
        self.summary = summary
        self.size = size
        self.now = now
    }

    public var body: some View {
        if let summary {
            switch size {
            case .small:
                totals(summary)
            case .medium:
                HStack(alignment: .top, spacing: 12) {
                    totals(summary).frame(maxWidth: 130, alignment: .leading)
                    points(summary)
                }
            }
        } else {
            VStack(alignment: .leading, spacing: 6) {
                header
                Spacer(minLength: 0)
                Text(L.Widget.openApp)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        }
    }

    /// Иконка приложения перед месяцем — сразу видно, чей это виджет.
    private var header: some View {
        HStack(alignment: .center, spacing: 6) {
            AppIconBadge(size: 20)
            monthPill
            Spacer(minLength: 0)
        }
    }

    private var monthPill: some View {
        Text(ProfitTitle.month(of: now, language: language))
            .font(.caption2.weight(.semibold))
            .lineLimit(1)
            .padding(.horizontal, 6)
            .padding(.vertical, 1)
            .background(Palette.marker.opacity(0.55), in: Capsule())
    }

    private func totals(_ summary: SharedSummary) -> some View {
        let stale = summary.isStale(now: now)
        return VStack(alignment: .leading, spacing: 2) {
            // Месяц и иконка сверху, сумма — по центру по вертикали, время обновления снизу.
            header
            Spacer(minLength: 0)
            Text(summary.total.map(Money.eurCentsPlain) ?? "—")
                .font(.system(size: 26, weight: .semibold, design: .rounded).monospacedDigit())
                .minimumScaleFactor(0.5)
                .lineLimit(1)
                .foregroundStyle(stale ? Color.secondary : Money.color(summary.total ?? 0, scale: summary.totalScale))
                .privacySensitive()
            HStack(spacing: 4) {
                // На узком виджете (141 pt) рядом с `19/20` подпись чуть уменьшается, а не обрезается.
                Text(L.Widget.yourProfit)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                // В среднем виджете точки и так видны поимённо.
                if size == .small, let inProfit = summary.pointsInProfit {
                    PointsInProfitBadge(inProfit,
                                        positive: stale ? .secondary : (colorScheme == .dark ? Palette.positiveFill : Palette.positiveText),
                                        muted: .secondary)
                }
            }
            Spacer(minLength: 0)
            Text(updatedText(summary, stale: stale))
                .font(.caption2)
                .foregroundStyle(stale ? Palette.negativeText : .secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    private func updatedText(_ summary: SharedSummary, stale: Bool) -> String {
        let time = Calendar.current.isDate(summary.updatedAt, inSameDayAs: now)
            ? summary.updatedAt.formatted(date: .omitted, time: .shortened)
            : summary.updatedAt.formatted(.dateTime.day().month(.abbreviated).hour().minute().locale(language.dateLocale))
        return stale ? L.Widget.outdated(time) : L.updatedLower(time)
    }

    private func points(_ summary: SharedSummary) -> some View {
        let shown = summary.widgetPoints(limit: Self.pointLimit)
        let hidden = summary.hiddenPointCount(limit: Self.pointLimit)
        return VStack(alignment: .leading, spacing: 6) {
            ForEach(shown) { point in
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 4) {
                        Text(point.name).lineLimit(1)
                        if point.hasError {
                            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Palette.negativeText)
                        }
                        Spacer(minLength: 4)
                        Text(Money.signedEurCents(point.profit))
                            .monospacedDigit()
                            .fontWeight(.semibold)
                            .foregroundStyle(Money.color(point.profit, scale: point.scale))
                            .lineLimit(1)
                            .privacySensitive()
                    }
                    .font(.caption)
                    ThresholdBar(revenue: point.revenue, threshold: point.threshold, height: 3)
                }
            }
            if shown.isEmpty {
                Text(L.Widget.noPointData).font(.caption).foregroundStyle(.secondary)
            }
            if hidden > 0 {
                Text(L.Widget.more(Money.integer(hidden))).font(.caption2).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

extension SharedSummary {
    /// Пример для заставки виджета (галерея виджетов, пока данных нет).
    public static var example: SharedSummary {
        let scale = MoneyScale.point(threshold: 10_600, sharePercent: 8)
        func point(_ name: String, _ profit: Double, _ revenue: Double) -> Point {
            Point(id: UUID(), name: name, profit: profit, scale: scale, revenue: revenue, threshold: 10_600,
                  todayRevenue: 320, todayCups: 120, hasError: false)
        }
        return SharedSummary(
            total: 245.3,
            totalScale: MoneyScale(min: -1_815, max: 3_600),
            points: [point("Riverside-1", 120.05, 12_900), point("Riverside-2", 171.68, 13_900), point("Hilltop-1", -46.43, 9_200)],
            pointCount: 3,
            updatedAt: Date()
        )
    }
}

/// Иконка BB Tracker (как у приложения): белая чашка на коричневом градиенте. Рисуется кодом —
/// одинаково в приложении, виджете и тестах, без картинок в ресурсах.
public struct AppIconBadge: View {
    let size: CGFloat

    public init(size: CGFloat = 20) {
        self.size = size
    }

    public var body: some View {
        RoundedRectangle(cornerRadius: size * 0.225, style: .continuous)
            .fill(LinearGradient(
                colors: [Color(red: 0.55, green: 0.33, blue: 0.20), Color(red: 0.30, green: 0.17, blue: 0.10)],
                startPoint: .top, endPoint: .bottom))
            .frame(width: size, height: size)
            .overlay(
                Image(systemName: "cup.and.saucer.fill")
                    .font(.system(size: size * 0.5, weight: .medium))
                    .foregroundStyle(.white.opacity(0.95))
            )
            .accessibilityLabel("BB Tracker")
    }
}
