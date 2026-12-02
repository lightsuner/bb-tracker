#if os(macOS)
import BBBarCore
import BBBarUI
import SwiftUI

/// Полноценное окно с расширенной информацией по точкам.
/// Компактное: при ширине окна по умолчанию три точки помещаются в ряд.
struct MainWindowView: View {
    static let windowID = "main"
    static let defaultSize = CGSize(width: 1040, height: 600)

    @EnvironmentObject private var store: PointStore
    @EnvironmentObject private var dashboard: Dashboard
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Group {
            if SnapshotExporter.isActive {
                content.frame(width: Self.defaultSize.width)
            } else {
                ScrollView { content }
            }
        }
        .frame(minWidth: 360, minHeight: 300)
        .toolbar {
            ToolbarItem {
                Button {
                    Task { await dashboard.refresh() }
                } label: { Label("Обновить", systemImage: "arrow.clockwise") }
                    .disabled(dashboard.isRefreshing)
            }
            ToolbarItem {
                Button {
                    WindowPresenter.present(SettingsView.windowID, using: openWindow)
                } label: { Label("Настройки", systemImage: "gearshape") }
            }
        }
        .tracksDockVisibility()
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 12) {
            summary
            if store.points.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Точек пока нет.")
                    Button("Добавить точку…") { WindowPresenter.present(SettingsView.windowID, using: openWindow) }
                }
            } else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 300), spacing: 12, alignment: .top)], spacing: 12) {
                    ForEach(store.points) { point in
                        PointDetailView(
                            point: point,
                            state: dashboard.states[point.id],
                            snapshot: dashboard.lastSnapshots[point.id],
                            auth: dashboard.authStatus(for: point)
                        )
                    }
                }
            }
            footnote
        }
        .padding(16)
    }

    private var summary: some View {
        HStack(alignment: .firstTextBaseline) {
            ProfitTitleView(font: .title3.bold())
            Text("по всем точкам, на сейчас").foregroundStyle(.secondary)
            Spacer()
            if dashboard.isRefreshing {
                Text("Обновляю…").font(.caption).foregroundStyle(.secondary)
            } else if let last = dashboard.lastRefresh {
                Text("обновлено \(last.formatted(date: .omitted, time: .shortened))").font(.caption).foregroundStyle(.secondary)
            }
            Text(dashboard.totalShare.map(Money.eurCentsPlain) ?? "—")
                .font(.system(size: 26, weight: .semibold, design: .rounded).monospacedDigit())
                .foregroundStyle(Money.color(dashboard.totalShare ?? 0, scale: dashboard.totalScale))
        }
    }

    private var footnote: some View {
        let rates = dashboard.ratesNote.map { " \($0)." } ?? ""
        return Text("Прибыль точки = (выручка по картам за месяц − порог) × коэффициент точки; ваша прибыль = прибыль точки × ваш %. Коэффициент и порог — в настройках точки."
             + rates + " Чашки — число продаж по картам.")
            .font(.caption2)
            .foregroundStyle(.secondary)
    }
}
#endif
