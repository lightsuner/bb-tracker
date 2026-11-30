import BBBarCore
import BBBarUI
import SwiftUI
import WidgetKit

/// Виджет «Ваша прибыль» на домашнем экране: пол-ширины (маленький) и вся ширина (средний).
/// Примерно раз в 30 минут сам обновляет данные из MoMa (`WidgetUpdater`), а приложение
/// перезагружает виджет после каждого своего обновления (`SharedSummaryStore`, общая запись Keychain).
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
        Task { @MainActor in
            let summary = await WidgetUpdater.update()
            let now = Date()
            // Следующее обновление — через 30 минут (iOS может отложить; заодно сменится месяц и «устарело»).
            completion(Timeline(entries: [SummaryEntry(date: now, summary: summary)],
                                policy: .after(now.addingTimeInterval(WidgetRefresh.reloadInterval))))
        }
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
        .description("Прибыль за текущий месяц по всем точкам. Обновляется сам примерно раз в 30 минут.")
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
