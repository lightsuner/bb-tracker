import BBBarCore
import BBBarUI
import SwiftUI

/// Настройки: точки (добавить, изменить, удалить, порядок) и коэффициент.
struct SettingsScreen: View {
    @EnvironmentObject private var store: PointStore
    @EnvironmentObject private var dashboard: Dashboard
    @Environment(\.dismiss) private var dismiss
    @State private var pendingDelete: CoffeePoint?
    @State private var errorMessage: UserError?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    ForEach(store.points) { point in
                        NavigationLink {
                            PointFormScreen(existing: point)
                        } label: {
                            row(point)
                        }
                        .accessibilityIdentifier("pointRow")
                    }
                    .onMove { store.move(from: $0, to: $1) }
                    .onDelete { offsets in pendingDelete = offsets.first.map { store.points[$0] } }
                    NavigationLink {
                        PointFormScreen(existing: nil)
                    } label: {
                        Label("Добавить точку", systemImage: "plus")
                    }
                    .accessibilityIdentifier("addPoint")
                } header: {
                    Text("Кофе-точки")
                } footer: {
                    Text("Пароли хранятся в Keychain этого iPhone. Точка: зелёная — вход прошёл, красная — отклонён, серая — не проверено.")
                }

                Section {
                    HStack {
                        Text("Коэффициент")
                        Spacer()
                        TextField("", value: $store.profitPerEuro, format: .number.precision(.fractionLength(2)))
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                            .frame(width: 70)
                            .accessibilityIdentifier("coefficient")
                        Stepper("", value: $store.profitPerEuro, in: 0.01...1, step: 0.01).labelsHidden()
                    }
                    Button("По умолчанию (\(Money.decimal2(ProfitFormula.defaultProfitPerEuro)))") {
                        store.profitPerEuro = ProfitFormula.defaultProfitPerEuro
                    }
                    .disabled(store.profitPerEuro == ProfitFormula.defaultProfitPerEuro)
                } header: {
                    Text("Прибыль")
                } footer: {
                    Text("Сколько прибыли точки даёт €1 выручки сверх порога. Общий для всех точек. Формула: (выручка за месяц − порог) × коэффициент × ваш %.")
                }

                if let errorMessage {
                    ErrorMessageView(errorMessage)
                }
            }
            .navigationTitle("Настройки")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { EditButton() }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Готово") { dismiss() }.accessibilityIdentifier("doneButton")
                }
            }
            .confirmationDialog(
                "Удалить точку «\(pendingDelete?.name ?? "")»?",
                isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }),
                titleVisibility: .visible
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

    private func row(_ point: CoffeePoint) -> some View {
        HStack(spacing: 10) {
            AuthDot(status: dashboard.authStatus(for: point))
            VStack(alignment: .leading) {
                Text(point.name)
                Text(point.username).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            VStack(alignment: .trailing) {
                Text("порог \(Money.eur(point.threshold))")
                Text("ваши \(Money.percent(point.sharePercent))")
            }
            .font(.caption.monospacedDigit())
            .foregroundStyle(.secondary)
        }
    }
}

/// Добавление и изменение точки. Сохраняет только после успешного входа в MoMa (`PointDraft`).
struct PointFormScreen: View {
    let existing: CoffeePoint?

    @EnvironmentObject private var store: PointStore
    @EnvironmentObject private var dashboard: Dashboard
    @Environment(\.dismiss) private var dismiss
    @State private var draft = PointDraft()
    @State private var isChecking = false
    @State private var error: UserError?
    @State private var loaded = false

    var body: some View {
        Form {
            Section {
                TextField("Название", text: $draft.name)
                    .accessibilityIdentifier("nameField")
                TextField("Логин MoMa", text: $draft.username)
                    .textContentType(.username)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .accessibilityIdentifier("usernameField")
                SecureField(draft.isNew ? "Пароль MoMa" : "Пароль MoMa (оставить прежний)", text: $draft.password)
                    .textContentType(.password)
                    .accessibilityIdentifier("passwordField")
            } header: {
                Text("Вход в MoMa")
            }
            Section {
                LabeledContent("Порог, € в месяц") {
                    TextField("", value: $draft.threshold, format: .number)
                        .keyboardType(.decimalPad)
                        .multilineTextAlignment(.trailing)
                        .frame(minWidth: 80)
                        .accessibilityIdentifier("thresholdField")
                }
                LabeledContent("Ваш % от прибыли точки") {
                    TextField("", value: $draft.sharePercent, format: .number)
                        .keyboardType(.decimalPad)
                        .multilineTextAlignment(.trailing)
                        .frame(minWidth: 80)
                        .accessibilityIdentifier("shareField")
                }
            } footer: {
                Text("Порог — месячная выручка, при которой прибыль точки = 0. Ниже порога ваша прибыль отрицательная.")
            }
            if let error {
                ErrorMessageView(error)
                    .accessibilityIdentifier("formError")
            }
        }
        .navigationTitle(draft.isNew ? "Новая точка" : (existing?.name ?? ""))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                if isChecking {
                    ProgressView()
                } else {
                    Button(draft.needsLoginCheck ? "Проверить и сохранить" : "Сохранить") {
                        Task { await save() }
                    }
                    .disabled(!draft.isValid)
                    .accessibilityIdentifier("saveButton")
                }
            }
        }
        .onAppear {
            guard !loaded else { return }
            loaded = true
            draft = PointDraft(existing: existing)
        }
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
