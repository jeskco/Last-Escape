import Foundation

/// Read-only access to Kalshi's public market data (no login, no trading).
final class KalshiService {
    static let shared = KalshiService()
    private let base = "https://api.elections.kalshi.com/trade-api/v2"
    private let session: URLSession = {
        let c = URLSessionConfiguration.default
        c.timeoutIntervalForRequest = 15
        return URLSession(configuration: c)
    }()

    struct Category: Hashable { let label: String; let series: String }

    /// Kalshi series tickers for the sports NeonScore covers. Unknown or empty series simply return no events.
    static func categories(for sport: Sport) -> [Category] {
        switch sport {
        case .nba: return [.init(label: "Winner", series: "KXNBAGAME"), .init(label: "Spread", series: "KXNBASPREAD"),
                           .init(label: "Total", series: "KXNBATOTAL"), .init(label: "Points", series: "KXNBAPTS"),
                           .init(label: "Rebounds", series: "KXNBAREB"), .init(label: "Assists", series: "KXNBAAST"),
                           .init(label: "3-Pointers", series: "KXNBA3PT")]
        case .nfl: return [.init(label: "Winner", series: "KXNFLGAME"), .init(label: "Spread", series: "KXNFLSPREAD"),
                           .init(label: "Total", series: "KXNFLTOTAL"), .init(label: "Anytime TD", series: "KXNFLANYTD"),
                           .init(label: "Pass Yds", series: "KXNFLPASSYDS"), .init(label: "Rush Yds", series: "KXNFLRSHYDS"),
                           .init(label: "Rec Yds", series: "KXNFLRECYDS")]
        case .mlb: return [.init(label: "Winner", series: "KXMLBGAME"), .init(label: "Spread", series: "KXMLBSPREAD"),
                           .init(label: "Total", series: "KXMLBTOTAL")]
        case .nhl: return [.init(label: "Winner", series: "KXNHLGAME"), .init(label: "Spread", series: "KXNHLSPREAD"),
                           .init(label: "Total", series: "KXNHLTOTAL"), .init(label: "Goals", series: "KXNHLGOAL")]
        case .atp: return [.init(label: "Match", series: "KXATPMATCH")]
        case .wta: return [.init(label: "Match", series: "KXWTAMATCH")]
        }
    }

    private func get(_ path: String) async throws -> JSON {
        guard let url = URL(string: base + path) else { throw ESPNError.badResponse }
        let (data, resp) = try await session.data(from: url)
        guard (resp as? HTTPURLResponse)?.statusCode == 200,
              let obj = try? JSONSerialization.jsonObject(with: data) else { throw ESPNError.badResponse }
        return JSON(obj)
    }

    func events(series: String) async throws -> [KalshiEvent] {
        let json = try await get("/events?series_ticker=\(series)&status=open&with_nested_markets=true&limit=200")
        return json["events"].array.compactMap { e in
            guard let t = e["event_ticker"].string else { return nil }
            let markets = e["markets"].array.compactMap { m -> KalshiMarket? in
                guard var mk = KalshiMarket.parse(m) else { return nil }
                if mk.eventTicker.isEmpty { mk.eventTicker = t }
                return mk
            }.filter { $0.status == "active" || $0.status == "open" || $0.status == "initialized" }
            guard !markets.isEmpty else { return nil }
            return KalshiEvent(ticker: t, title: e["title"].string ?? t, subtitle: e["sub_title"].string ?? "", markets: markets)
        }
    }

    func market(_ ticker: String) async throws -> KalshiMarket {
        let enc = ticker.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? ticker
        let json = try await get("/markets/\(enc)")
        guard let m = KalshiMarket.parse(json["market"]) else { throw ESPNError.badResponse }
        return m
    }
}


/// Short-lived cache so the games list and every game page share one fetch per market series.
actor KalshiCatalog {
    static let shared = KalshiCatalog()
    private var cache: [String: (Date, [KalshiEvent])] = [:]

    func cached(_ series: String) -> [KalshiEvent]? { cache[series]?.1 }

    func events(_ series: String, force: Bool = false) async throws -> [KalshiEvent] {
        if !force, let c = cache[series], Date().timeIntervalSince(c.0) < 90 { return c.1 }
        let list = try await KalshiService.shared.events(series: series)
        cache[series] = (Date(), list)
        return list
    }
}
