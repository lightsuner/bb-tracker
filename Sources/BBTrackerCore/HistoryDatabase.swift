import Foundation
import SQLite3

/// База SQLite с историей (системная библиотека, без зависимостей). Таблицы:
///
///     points(id, name)
///     days(point_id, day 'YYYY-MM-DD', выручка, чашки, выручка с начала месяца, прибыль точки и ваша
///          с начала месяца, прирост точки и ваш, порог, коэффициент, ваш %)
///     months(point_id, month 'YYYY-MM', выручка, чашки, прибыль точки, ваша, приросты, настройки, complete)
///     hours(point_id, day, hour 0…23, выручка, чашки) — закончившиеся часы, с версии 2
///     month_cups(point_id, month, чашки) — итоги прошлых месяцев с сервера для сезонов прогноза, с версии 3
///
/// Схема — `PRAGMA user_version` (сейчас 3; каждая версия только добавляла таблицу). Все обращения идут по одной последовательной очереди:
/// чтение при запуске — синхронно, запись изменившихся строк — в фоне, одной транзакцией.
final class HistoryDatabase: @unchecked Sendable {
    struct Failure: Error, CustomStringConvertible {
        var description: String
        /// Код SQLite (основной, без расширенных битов).
        var code: Int32 = SQLITE_ERROR

        /// Файл не база или испорчен — только тогда его можно отложить в сторону.
        /// Остальное (нет доступа до первой разблокировки iPhone, занято, нет места) — временно, файл не трогаем.
        var isCorrupt: Bool { code == SQLITE_NOTADB || code == SQLITE_CORRUPT }
    }

    static let schemaVersion: Int32 = 3

    let url: URL
    private var db: OpaquePointer?
    /// Изменения, которые не удалось записать (только на очереди).
    private var unwritten: HistoryChanges?
    private let queue = DispatchQueue(label: "\(AppIdentity.id).history", qos: .utility)

