import Foundation
import Testing
@testable import BBTrackerCore

@Suite("Язык интерфейса")
struct LocalizationTests {
    @Test("Язык системы: первый русский или английский из предпочитаемых, иначе английский", arguments: [
        (["ru-PL"], AppLanguage.ru), (["pl-PL", "ru-RU", "en-US"], .ru), (["en-GB", "ru"], .en),
        (["pl-PL"], .en), (["uk-UA", "de-DE"], .en), ([], .en), (["zh-Hans-CN", "ru"], .ru),
    ])
    func system(preferred: [String], expected: AppLanguage) {
        #expect(AppLanguage.system(preferred: preferred) == expected)
    }

    @Test("Выбор в настройках важнее системы; nil — как в системе")
    func resolve() {
        #expect(AppLanguage.resolve(preference: .en, preferred: ["ru"]) == .en)
        #expect(AppLanguage.resolve(preference: .ru, preferred: ["en"]) == .ru)
        #expect(AppLanguage.resolve(preference: nil, preferred: ["ru"]) == .ru)
        #expect(AppLanguage.resolve(preference: nil, preferred: ["fr"]) == .en)
    }

    func defaults() -> UserDefaults {
        let name = "tests-language-\(UUID().uuidString)"
        let d = UserDefaults(suiteName: name)!
        d.removePersistentDomain(forName: name)
        return d
    }

    @Test("Настройка: по умолчанию язык системы, выбор сохраняется, «как в системе» его стирает")
    @MainActor func settings() {
        let d = defaults()
        let applied = Applied()
        let settings = LanguageSettings(defaults: d, preferred: { ["ru-PL"] }, apply: applied.record)
        #expect(settings.preference == nil)
        #expect(settings.language == .ru)
        #expect(settings.systemLanguage == .ru)
        #expect(applied.values == [.ru])

        settings.setPreference(.en)
        #expect(settings.language == .en)
        #expect(d.string(forKey: LanguageSettings.defaultsKey) == "en")
        #expect(applied.values.last == .en)

        // Перезапуск: выбор прочитан из настроек.
        let relaunched = LanguageSettings(defaults: d, preferred: { ["ru-PL"] }, apply: { _ in })
        #expect(relaunched.preference == .en && relaunched.language == .en)

        settings.setPreference(nil)
        #expect(settings.language == .ru)
        #expect(d.object(forKey: LanguageSettings.defaultsKey) == nil)
    }

    @Test("Система не на русском и не на английском — английский")
    @MainActor func fallback() {
        let settings = LanguageSettings(defaults: defaults(), preferred: { ["pl-PL", "de"] }, apply: { _ in })
        #expect(settings.language == .en)
    }

    @Test("BBTRACKER_LANGUAGE в тестовом режиме важнее настройки и её не меняет")
    @MainActor func forced() {
        let d = defaults()
        d.set("en", forKey: LanguageSettings.defaultsKey)
        let settings = LanguageSettings(defaults: d, forced: .ru, preferred: { ["en"] }, apply: { _ in })
        #expect(settings.language == .ru)
        #expect(settings.preference == .en)

        #expect(Dashboard.Configuration.fromEnvironment(["BBTRACKER_MOCK": "1", "BBTRACKER_LANGUAGE": "en"]).language == .en)
        #expect(Dashboard.Configuration.fromEnvironment(["BBTRACKER_MOCK": "1", "BBTRACKER_LANGUAGE": "xx"]).language == nil)
        // Обычный запуск переменную не слушает.
        #expect(Dashboard.Configuration.fromEnvironment(["BBTRACKER_LANGUAGE": "en"]).language == nil)
    }

    @Test("Phrase: язык выбирается при показе, склейка — по языкам")
    func phrase() {
        let p = Phrase(en: "One", ru: "Один") + Phrase(en: " two", ru: " два")
        #expect(p(.en) == "One two" && p(.ru) == "Один два")
        Localization.$override.withValue(.ru) { #expect(p() == "Один два") }
        Localization.$override.withValue(.en) { #expect(L.tr(en: "a", ru: "б") == "a") }
    }

    @Test("Настройки виджета прежних версий (без языка) читаются")
    func widgetSettingsCompatibility() throws {
        let old = #"{"points":[],"signInRoute":1}"#
        let decoded = try JSONDecoder().decode(WidgetSettings.self, from: Data(old.utf8))
        #expect(decoded.language == nil && decoded.signInRoute == 1)
        let new = WidgetSettings(points: [], signInRoute: nil, language: .ru)
        #expect(try JSONDecoder().decode(WidgetSettings.self, from: JSONEncoder().encode(new)).language == .ru)
    }

    @Test("Курс ЕЦБ в примечании — на текущем языке")
    func ratesNote() {
        #expect(Localization.$override.withValue(.en) { L.ecbRate(date: "2026-11-27") } == "ECB rate as of 2026-11-27")
    }

    /// Все тексты интерфейса — в каталогах `*Strings.swift`: строки с кириллицей в другом коде
    /// означают текст без перевода. Комментарии не в счёт.
    @Test("Тексты с кириллицей — только в каталогах Strings.swift")
    func catalogOnly() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let folders = ["Sources", "iOS/BBTracker", "iOS/BBTrackerWidget"].map { root.appendingPathComponent($0) }
        let literal = try Regex(#""[^"\n]*[А-Яа-яЁё][^"\n]*""#)
        var offenders: [String] = []
        var scanned = 0
        for folder in folders {
            let files = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: nil)?
                .compactMap { $0 as? URL }.filter { $0.pathExtension == "swift" } ?? []
            for file in files where !file.lastPathComponent.hasSuffix("Strings.swift") {
                scanned += 1
                for (number, line) in try String(contentsOf: file, encoding: .utf8).components(separatedBy: "\n").enumerated() {
                    let trimmed = line.trimmingCharacters(in: .whitespaces)
                    if trimmed.hasPrefix("//") { continue }
                    // Комментарий в конце строки: « // …».
                    let code = line.range(of: " // ").map { String(line[..<$0.lowerBound]) } ?? line
                    if code.contains(literal) { offenders.append("\(file.lastPathComponent):\(number + 1)") }
                }
            }
        }
        #expect(scanned > 30)
        #expect(offenders.isEmpty, "Текст без перевода: \(offenders.joined(separator: ", "))")
    }
}

/// Какие языки передавались процессу (вместо `Localization.select`).
@MainActor
final class Applied {
    var values: [AppLanguage] = []
    func record(_ language: AppLanguage) { values.append(language) }
}
