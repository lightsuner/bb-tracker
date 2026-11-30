import MomaCore
import SwiftUI

struct SettingsView: View {
    static let windowID = "settings"

    @EnvironmentObject private var store: PointStore
    @EnvironmentObject private var dashboard: Dashboard
    @EnvironmentObject private var launchAtLogin: LaunchAtLogin
    @State private var editing: CoffeePoint?
    @State private var isAdding = false
    @State private var pendingDelete: CoffeePoint?
    @State private var errorMessage: String?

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
                Button("По умолчанию (\(ProfitFormula.text(ProfitFormula.defaultProfitPerEuro)))") {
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
                Text(error).font(.caption).foregroundStyle(.red)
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
                    Text(errorMessage).foregroundStyle(.red).font(.caption)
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
                do { try store.delete(point.id) } catch { errorMessage = error.localizedDescription }
                pendingDelete = nil
            }
        } message: {
            Text("Пароль будет удалён из Keychain.")
        }
    }
}

/// Форма добавления и изменения точки. Сохраняет только после успешного входа в MOMA.
struct PointFormView: View {
    let existing: CoffeePoint?

    @EnvironmentObject private var store: PointStore
    @Environment(\.dismiss) private var dismiss

    @State private var name = ""
    @State private var username = ""
    @State private var password = ""
    @State private var threshold = ProfitFormula.defaultThreshold
    @State private var sharePercent: Double?
    @State private var isChecking = false
    @State private var error: String?

    private var isNew: Bool { existing == nil }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(isNew ? "Новая точка" : "Точка «\(existing?.name ?? "")»").font(.title3.bold())

            Form {
                TextField("Название", text: $name)
                TextField("Логин MOMA", text: $username)
                    .textContentType(.username)
                SecureField("Пароль MOMA", text: $password, prompt: Text(isNew ? "" : "оставить прежний"))
                    .textContentType(.password)
                TextField("Порог, € в месяц", value: $threshold, format: .number)
                TextField("Ваша доля, %", value: $sharePercent, format: .number)
            }

            Text("Порог — месячная выручка, при которой прибыль точки = 0. Ниже порога ваша доля отрицательная.")
                .font(.caption)
                .foregroundStyle(.secondary)

            if let error {
                Text(error).font(.callout).foregroundStyle(.red).textSelection(.enabled)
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
                        Text(needsLoginCheck ? "Проверить вход и сохранить" : "Сохранить")
                    }
                }
                .keyboardShortcut(.defaultAction)
                .disabled(!isValid || isChecking)
            }
        }
        .padding(20)
        .frame(width: 440)
        .onAppear {
            guard let existing else { return }
            name = existing.name
            username = existing.username
            threshold = existing.threshold
            sharePercent = existing.sharePercent
        }
    }

    private var trimmedName: String { name.trimmingCharacters(in: .whitespaces) }
    private var trimmedUser: String { username.trimmingCharacters(in: .whitespaces) }

    private var isValid: Bool {
        !trimmedName.isEmpty && !trimmedUser.isEmpty && (!isNew || !password.isEmpty)
            && threshold >= 0 && sharePercent.map { (0...100).contains($0) } == true
    }

    /// Вход проверяем для новой точки и при смене логина или пароля.
    private var needsLoginCheck: Bool {
        isNew || !password.isEmpty || trimmedUser != existing?.username
    }

    private func save() async {
        error = nil
        isChecking = true
        defer { isChecking = false }

        let point = CoffeePoint(
            id: existing?.id ?? UUID(),
            name: trimmedName,
            username: trimmedUser,
            threshold: threshold,
            sharePercent: sharePercent ?? 0
        )
        do {
            if needsLoginCheck {
                let pass = password.isEmpty ? (try store.password(for: point.id) ?? "") : password
                try await MomaClient(username: point.username, password: pass).signIn()
            }
            try store.upsert(point, password: password.isEmpty ? nil : password)
            password = ""
            dismiss()
        } catch {
            self.error = error.localizedDescription
        }
    }
}
