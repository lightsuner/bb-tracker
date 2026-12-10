import Foundation
import Testing
@testable import BBTrackerCore

@Suite("Перенос настроек Mac со старого bundle id")
struct SettingsMigrationTests {
    @Test("Точки и коэффициент переносятся, автозапуск — нет; второй раз ничего не делает")
    func migratesOnce() {
        let defaults = makeDefaults()
        let points = Data("[]".utf8)
        let legacy: [String: Any] = [
            "points.v1": points, "profitPerEuro": 0.6, "moma.signInRoute.moma-api.nayax.com": 1,
            "launchAtLogin.initialized": true, "launchAtLogin.bundlePath": "/Applications/BBBar.app",
        ]
        #expect(SettingsMigration.migrate(legacy: legacy, into: defaults))
        #expect(defaults.data(forKey: "points.v1") == points)
        #expect(defaults.double(forKey: "profitPerEuro") == 0.6)
        #expect(defaults.integer(forKey: "moma.signInRoute.moma-api.nayax.com") == 1)
        #expect(defaults.object(forKey: "launchAtLogin.initialized") == nil)
        #expect(defaults.object(forKey: "launchAtLogin.bundlePath") == nil)

        defaults.set(0.7, forKey: "profitPerEuro")
        #expect(!SettingsMigration.migrate(legacy: legacy, into: defaults))
        #expect(defaults.double(forKey: "profitPerEuro") == 0.7)
    }

    @Test("Если в новых настройках уже есть точки — старые не трогаем")
    func keepsNewPoints() {
        let defaults = makeDefaults()
        defaults.set(Data("[1]".utf8), forKey: "points.v1")
        #expect(!SettingsMigration.migrate(legacy: ["points.v1": Data("[]".utf8), "profitPerEuro": 0.6], into: defaults))
        #expect(defaults.data(forKey: "points.v1") == Data("[1]".utf8))
        #expect(defaults.object(forKey: "profitPerEuro") == nil)
    }

    @Test("Два прежних домена: точки берутся из более нового, второй ничего не перетирает")
    func newerDomainWins() {
        let defaults = makeDefaults()
        let newer: [String: Any] = ["points.v1": Data("[2]".utf8), "appLanguage": "ru"]
        let older: [String: Any] = ["points.v1": Data("[1]".utf8), "profitPerEuro": 0.6]
        #expect(SettingsMigration.migrate(legacy: newer, into: defaults, from: AppIdentity.legacyID))
        #expect(!SettingsMigration.migrate(legacy: older, into: defaults, from: AppIdentity.olderLegacyID))
        #expect(defaults.data(forKey: "points.v1") == Data("[2]".utf8))
        #expect(defaults.string(forKey: "appLanguage") == "ru")
        #expect(defaults.object(forKey: "profitPerEuro") == nil)
        #expect(SettingsMigration.legacyDomains == ["com.turretlabs.bbbar", "com.bestbarista.bbbar"])
    }

    @Test("Старые настройки другого домена читаются через persistentDomain")
    func readsOtherDomain() {
        let name = "bbbar.tests.\(UUID().uuidString)"
        let other = UserDefaults(suiteName: name)!
        defer { other.removePersistentDomain(forName: name) }
        other.set(0.55, forKey: "profitPerEuro")
        other.synchronize()
        let domain = UserDefaults.standard.persistentDomain(forName: name)
        #expect(domain?["profitPerEuro"] as? Double == 0.55)
    }
}
