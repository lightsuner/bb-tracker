import BBBarCore
import BBBarUI
import SwiftUI

/// Главный экран: ваша доля за месяц и карточки точек. Потянуть вниз — обновить вручную.
struct RootView: View {
    @EnvironmentObject private var store: PointStore
    @EnvironmentObject private var dashboard: Dashboard
    @State private var showsSettings = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    summary
                    if store.points.isEmpty {
                        emptyState
                    } else {
                        ForEach(store.points) { point in
                            NavigationLink(value: point.id) {
                                PointCardView(point: point, state: dashboard.states[point.id], snapshot: dashboard.lastSnapshots[point.id])
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("pointCard")
                        }
                    }
                    footnote
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
            }
            .refreshable { await dashboard.refresh(manual: true) }
            .navigationTitle("BB Tracker")
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(for: UUID.self) { id in
                PointScreen(pointID: id)
            }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showsSettings = true } label: { Label("Настройки", systemImage: "gearshape") }
                        .accessibilityIdentifier("settingsButton")
                }
            }
            .sheet(isPresented: $showsSettings) {
                SettingsScreen()
            }
        }
    }

    private var summary: some View {
        VStack(alignment: .leading, spacing: 2) {
            ProfitTitleView(font: .headline)
            Text(dashboard.totalShare.map(Money.eurCentsPlain) ?? "—")
                .font(.system(size: 40, weight: .semibold, design: .rounded).monospacedDigit())
                .foregroundStyle(Money.color(dashboard.totalShare ?? 0, scale: dashboard.totalScale))
                .accessibilityIdentifier("totalShare")
            HStack(spacing: 6) {
                if dashboard.isRefreshing {
                    Text("Обновляю…")
                } else if let last = dashboard.lastRefresh {
                    Text("по всем точкам, обновлено \(last.formatted(date: .omitted, time: .shortened))")
                } else {
                    Text("по всем точкам")
                }
                if dashboard.isMock {
                    Text("тестовые данные")
                        .padding(.horizontal, 6).padding(.vertical, 1)
                        .background(.orange.opacity(0.25), in: Capsule())
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        .padding(.bottom, 4)
    }

    private var emptyState: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Точек пока нет.")
            Button("Добавить точку") { showsSettings = true }
                .buttonStyle(.borderedProminent)
                .accessibilityIdentifier("addFirstPoint")
        }
        .padding(.vertical, 20)
    }

    private var footnote: some View {
        let rates = dashboard.ratesNote.map { " \($0)." } ?? ""
        return Text("Прибыль точки = (выручка по картам за месяц − порог) × коэффициент точки; ваша прибыль = прибыль точки × ваш %."
             + rates + " Чашки — число продаж по картам.")
            .font(.caption2)
            .foregroundStyle(.secondary)
            .padding(.top, 4)
    }
}

/// Экран точки: подробности и периоды.
struct PointScreen: View {
    let pointID: UUID
    @EnvironmentObject private var store: PointStore
    @EnvironmentObject private var dashboard: Dashboard

    var body: some View {
        ScrollView {
            if let point = store.points.first(where: { $0.id == pointID }) {
                PointDetailView(
                    point: point,
                    state: dashboard.states[point.id],
                    snapshot: dashboard.lastSnapshots[point.id],
                    auth: dashboard.authStatus(for: point)
                )
                .padding(16)
                .navigationTitle(point.name)
            } else {
                Text("Точка удалена").foregroundStyle(.secondary).padding()
            }
        }
        .refreshable { await dashboard.refresh(manual: true) }
        .navigationBarTitleDisplayMode(.inline)
    }
}
