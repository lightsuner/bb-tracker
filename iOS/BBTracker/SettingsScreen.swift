import BBTrackerCore
import BBTrackerUI
import SwiftUI

/// Настройки: точки (добавить, изменить, удалить, порядок) и язык.
struct SettingsScreen: View {
    @EnvironmentObject private var store: PointStore
    @EnvironmentObject private var dashboard: Dashboard
    @Environment(\.dismiss) private var dismiss
    @State private var pendingDelete: CoffeePoint?
    @State private var errorMessage: UserError?
    /// Перерисовать при смене языка (тексты — из `L`).
    @Environment(\.appLanguage) private var language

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
                        Label(L.addPoint, systemImage: "plus")
                    }
                    .accessibilityIdentifier("addPoint")
                } header: {
                    Text(L.coffeePoints)
                } footer: {
                    Text(L.settingsFooter)
                }

                if let errorMessage {
                    ErrorMessageView(errorMessage)
                }

                Section {
                    LanguagePicker()
                }
            }
            .navigationTitle(L.settings)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { EditButton() }
                ToolbarItem(placement: .confirmationAction) {
                    Button(L.done) { dismiss() }.accessibilityIdentifier("doneButton")
                }
            }
            .confirmationDialog(
                L.deletePointQuestion(pendingDelete?.name ?? ""),
                isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }),
                titleVisibility: .visible
            ) {
                Button(L.deleteWithPassword, role: .destructive) {
                    guard let point = pendingDelete else { return }
                    do { try store.delete(point.id) } catch { errorMessage = UserError(error) }
                    pendingDelete = nil
                }
            } message: {
                Text(L.passwordWillBeDeleted)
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
                Text(L.thresholdShort(Money.eur(point.threshold)))
                Text(L.shareAndCoefficient(Money.percent(point.sharePercent), Money.coefficient(point.coefficient)))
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
    /// Перерисовать при смене языка (тексты — из `L`).
    @Environment(\.appLanguage) private var language

    var body: some View {
        Form {
            Section {
                TextField(L.pointName, text: $draft.name)
                    .accessibilityIdentifier("nameField")
                TextField(L.moMaLogin, text: $draft.username)
                    .textContentType(.username)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .accessibilityIdentifier("usernameField")
                SecureField(draft.isNew ? L.moMaPassword : L.moMaPasswordKeep, text: $draft.password)
                    .textContentType(.password)
                    .accessibilityIdentifier("passwordField")
            } header: {
                Text(L.moMaSignIn)
            }
            Section {
                LabeledContent(L.thresholdField) {
                    DecimalField(value: $draft.threshold)
                        .keyboardType(.decimalPad)
                        .multilineTextAlignment(.trailing)
                        .frame(minWidth: 80)
                        .accessibilityIdentifier("thresholdField")
                }
                LabeledContent(L.shareField) {
                    DecimalField(value: $draft.sharePercent)
                        .keyboardType(.decimalPad)
                        .multilineTextAlignment(.trailing)
                        .frame(minWidth: 80)
                        .accessibilityIdentifier("shareField")
                }
                LabeledContent(L.coefficientField) {
                    HStack {
                        DecimalField(value: $draft.coefficient)
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                            .frame(minWidth: 60)
                            .accessibilityIdentifier("coefficientField")
                        Stepper("", value: Binding(
                            get: { draft.coefficient ?? ProfitFormula.defaultProfitPerEuro },
                            set: { draft.coefficient = $0 }
                        ), in: ProfitFormula.coefficientRange, step: 0.01).labelsHidden()
                    }
                }
                NavigationLink {
                    ScrollView {
                        PointSettingsHelpView().padding()
                    }
                    .navigationTitle(L.thresholdAndCoefficient)
                    .navigationBarTitleDisplayMode(.inline)
                } label: {
                    Label(L.howToCalculate, systemImage: "questionmark.circle")
                }
                .accessibilityIdentifier("thresholdHelp")
            } footer: {
                Text(L.formNote(defaultCoefficient: Money.coefficient(ProfitFormula.defaultProfitPerEuro)))
            }
            if let error {
                ErrorMessageView(error)
                    .accessibilityIdentifier("formError")
            }
        }
        .navigationTitle(draft.isNew ? L.newPoint : (existing?.name ?? ""))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                if isChecking {
                    ProgressView()
                } else {
                    Button(draft.needsLoginCheck ? L.checkAndSave : L.save) {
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