    init(url: URL) throws {
        self.url = url
        #if os(iOS)
        // Доступ после первой разблокировки: фоновое обновление пишет историю и при заблокированном экране.
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true,
                                                attributes: [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication])
        #else
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        #endif
        var handle: OpaquePointer?
        let status = sqlite3_open_v2(url.path, &handle, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_NOMUTEX, nil)
        guard status == SQLITE_OK, let handle else {
            let message = handle.map { String(cString: sqlite3_errmsg($0)) } ?? "open \(status)"
            sqlite3_close(handle)
            throw Failure(description: message, code: status & 0xFF)
        }
        db = handle
        do {
            try queue.sync { try migrate() }
        } catch {
            sqlite3_close(handle)
            db = nil
            throw error
        }
    }

    deinit {
        // Последняя ссылка может уйти из блока на очереди — поэтому без queue.sync.
        // К этому моменту других обращений к базе нет: каждый блок записи держит ссылку на себя.
        sqlite3_close_v2(db)
    }

    /// Испорченную базу откладываем в сторону (`history.broken-<время>.sqlite`) вместе с журналом WAL:
    /// в нём могут быть последние записи.
    static func moveAside(_ url: URL) {
        let broken = url.deletingPathExtension().appendingPathExtension("broken-\(Int(Date().timeIntervalSince1970)).sqlite")
        try? FileManager.default.moveItem(at: url, to: broken)
        for suffix in ["-wal", "-shm"] {
            try? FileManager.default.moveItem(at: URL(fileURLWithPath: url.path + suffix), to: URL(fileURLWithPath: broken.path + suffix))
        }
    }

    // MARK: - Схема

    private func migrate() throws {
        // WAL: запись не мешает чтению и переживает обрыв на полпути.
        try exec("PRAGMA journal_mode = WAL")
        let version = try queryInt("PRAGMA user_version")
        guard version < Self.schemaVersion else { return }
        try exec("""
            BEGIN;
            CREATE TABLE IF NOT EXISTS points (
                id TEXT PRIMARY KEY NOT NULL,
                name TEXT NOT NULL
            );
            CREATE TABLE IF NOT EXISTS days (
                point_id TEXT NOT NULL,
                day TEXT NOT NULL,
                revenue REAL NOT NULL,
                cups INTEGER NOT NULL,
                month_revenue REAL NOT NULL,
                point_profit REAL NOT NULL,
                share REAL NOT NULL,
                point_gain REAL NOT NULL,
                gain REAL NOT NULL,
                threshold REAL NOT NULL,
                coefficient REAL NOT NULL,
                share_percent REAL NOT NULL,
                PRIMARY KEY (point_id, day)
            ) WITHOUT ROWID;
            CREATE TABLE IF NOT EXISTS months (
                point_id TEXT NOT NULL,
                month TEXT NOT NULL,
                revenue REAL NOT NULL,
                cups INTEGER NOT NULL,
                point_profit REAL NOT NULL,
                share REAL NOT NULL,
                point_gain REAL NOT NULL,
                gain REAL NOT NULL,
                threshold REAL NOT NULL,
                coefficient REAL NOT NULL,
                share_percent REAL NOT NULL,
                complete INTEGER NOT NULL,
                PRIMARY KEY (point_id, month)
            ) WITHOUT ROWID;
            CREATE TABLE IF NOT EXISTS hours (
                point_id TEXT NOT NULL,
                day TEXT NOT NULL,
                hour INTEGER NOT NULL,
                revenue REAL NOT NULL,
                cups INTEGER NOT NULL,
                PRIMARY KEY (point_id, day, hour)
            ) WITHOUT ROWID;
            CREATE TABLE IF NOT EXISTS month_cups (
                point_id TEXT NOT NULL,
                month TEXT NOT NULL,
                cups INTEGER NOT NULL,
                PRIMARY KEY (point_id, month)
            ) WITHOUT ROWID;
            PRAGMA user_version = \(Self.schemaVersion);
            COMMIT;
            """)
    }

    // MARK: - Чтение

    /// Вся история (при запуске; десятки тысяч строк читаются за миллисекунды).
    func load() throws -> ProfitHistory {
        try queue.sync {
            var history = ProfitHistory()
            try select("SELECT id, name FROM points") { row in
                guard let id = UUID(uuidString: row.text(0)) else { return }
                history.points[id] = PointHistory(name: row.text(1))
            }
            try select("""
                SELECT point_id, day, revenue, cups, month_revenue, point_profit, share, point_gain, gain,
                       threshold, coefficient, share_percent FROM days
                """) { row in
                guard let id = UUID(uuidString: row.text(0)), let day = DayKey(row.text(1)) else { return }
                let record = DayRecord(
                    revenue: row.double(2), cups: row.int(3), monthRevenue: row.double(4),
                    pointProfit: row.double(5), share: row.double(6),
                    gain: ProfitGain(pointProfit: row.double(7), share: row.double(8)),
                    params: ProfitParams(threshold: row.double(9), coefficient: row.double(10), sharePercent: row.double(11))
                )
                history.points[id, default: PointHistory(name: "")].days[day] = record
            }
            try select("""
                SELECT point_id, month, revenue, cups, point_profit, share, point_gain, gain,
                       threshold, coefficient, share_percent, complete FROM months
                """) { row in
                guard let id = UUID(uuidString: row.text(0)), let month = MonthKey(row.text(1)) else { return }
                let record = MonthRecord(
                    revenue: row.double(2), cups: row.int(3), pointProfit: row.double(4), share: row.double(5),
                    gain: ProfitGain(pointProfit: row.double(6), share: row.double(7)),
                    params: ProfitParams(threshold: row.double(8), coefficient: row.double(9), sharePercent: row.double(10)),
                    complete: row.int(11) != 0
                )
                history.points[id, default: PointHistory(name: "")].months[month] = record
            }
            try select("SELECT point_id, month, cups FROM month_cups") { row in
                guard let id = UUID(uuidString: row.text(0)), let month = MonthKey(row.text(1)) else { return }
                history.points[id, default: PointHistory(name: "")].monthCups[month] = row.int(2)
            }
            // Часов много, а прогнозу нужны последние полгода (`DayCurve.windowDays`): старые остаются в базе, но в память не читаются.
            try select("SELECT point_id, day, hour, revenue, cups FROM hours WHERE day >= date('now', '-\(Self.hoursLoadedDays) days')") { row in
                guard let id = UUID(uuidString: row.text(0)), let day = DayKey(row.text(1)) else { return }
                history.points[id, default: PointHistory(name: "")].hours[day, default: DayHours()][row.int(2)] =
                    HourRecord(revenue: row.double(3), cups: row.int(4))
            }
            return history
        }
    }

    /// За сколько последних дней читать часы.
    static let hoursLoadedDays = 190

    // MARK: - Запись

    /// Изменившиеся строки — в фоне, одной транзакцией, по очереди (последняя версия пишется последней).
    func write(_ changes: HistoryChanges) {
        guard !changes.isEmpty else { return }
        queue.async { [self] in
            // Не записанное раньше — первым, новое поверх (INSERT OR REPLACE: последняя версия строки побеждает).
            var changes = changes
            if let failed = unwritten {
                changes = failed.merged(with: changes)
                unwritten = nil
            }
            do {
                try exec("BEGIN IMMEDIATE")
                try run("INSERT OR REPLACE INTO points (id, name) VALUES (?, ?)", rows: changes.names) { s, row in
                    s.bind(1, row.0.uuidString)
                    s.bind(2, row.1)
                }
                try run("""
                    INSERT OR REPLACE INTO days (point_id, day, revenue, cups, month_revenue, point_profit, share,
                        point_gain, gain, threshold, coefficient, share_percent)
                    VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                    """, rows: changes.days) { s, row in
                    let (id, day, r) = row
                    s.bind(1, id.uuidString); s.bind(2, day.description)
                    s.bind(3, r.revenue); s.bind(4, r.cups); s.bind(5, r.monthRevenue)
                    s.bind(6, r.pointProfit); s.bind(7, r.share)
                    s.bind(8, r.gain.pointProfit); s.bind(9, r.gain.share)
                    s.bind(10, r.params.threshold); s.bind(11, r.params.coefficient); s.bind(12, r.params.sharePercent)
                }
                try run("""
                    INSERT OR REPLACE INTO months (point_id, month, revenue, cups, point_profit, share,
                        point_gain, gain, threshold, coefficient, share_percent, complete)
                    VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                    """, rows: changes.months) { s, row in
                    let (id, month, r) = row
                    s.bind(1, id.uuidString); s.bind(2, month.description)
                    s.bind(3, r.revenue); s.bind(4, r.cups)
                    s.bind(5, r.pointProfit); s.bind(6, r.share)
                    s.bind(7, r.gain.pointProfit); s.bind(8, r.gain.share)
                    s.bind(9, r.params.threshold); s.bind(10, r.params.coefficient); s.bind(11, r.params.sharePercent)
                    s.bind(12, r.complete ? 1 : 0)
                }
                try run("INSERT OR REPLACE INTO hours (point_id, day, hour, revenue, cups) VALUES (?, ?, ?, ?, ?)", rows: changes.hours) { s, row in
                    let (id, day, hour, r) = row
                    s.bind(1, id.uuidString); s.bind(2, day.description); s.bind(3, hour)
                    s.bind(4, r.revenue); s.bind(5, r.cups)
                }
                try run("INSERT OR REPLACE INTO month_cups (point_id, month, cups) VALUES (?, ?, ?)", rows: changes.monthCups) { s, row in
                    s.bind(1, row.0.uuidString); s.bind(2, row.1.description); s.bind(3, row.2)
                }
                try exec("COMMIT")
            } catch {
                // Не записалось (диск полон, файл недоступен) — откат; строки запишутся вместе со следующим изменением.
                try? exec("ROLLBACK")
                unwritten = changes
            }
        }
    }

    /// Дождаться записи (тесты).
    func waitForWrites() {
        queue.sync {}
    }

    // MARK: - Обёртка над C-API (только на очереди)

    private func exec(_ sql: String) throws {
        var error: UnsafeMutablePointer<CChar>?
        guard sqlite3_exec(db, sql, nil, nil, &error) == SQLITE_OK else {
            let message = error.map { String(cString: $0) } ?? "exec"
            sqlite3_free(error)
            throw failure(message)
        }
    }

    /// Ошибка с кодом последней операции.
    private func failure(_ message: String) -> Failure {
        Failure(description: message, code: db.map { sqlite3_errcode($0) & 0xFF } ?? SQLITE_ERROR)
    }

    private func prepare(_ sql: String) throws -> Statement {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK, let statement else {
            throw failure(db.map { String(cString: sqlite3_errmsg($0)) } ?? "prepare")
        }
        return Statement(handle: statement)
    }

    private func queryInt(_ sql: String) throws -> Int {
        var value = 0
        try select(sql) { value = $0.int(0) }
        return value
    }

    private func select(_ sql: String, _ each: (Statement) throws -> Void) throws {
        let statement = try prepare(sql)
        defer { statement.finalize() }
        while true {
            let status = sqlite3_step(statement.handle)
            if status == SQLITE_DONE { return }
            guard status == SQLITE_ROW else { throw failure(String(cString: sqlite3_errmsg(db))) }
            try each(statement)
        }
    }

    private func run<Row>(_ sql: String, rows: [Row], bind: (Statement, Row) -> Void) throws {
        guard !rows.isEmpty else { return }
        let statement = try prepare(sql)
        defer { statement.finalize() }
        for row in rows {
            sqlite3_reset(statement.handle)
            sqlite3_clear_bindings(statement.handle)
            bind(statement, row)
            guard sqlite3_step(statement.handle) == SQLITE_DONE else {
                throw failure(String(cString: sqlite3_errmsg(db)))
            }
        }
    }

    struct Statement {
        let handle: OpaquePointer
        /// Строка копируется SQLite (`SQLITE_TRANSIENT`).
        private static let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

        func finalize() { sqlite3_finalize(handle) }

        func bind(_ index: Int32, _ value: String) { sqlite3_bind_text(handle, index, value, -1, Self.transient) }
        func bind(_ index: Int32, _ value: Double) { sqlite3_bind_double(handle, index, value) }
        func bind(_ index: Int32, _ value: Int) { sqlite3_bind_int64(handle, index, Int64(value)) }

        func text(_ column: Int32) -> String { sqlite3_column_text(handle, column).map { String(cString: $0) } ?? "" }
        func double(_ column: Int32) -> Double { sqlite3_column_double(handle, column) }
        func int(_ column: Int32) -> Int { Int(sqlite3_column_int64(handle, column)) }
    }
}
