#if os(macOS)
import BBBarCore
import BBBarUI
import SwiftUI

struct SettingsView: View {
    static let windowID = "settings"

    @EnvironmentObject private var store: PointStore
    @EnvironmentObject private var dashboard: Dashboard
    @EnvironmentObject private var launchAtLogin: LaunchAtLogin
    @State private var editing: CoffeePoint?
    @State private var isAdding = false
    @State private var pendingDelete: CoffeePoint?
    @State private var errorMessage: UserError?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Кофе-точки").font(.title2.bold())
            Text("Пароли хранятся в Keychain этого Mac. Формула: (выручка за месяц − порог) × коэффициент × ваш %.")
                .font(.callout)
                .foregroundStyle(.secondary)

            HStack(spacing: 8) {
                Text("Коэффициент прибыли")
                TextField("", value: $store.profitPerEuro, format: .number.precision(.fractionLength(2)))
                    .frame(width: 70)
                    .multilineTextAlignment(.trailing)
                Stepper("", value: $store.profitPerEuro, in: 0.01...1, step: 0.01).labelsHidden()
                Button("По умолчанию (\(Money.decimal2(ProfitFormula.defaultProfitPerEuro)))") {
                    store.profitPerEuro = ProfitFormula.defaultProfitPerEuro
                }
                .disabled(store.profitPerEuro == ProfitFormula.defaultProfitPerEuro)
            }
            Text("Сколько прибыли точки даёт €1 выручки сверх порога. Общий для всех точек.")
                .font(.caption)
                .foregroundStyle(.secondary)

            Toggle("Запускать BBBar при входе в систему", isOn: Binding(
                get: { launchAtLogin.isEnabled || launchAtLogin.needsApproval },
                set: { launchAtLogin.set($0) }
            ))
            if launchAtLogin.needsApproval {
                HStack {
                    Text("macOS ждёт подтверждения в «Объектах входа».").font(.caption).foregroundStyle(.orange)
                    Button("Открыть настройки") { launchAtLogin.openLoginItemsSettings() }.controlSize(.small)
                }
            }
            if let error = launchAtLogin.lastError {
                ErrorMessageView(error)
            }

            List {
                ForEach(store.points) { point in
                    HStack {
                        AuthDot(status: dashboard.authStatus(for: point))
                        VStack(alignment: .leading) {
                            Text(point.name).font(.headline)
                            Text(point.username).font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        VStack(alignment: .trailing) {
                            Text("порог \(Money.eur(point.threshold))")
                            Text("ваши \(Money.percent(point.sharePercent))")
                        }
                        .font(.callout.monospacedDigit())
                        .foregroundStyle(.secondary)
                        Button("Изменить") { editing = point }
                        Button(role: .destructive) { pendingDelete = point } label: { Image(systemName: "trash") }
                            .buttonStyle(.borderless)
                            .help("Удалить точку")
                    }
                    .padding(.vertical, 4)
                }
                .onMove { store.move(from: $0, to: $1) }
            }
            .frame(minHeight: 220)

            HStack(spacing: 14) {
                Label("вход прошёл", systemImage: "circle.fill").foregroundStyle(Palette.positiveFill)
                Label("вход отклонён", systemImage: "circle.fill").foregroundStyle(Palette.negativeText)
                Label("нет логина/пароля или не проверено", systemImage: "circle.fill").foregroundStyle(.gray)
            }
            .font(.caption)
            .labelStyle(.titleAndIcon)

            HStack {
                Button {
                    isAdding = true
                } label: { Label("Добавить точку", systemImage: "plus") }
                Spacer()
                if let errorMessage {
                    ErrorMessageView(errorMessage)
                }
            }
        }
        .padding(20)
        .frame(width: 560)
        .tracksDockVisibility()
        .onAppear { launchAtLogin.refresh() }
        .sheet(isPresented: $isAdding) {
            PointFormView(existing: nil)
        }
        .sheet(item: $editing) { point in
            PointFormView(existing: point)
        }
        .confirmationDialog(
            "Удалить точку «\(pendingDelete?.name ?? "")»?",
            isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } })
        ) {
            Button("Удалить вместе с паролем", role: .destructive) {
                guard let point = pendingDelete else { return }
                do { try store.delete(point.id) } catch { errorMessage = UserError(error) }
                pendingDelete = nil
            }
        } message: {
            Text("Пароль будет удалён из Keychain.")
        }
    }
}

/// Форма добавления и изменения точки. Сохраняет только после успешного входа в MoMa (`PointDraft`).
struct PointFormView: View {
    let existing: CoffeePoint?

    @EnvironmentObject private var store: PointStore
    @EnvironmentObject private var dashboard: Dashboard
    @Environment(\.dismiss) private var dismiss

    @State private var draft = PointDraft()
    @State private var isChecking = false
    @State private var error: UserError?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(draft.isNew ? "Новая точка" : "Точка «\(existing?.name ?? "")»").font(.title3.bold())

            Form {
                TextField("Название", text: $draft.name)
                TextField("Логин MoMa", text: $draft.username)
                    .textContentType(.username)
                SecureField("Пароль MoMa", text: $draft.password, prompt: Text(draft.isNew ? "" : "оставить прежний"))
                    .textContentType(.password)
                TextField("Порог, € в месяц", value: $draft.threshold, format: .number)
                TextField("Ваш % от прибыли точки", value: $draft.sharePercent, format: .number)
            }

            Text("Порог — месячная выручка, при которой прибыль точки = 0. Ниже порога ваша прибыль отрицательная.")
                .font(.caption)
                .foregroundStyle(.secondary)

            if let error {
                ErrorMessageView(error)
            }

            HStack {
                Spacer()
                Button("Отмена") { dismiss() }.keyboardShortcut(.cancelAction)
                Button {
                    Task { await save() }
                } label: {
                    if isChecking {
                        ProgressView().controlSize(.small)
                    } else {
                        Text(draft.needsLoginCheck ? "Проверить вход и сохранить" : "Сохранить")
                    }
                }
                .keyboardShortcut(.defaultAction)
                .disabled(!draft.isValid || isChecking)
            }
        }
        .padding(20)
        .frame(width: 440)
        .onAppear { draft = PointDraft(existing: existing) }
    }

    private func save() async {
        error = nil
        isChecking = true
        defer { isChecking = false }
        do {
            let signIn = dashboard.isMock ? nil : PointDraft.moMaSignIn(baseURL: dashboard.configuration.baseURL)
            try await draft.save(to: store, signIn: signIn)
            draft.password = ""
            dismiss()
        } catch {
            self.error = UserError(error)
        }
    }
}
#endif
