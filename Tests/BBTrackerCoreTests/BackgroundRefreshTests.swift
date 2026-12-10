import Foundation
import Security
import Testing
@testable import BBTrackerCore

@Suite("Фоновое обновление")
@MainActor
struct BackgroundRefreshTests {
    @Test("Следующий запуск — не раньше чем через 15 минут")
    func schedule() {
        let now = Date(timeIntervalSince1970: 1_796_000_000)
        #expect(BackgroundRefresh.earliestBeginDate(after: now).timeIntervalSince(now) == 15 * 60)
        #expect(BackgroundRefresh.taskIdentifier == "com.turretlabs.bbtracker.refresh")
    }

    @Test("Ждёт конца обновления, даже если оно уже шло")
    func waitsForRunningRefresh() async throws {
        let server = StubServer(handler: momaHandler())
        let point = CoffeePoint(name: "A", username: "a", sharePercent: 8)
        let store = PointStore(defaults: makeDefaults(), passwordStorage: .memory)
        try store.upsert(point, password: "p")
        let dashboard = Dashboard(store: store, configuration: .init(
            baseURL: server.baseURL, session: server.session,
            ratesURL: server.baseURL.appendingPathComponent("ecb.xml"), autoRefresh: false))
        let running = Task { await dashboard.refresh(manual: false) }
        await dashboard.refreshAndWait()
        #expect(!dashboard.isRefreshing)
        #expect(dashboard.lastSnapshots[point.id] != nil)
        await running.value
    }

    @Test("В фоне отказ во входе не снимается и вход не повторяется")
    func keepsRejection() async throws {
        let server = StubServer(handler: momaHandler(signIn: { _ in .text("wrong", status: 401) }))
        let point = CoffeePoint(name: "A", username: "a", sharePercent: 8)
        let store = PointStore(defaults: makeDefaults(), passwordStorage: .memory)
        try store.upsert(point, password: "bad")
        store.setRejected(point.id, message: "MoMa не принял логин или пароль.")
        let dashboard = Dashboard(store: store, configuration: .init(
            baseURL: server.baseURL, session: server.session,
            ratesURL: server.baseURL.appendingPathComponent("ecb.xml"), autoRefresh: false))
        await dashboard.refreshAndWait()
        #expect(server.requests.filter { $0.path.hasSuffix("signin") }.isEmpty)
        #expect(store.rejectedSignIn[point.id] != nil)
    }

    @Test("Заблокированный после включения iPhone — временная ошибка Keychain, не отказ")
    func transientKeychain() {
        #expect(KeychainStore.isTransient(KeychainStore.KeychainError.unexpectedStatus(errSecInteractionNotAllowed)))
        #expect(!KeychainStore.isTransient(KeychainStore.KeychainError.unexpectedStatus(errSecUserCanceled)))
        #expect(!KeychainStore.isTransient(URLError(.timedOut)))
    }
}
