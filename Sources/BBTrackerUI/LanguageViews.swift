import BBTrackerCore
import SwiftUI

private struct AppLanguageKey: EnvironmentKey {
    static var defaultValue: AppLanguage { Localization.current }
}

extension EnvironmentValues {
    /// Язык интерфейса. Вид с текстами объявляет `@Environment(\.appLanguage)`, даже если не читает его:
    /// так SwiftUI перерисует его при смене языка, а тексты берутся из `L` на текущем языке.
    /// Состояние видов (открытые окна, листы, введённые поля) при этом сохраняется.
    public var appLanguage: AppLanguage {
        get { self[AppLanguageKey.self] }
        set { self[AppLanguageKey.self] = newValue }
    }
}

extension View {
    /// Корень окна или сцены: передать язык вниз и выбор языка — в настройки.
    public func appLanguage(_ settings: LanguageSettings) -> some View {
        environment(\.appLanguage, settings.language)
            .environmentObject(settings)
    }
}

/// Выбор языка: «Как в системе (…)», English, Русский. Для настроек Mac и iPhone.
public struct LanguagePicker: View {
    @EnvironmentObject private var settings: LanguageSettings
    @Environment(\.appLanguage) private var language

    public init() {}

    public var body: some View {
        Picker(L.language, selection: Binding(
            get: { settings.preference },
            set: { settings.setPreference($0) }
        )) {
            Text(L.systemLanguage(settings.systemLanguage.nativeName)).tag(AppLanguage?.none)
            ForEach(AppLanguage.allCases) { option in
                Text(option.nativeName).tag(AppLanguage?.some(option))
            }
        }
        .accessibilityIdentifier("languagePicker")
    }
}
