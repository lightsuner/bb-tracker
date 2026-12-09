import Foundation
import Testing
@testable import BBTrackerCore

/// Записывает попытки входа и отвечает заданным результатом.
final class SignInRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var calls: [(String, String)] = []
    let fails: Bool
    init(fails: Bool = false) { self.fails = fails }
    var attempts: [(String, String)] { lock.withLock { calls } }
    var signIn: PointDraft.SignIn {
        { [self] user, pass in
            lock.withLock { calls.append((user, pass)) }
            if fails { throw MoMaError.signInFailed(status: 401, detail: "401") }
        }
    }
}

@Suite("Форма точки")
@MainActor
struct PointDraftTests {
    @Test("Новая точка: все поля обязательны, порог по умолчанию 10 600")
    func validation() {
        var d = PointDraft()
        #expect(d.threshold == 10_600)
        #expect(!d.isValid)
        d.name = " Riverside "; d.username = "user"; d.password = "p"; d.sharePercent = 8
        #expect(d.isValid)
        #expect(d.point.name == "Riverside")
        for share in [-1.0, 101] { var x = d; x.sharePercent = share; #expect(!x.isValid) }
        var noPass = d; noPass.password = ""; #expect(!noPass.isValid)
        var negative = d; negative.threshold = -1; #expect(!negative.isValid)
        var blank = d; blank.name = "   "; #expect(!blank.isValid)
    }

    @Test("Изменение: пароль можно не вводить; вход проверяем только при смене логина или пароля")
    func editing() {
        let point = CoffeePoint(name: "A", username: "a", threshold: 9_500, sharePercent: 8)
        var d = PointDraft(existing: point)
        #expect(d.isValid)
        #expect(d.threshold == 9_500 && d.sharePercent == 8)
        #expect(!d.needsLoginCheck)
        d.threshold = 9_000
        #expect(!d.needsLoginCheck)
        d.username = "b"
        #expect(d.needsLoginCheck)
        d.username = "a"; d.password = "new"
        #expect(d.needsLoginCheck)
    }

    @Test("Сохраняет после успешного входа, с тем же id")
    func saveAfterSignIn() async throws {
        let store = PointStore(defaults: makeDefaults(), passwordStorage: .memory)
        let recorder = SignInRecorder()
        var d = PointDraft()
        d.name = "A"; d.username = "a"; d.password = "pa"; d.sharePercent = 8
        let saved = try await d.save(to: store, signIn: recorder.signIn)
        #expect(recorder.attempts.map(\.0) == ["a"])
        #expect(store.points == [saved])
        #expect(try store.password(for: saved.id) == "pa")

        var edit = PointDraft(existing: saved)
        edit.threshold = 9_000
        try await edit.save(to: store, signIn: recorder.signIn)
        #expect(recorder.attempts.count == 1)                 // без смены логина и пароля — без входа
        #expect(store.points.map(\.threshold) == [9_000])
        #expect(store.points.map(\.id) == [saved.id])
        #expect(try store.password(for: saved.id) == "pa")   // пароль остался

        var rename = PointDraft(existing: store.points[0])
        rename.username = "a2"
        try await rename.save(to: store, signIn: recorder.signIn)
        #expect(recorder.attempts.last.map { [$0.0, $0.1] } == ["a2", "pa"])   // вход со старым паролем
    }

    @Test("Вход не прошёл — точка не сохраняется")
    func signInFails() async {
        let store = PointStore(defaults: makeDefaults(), passwordStorage: .memory)
        var d = PointDraft()
        d.name = "A"; d.username = "a"; d.password = "bad"; d.sharePercent = 8
        await #expect(throws: MoMaError.self) { try await d.save(to: store, signIn: SignInRecorder(fails: true).signIn) }
        #expect(store.points.isEmpty)
        #expect(!store.hasPassword(for: d.point.id))
    }

    @Test("Тестовый режим: без проверки входа")
    func mockMode() async throws {
        let store = PointStore(defaults: makeDefaults(), passwordStorage: .memory)
        var d = PointDraft()
        d.name = "A"; d.username = "a"; d.password = "p"; d.sharePercent = 8
        try await d.save(to: store, signIn: nil)
        #expect(store.points.count == 1)
    }

    @Test("Вход настоящим клиентом MoMa")
    func moMaSignIn() async throws {
        let server = StubServer(handler: momaHandler())
        try await PointDraft.moMaSignIn(baseURL: server.baseURL, session: server.session)("u", "p")
        #expect(server.requests(to: "/v1/auth/signin").count == 1)
    }
}
