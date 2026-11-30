import BBBarCore
import BBBarUI
import SwiftUI
import WidgetKit

/// Виджет «Ваша прибыль» на домашнем экране: пол-ширины (маленький) и вся ширина (средний).
/// Сам в сеть не ходит и паролей не видит: показывает сводку, которую сохранило приложение
/// (`SharedSummaryStore`, общая запись Keychain). Приложение перезагружает виджет после каждого обновления.
@main
struct BBBarWidgets: WidgetBundle {
    var body: some Widget {
        SummaryWidget()
    }
}

struct SummaryEntry: TimelineEntry {
    let date: Date
    let summary: SharedSummary?
}

struct SummaryProvider: TimelineProvider {
    func placeholder(in context: Context) -> SummaryEntry {
        SummaryEntry(date: Date(), summary: .example)
    }

    func getSnapshot(in context: Context, completion: @escaping (SummaryEntry) -> Void) {
        let saved = SharedSummaryStore.shared()?.load()
        completion(SummaryEntry(date: Date(), summary: saved ?? (context.isPreview ? .example : nil)))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<SummaryEntry>) -> Void) {
        let now = Date()
        let entry = SummaryEntry(date: now, summary: SharedSummaryStore.shared()?.load())
        // Перерисовка раз в 30 минут — чтобы вовремя показать «устарело» и сменить месяц.
        completion(Timeline(entries: [entry], policy: .after(now.addingTimeInterval(30 * 60))))
    }
}

struct SummaryWidget: Widget {
    static let kind = "BBBarSummary"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: Self.kind, provider: SummaryProvider()) { entry in
            SummaryWidgetEntryView(entry: entry)
                .containerBackground(.background, for: .widget)
        }
        .configurationDisplayName("Ваша прибыль")
        .description("Прибыль за текущий месяц по всем точкам. Обновляется при открытии BB Tracker и в фоне.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

struct SummaryWidgetEntryView: View {
    let entry: SummaryEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        SummaryWidgetView(summary: entry.summary, size: family == .systemMedium ? .medium : .small, now: entry.date)
    }
}
