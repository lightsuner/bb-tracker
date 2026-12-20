import BBTrackerCore
import SwiftUI

/// Содержимое виджета iPhone «Ваша прибыль». Здесь, а не в расширении, чтобы рисовать в тестах.
/// Маленький (пол-ширины): месяц, итог, время; если в плюсе не все точки — дробь `7/11` рядом с «ваша прибыль».
/// Средний (вся ширина): месяц, итог, время + до трёх точек.
/// Под итогом — прогноз на конец месяца (в маленьком — с диапазоном вместо времени), у точек — прогноз в конце полосы.
/// Кольцо (экран блокировки): итог и какая часть прогноза уже набрана.
public struct SummaryWidgetView: View {
    public enum Size: Sendable { case small, medium, circular }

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
            case .circular:
                ForecastRing(total: summary.total, forecast: summary.totalForecast)
            }
        } else if size == .circular {
            ForecastRing(total: nil, forecast: nil)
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
            if let forecast = summary.totalForecast {
                forecastBlock(forecast, summary: summary, stale: stale)
            } else {
                Text(updatedText(summary, stale: stale))
                    .font(.caption2)
                    .foregroundStyle(stale ? Palette.negativeText : .secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    /// «прогноз на месяц / ≈ +770 € / от +640 до +900 €». В среднем и в устаревшей сводке
    /// вместо диапазона — время обновления.
    private func forecastBlock(_ forecast: ProfitForecast, summary: SharedSummary, stale: Bool) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(L.forecastForMonth)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(L.approximately(Money.signedEur(forecast.share)))
                .font(.system(size: 15, weight: .semibold, design: .rounded).monospacedDigit())
                .foregroundStyle(stale ? Color.secondary : Money.color(forecast.share, scale: summary.totalScale))
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .privacySensitive()
            Group {
                if size == .small && !stale {
                    Text(L.forecastRange(Money.signedEur(forecast.low), Money.signedEur(forecast.high)))
                        .foregroundStyle(.secondary)
                        .privacySensitive()
                } else {
                    Text(updatedText(summary, stale: stale))
                        .foregroundStyle(stale ? Palette.negativeText : .secondary)
                }
            }
            .font(.system(size: 10).monospacedDigit())
            .lineLimit(1)
            .minimumScaleFactor(0.7)
        }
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
                    HStack(spacing: 6) {
                        ThresholdBar(revenue: point.revenue, threshold: point.threshold, height: 3,
                                     forecastRevenue: point.forecast?.revenue)
                        if let forecast = point.forecast {
                            Text(L.approximately(Money.signedEur(forecast.share)))
                                .font(.caption2.monospacedDigit().weight(.semibold))
                                .foregroundStyle(Money.color(forecast.share, scale: point.scale))
                                .lineLimit(1)
                                .fixedSize()
                                .privacySensitive()
                        }
                    }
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

/// Кольцо на экране блокировки: итог по центру, «из 770» под ним, дуга — какая часть прогноза уже набрана.
/// Одним цветом: iOS сама красит виджеты экрана блокировки.
struct ForecastRing: View {
    let total: Double?
    let forecast: ProfitForecast?
    @Environment(\.appLanguage) private var language

    private var progress: Double {
        guard let total, let share = forecast?.share, share > 0 else { return 0 }
        return min(max(total / share, 0), 1)
    }

    var body: some View {
        ZStack {
            Circle().fill(Color.primary.opacity(0.12))
            Circle().stroke(Color.primary.opacity(0.25), lineWidth: 4.5).padding(3)
            Circle()
                .trim(from: 0, to: progress)
                .stroke(Color.primary, style: StrokeStyle(lineWidth: 4.5, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .padding(3)
            VStack(spacing: 0) {
                Text(total.map { Money.eur($0) } ?? "—")
                    .font(.system(size: 14, weight: .bold, design: .rounded).monospacedDigit())
                    .privacySensitive()
                if let forecast {
                    Text(L.outOf(Money.eur(forecast.share)))
                        .font(.system(size: 9, weight: .medium).monospacedDigit())
                        .opacity(0.8)
                        .privacySensitive()
                }
            }
            .lineLimit(1)
            .minimumScaleFactor(0.5)
            .padding(.horizontal, 10)
        }
        .accessibilityElement(children: .combine)
    }
}

extension SharedSummary {
    /// Пример для заставки виджета (галерея виджетов, пока данных нет).
    public static var example: SharedSummary {
        let scale = MoneyScale.point(threshold: 10_600, sharePercent: 8)
        func point(_ name: String, _ profit: Double, _ revenue: Double, _ forecast: Double) -> Point {
            Point(id: UUID(), name: name, profit: profit, scale: scale, revenue: revenue, threshold: 10_600,
                  todayRevenue: 320, todayCups: 120, hasError: false,
                  forecast: ProfitForecast(revenue: revenue * 1.6, share: forecast, shareSpread: 50))
        }
        return SharedSummary(
            total: 245.3,
            totalScale: MoneyScale(min: -1_815, max: 3_600),
            points: [point("Riverside-1", 120.05, 12_900, 370), point("Riverside-2", 171.68, 13_900, 450),
                     point("Hilltop-1", -46.43, 9_200, 120)],
            pointCount: 3,
            updatedAt: Date(),
            totalForecast: ProfitForecast(revenue: 57_600, share: 940, shareSpread: 90)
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
