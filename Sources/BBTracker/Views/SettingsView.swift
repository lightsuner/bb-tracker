#if os(macOS)
import BBTrackerCore
import BBTrackerUI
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
    /// Перерисовать при смене языка (тексты — из `L`).
    @Environment(\.appLanguage) private var language

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(L.coffeePoints).font(.title2.bold())
            Text(L.settingsIntro)
                .font(.callout)
                .foregroundStyle(.secondary)

            Toggle(L.launchAtLogin, isOn: Binding(
                get: { launchAtLogin.isEnabled || launchAtLogin.needsApproval },
                set: { launchAtLogin.set($0) }
            ))
            if launchAtLogin.needsApproval {
                HStack {
                    Text(L.launchAtLoginNeedsApproval).font(.caption).foregroundStyle(.orange)
                    Button(L.openSystemSettings) { launchAtLogin.openLoginItemsSettings() }.controlSize(.small)
                }
            }
            if let error = launchAtLogin.lastError {
                ErrorMessageView(error)
            }
            LanguagePicker()
                .fixedSize()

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
                            Text(L.thresholdShort(Money.eur(point.threshold)))
                            Text(L.shareAndCoefficient(Money.percent(point.sharePercent), Money.coefficient(point.coefficient)))
                        }
                        .font(.callout.monospacedDigit())
                        .foregroundStyle(.secondary)
                        Button(L.edit) { editing = point }
                        Button(role: .destructive) { pendingDelete = point } label: { Image(systemName: "trash") }
                            .buttonStyle(.borderless)
                            .help(L.deletePoint)
                    }
                    .padding(.vertical, 4)
                }
                .onMove { store.move(from: $0, to: $1) }
            }
            .frame(minHeight: 220)

            HStack(spacing: 14) {
                Label(L.legendSignedIn, systemImage: "circle.fill").foregroundStyle(Palette.positiveFill)
                Label(L.legendRejected, systemImage: "circle.fill").foregroundStyle(Palette.negativeText)
                Label(L.legendUnknown, systemImage: "circle.fill").foregroundStyle(.gray)
            }
            .font(.caption)
            .labelStyle(.titleAndIcon)

            HStack {
                Button {
                    isAdding = true
                } label: { Label(L.addPoint, systemImage: "plus") }
                Spacer()
                if let errorMessage {
                    ErrorMessageView(errorMessage)
                }
            }
        }
        .padding(20)
        .frame(width: 560)
        .navigationTitle(L.settingsWindowTitle)
        .tracksDockVisibility()
        .onAppear { launchAtLogin.refresh() }
        .sheet(isPresented: $isAdding) {
            PointFormView(existing: nil)
        }
        .sheet(item: $editing) { point in
            PointFormView(existing: point)
        }
        .confirmationDialog(
            L.deletePointQuestion(pendingDelete?.name ?? ""),
            isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } })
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

/// Форма добавления и изменения точки. Сохраняет только после успешного входа в MoMa (`PointDraft`).
struct PointFormView: View {
    let existing: CoffeePoint?

    @EnvironmentObject private var store: PointStore
    @EnvironmentObject private var dashboard: Dashboard
    @Environment(\.dismiss) private var dismiss

    @State private var draft = PointDraft()
    @State private var isChecking = false
    @State private var error: UserError?
    @State private var showsHelp = false
    /// Перерисовать при смене языка (тексты — из `L`).
    @Environment(\.appLanguage) private var language

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(draft.isNew ? L.newPoint : L.pointTitle(existing?.name ?? "")).font(.title3.bold())

            Form {
                TextField(L.pointName, text: $draft.name)
                TextField(L.moMaLogin, text: $draft.username)
                    .textContentType(.username)
                SecureField(L.moMaPassword, text: $draft.password, prompt: Text(draft.isNew ? "" : L.keepCurrentPassword))
                    .textContentType(.password)
                DecimalField(L.thresholdField, value: $draft.threshold)
                DecimalField(L.shareField, value: $draft.sharePercent)
                HStack {
                    DecimalField(L.coefficientField, value: $draft.coefficient)
                    Stepper("", value: Binding(
                        get: { draft.coefficient ?? ProfitFormula.defaultProfitPerEuro },
                        set: { draft.coefficient = $0 }
                    ), in: ProfitFormula.coefficientRange, step: 0.01).labelsHidden()
                }
            }

            HStack(alignment: .firstTextBaseline) {
                Text(L.formNote(defaultCoefficient: Money.coefficient(ProfitFormula.defaultProfitPerEuro)))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Button(L.howToCalculate) { showsHelp.toggle() }
                    .buttonStyle(.link)
                    .font(.caption)
                    .popover(isPresented: $showsHelp, arrowEdge: .bottom) {
                        ScrollView {
                            PointSettingsHelpView().padding(16)
                        }
                        .frame(width: 420, height: 520)
                    }
            }

            if let error {
                ErrorMessageView(error)
            }

            HStack {
                Spacer()
                Button(L.cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button {
                    Task { await save() }
                } label: {
                    if isChecking {
                        ProgressView().controlSize(.small)
                    } else {
                        Text(draft.needsLoginCheck ? L.checkSignInAndSave : L.save)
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
