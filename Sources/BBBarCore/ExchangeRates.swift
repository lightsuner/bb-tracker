import Foundation

/// Дневные курсы ЕЦБ: сколько единиц валюты за 1 €.
public struct ExchangeRates: Sendable {
    public var date: String
    public var perEuro: [String: Double]

    public func toEUR(_ amount: Double, currency: String) -> Double? {
        let code = currency.uppercased()
        if code == "EUR" { return amount }
        guard let rate = perEuro[code], rate > 0 else { return nil }
        return amount / rate
    }

    /// Разбор eurofxref-daily.xml: `<Cube time='…'>` и `<Cube currency='CZK' rate='24.3'/>`.
    public static func parse(xml: String) -> ExchangeRates? {
        func matches(_ pattern: String) -> [[String]] {
            guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
            let range = NSRange(xml.startIndex..., in: xml)
            return regex.matches(in: xml, range: range).map { match in
                (1..<match.numberOfRanges).compactMap { Range(match.range(at: $0), in: xml).map { String(xml[$0]) } }
            }
        }
        guard let date = matches(#"time=['"]([0-9-]+)['"]"#).first?.first else { return nil }
        var rates: [String: Double] = ["EUR": 1]
        for pair in matches(#"currency=['"]([A-Z]{3})['"]\s+rate=['"]([0-9.]+)['"]"#) where pair.count == 2 {
            rates[pair[0]] = Double(pair[1])
        }
        return ExchangeRates(date: date, perEuro: rates)
    }
}

public actor ExchangeRateService {
    public static let url = URL(string: "https://www.ecb.europa.eu/stats/eurofxref/eurofxref-daily.xml")!

    private let session: URLSession
    private let url: URL
    private var cached: (rates: ExchangeRates, at: Date)?
    /// После ошибки не повторяем запрос 10 минут.
    private var failedAt: Date?

    public init(url: URL = ExchangeRateService.url, session: URLSession = .shared) {
        self.url = url
        self.session = session
    }

    /// Курсы кэшируются в памяти на час; после ошибки — пауза 10 минут (отдаём старые курсы, если есть).
    public func latest() async throws -> ExchangeRates {
        if let cached, Date().timeIntervalSince(cached.at) < 3600 { return cached.rates }
        if let failedAt, Date().timeIntervalSince(failedAt) < 600 {
            if let cached { return cached.rates }
            throw URLError(.cannotLoadFromNetwork)
        }
        do {
            let rates = try await download()
            cached = (rates, Date())
            failedAt = nil
            return rates
        } catch {
            failedAt = Date()
            if let cached { return cached.rates }
            throw error
        }
    }

    private func download() async throws -> ExchangeRates {
        var request = URLRequest(url: url, timeoutInterval: 20)
        request.setValue("application/xml, text/xml", forHTTPHeaderField: "Accept")
        let (data, response) = try await session.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200,
              let xml = String(data: data, encoding: .utf8),
              let rates = ExchangeRates.parse(xml: xml) else {
            throw URLError(.cannotParseResponse)
        }
        return rates
    }
}
