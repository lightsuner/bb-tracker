import Foundation
import os

/// Язык интерфейса. Тексты — в каталогах `*Strings.swift` (`L`, `Phrase`), английский — запасной.
/// Новый язык: добавить случай сюда и поле в `Phrase` — компилятор покажет все тексты без перевода.
public enum AppLanguage: String, CaseIterable, Codable, Sendable, Identifiable {
    case en, ru

    public static let fallback: AppLanguage = .en

    public var id: String { rawValue }

    /// Язык системы: первый поддерживаемый из предпочитаемых языков, иначе английский.
    public static func system(preferred: [String] = Locale.preferredLanguages) -> AppLanguage {
        for identifier in preferred {
            let code = Locale(identifier: identifier).language.languageCode?.identifier ?? String(identifier.prefix(2))
            if let language = AppLanguage(rawValue: code.lowercased()) { return language }
        }
        return fallback
    }

    /// Выбранный язык (`nil` — как в системе).
    public static func resolve(preference: AppLanguage?, preferred: [String] = Locale.preferredLanguages) -> AppLanguage {
        preference ?? system(preferred: preferred)
    }

    /// Для дат с названиями месяцев: язык приложения, регион — системный.
    public var dateLocale: Locale {
        guard let region = Locale.current.region?.identifier else { return Locale(identifier: rawValue) }
        return Locale(identifier: "\(rawValue)_\(region)")
    }
}

/// Текст на всех языках интерфейса. Хранится целиком, а язык выбирается при показе: ошибка,
/// созданная до смены языка, показывается уже на новом.
public struct Phrase: Equatable, Hashable, Codable, Sendable {
    public var en: String
    public var ru: String

    public init(en: String, ru: String) {
        self.en = en
        self.ru = ru
    }

    /// Один текст для всех языков (имена, ответы системы).
    public init(verbatim text: String) {
        self.init(en: text, ru: text)
    }

    public func callAsFunction(_ language: AppLanguage = Localization.current) -> String {
        switch language {
        case .en: return en
        case .ru: return ru
        }
    }

    /// Склейка по языкам: «текст» + « продолжение».
    public static func + (lhs: Phrase, rhs: Phrase) -> Phrase {
        Phrase(en: lhs.en + rhs.en, ru: lhs.ru + rhs.ru)
    }
}

/// Текущий язык интерфейса для всего процесса. Задаёт его `LanguageSettings` (в виджете — `WidgetSettings`).
/// Тесты задают свой язык через `Localization.$override` (не меняя общий), поэтому идут параллельно.
public enum Localization {
    private static let selected = OSAllocatedUnfairLock(initialState: AppLanguage.system())

    /// Язык для текущей задачи и её дочерних задач (тесты).
    @TaskLocal public static var override: AppLanguage?

    public static var current: AppLanguage {
        override ?? selected.withLock { $0 }
    }

    public static func select(_ language: AppLanguage) {
        selected.withLock { $0 = language }
    }
}

/// Каталог текстов интерфейса. Тексты каждого модуля — в его `Strings.swift` (`extension L`).
public enum L {
    /// Текст на текущем языке.
    public static func tr(en: String, ru: String) -> String {
        Phrase(en: en, ru: ru)()
    }
}

/// Выбор языка в настройках. `preference == nil` — язык системы (если он не английский и не русский —
/// английский). Хранится в `UserDefaults` (в тестовых режимах — в их отдельных настройках).
@MainActor
public final class LanguageSettings: ObservableObject {
    public static let defaultsKey = "appLanguage"

    /// Выбор пользователя; `nil` — как в системе.
    @Published public private(set) var preference: AppLanguage?
    /// Язык, на котором сейчас интерфейс.
    @Published public private(set) var language: AppLanguage

    private let defaults: UserDefaults
    private let forced: AppLanguage?
    private let preferred: () -> [String]
    private let apply: @MainActor (AppLanguage) -> Void
    private var localeObserver: NSObjectProtocol?

    /// `forced` — язык из `BBTRACKER_LANGUAGE` (тестовые режимы, снимки экрана): настройку он не меняет.
    /// `apply` — куда передать язык (по умолчанию — всему процессу; в тестах — никуда).
    public init(
        defaults: UserDefaults = .standard,
        forced: AppLanguage? = nil,
        preferred: @escaping () -> [String] = { Locale.preferredLanguages },
        apply: @escaping @MainActor (AppLanguage) -> Void = Localization.select
    ) {
        self.defaults = defaults
        self.forced = forced
        self.preferred = preferred
        self.apply = apply
        let preference = defaults.string(forKey: Self.defaultsKey).flatMap(AppLanguage.init(rawValue:))
        self.preference = preference
        let language = forced ?? AppLanguage.resolve(preference: preference, preferred: preferred())
        self.language = language
        apply(language)
        // Сменили язык системы, а в настройках «как в системе» — переключаемся.
        localeObserver = NotificationCenter.default.addObserver(
            forName: NSLocale.currentLocaleDidChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.update() }
        }
    }

    deinit {
        if let localeObserver { NotificationCenter.default.removeObserver(localeObserver) }
    }

    public func setPreference(_ preference: AppLanguage?) {
        if let preference {
            defaults.set(preference.rawValue, forKey: Self.defaultsKey)
        } else {
            defaults.removeObject(forKey: Self.defaultsKey)
        }
        if preference != self.preference { self.preference = preference }
        update()
    }

    private func update() {
        let new = forced ?? AppLanguage.resolve(preference: preference, preferred: preferred())
        // Сначала язык процесса, потом публикация: интерфейс перерисуется уже с новыми текстами.
        apply(new)
        if new != language { language = new }
    }

    /// Язык системы — для подписи «Как в системе (English)».
    public var systemLanguage: AppLanguage { AppLanguage.system(preferred: preferred()) }
}
