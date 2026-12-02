import Foundation

/// One Kalshi contract (a yes/no market) with prices expressed as probabilities from 0...1.
struct KalshiMarket: Identifiable, Hashable {
    var id: String { ticker }
    var ticker: String
    var eventTicker: String
    var title: String
    var yesLabel: String
    var noLabel: String
    var yesBid: Double?
    var yesAsk: Double?
    var last: Double?
    var status: String
    var result: String?
    var closeTime: Date?
    var volume: Double?

    /// Market-implied chance that YES happens.
    var yesProb: Double {
        if result == "yes" { return 1 }
        if result == "no" { return 0 }
        if let b = yesBid, let a = yesAsk, a > 0, b >= 0 {
            if a - b > 0.2, let l = last { return l }       // wide, illiquid book: trust last trade
            return (a + b) / 2
        }
        return last ?? yesAsk ?? yesBid ?? 0.5
    }
    func prob(yes: Bool) -> Double { yes ? yesProb : 1 - yesProb }
    /// What it costs to buy the chosen side right now (per $1 payout).
    func cost(yes: Bool) -> Double {
        let c = yes ? (yesAsk ?? yesProb) : (1 - (yesBid ?? yesProb))
        return min(0.99, max(0.01, c))
    }

    static func parse(_ m: JSON) -> KalshiMarket? {
        guard let ticker = m["ticker"].string else { return nil }
        let units = (m["response_price_units"].string ?? "").lowercased()
        func price(_ base: String) -> Double? {
            if let d = m["\(base)_dollars"].double { return d }
            if let c = m[base].double { return units.contains("dollar") ? c : c / 100 }
            return nil
        }
        let title = m["title"].string ?? ticker
        let yes = m["yes_sub_title"].string ?? ""
        return KalshiMarket(
            ticker: ticker,
            eventTicker: m["event_ticker"].string ?? "",
            title: title,
            yesLabel: yes.isEmpty ? title : yes,
            noLabel: m["no_sub_title"].string ?? "",
            yesBid: price("yes_bid"), yesAsk: price("yes_ask"), last: price("last_price"),
            status: m["status"].string ?? "active",
            result: (m["result"].string ?? "").isEmpty ? nil : m["result"].string,
            closeTime: MatchParser.parseDate(m["close_time"].string),
            volume: m["volume_fp"].double ?? m["volume"].double)
    }
}

struct KalshiEvent: Identifiable, Hashable {
    var id: String { ticker }
    var ticker: String
    var title: String
    var subtitle: String
    var markets: [KalshiMarket]

    /// "26NOV30OKCBKN" from "KXNBAGAME-26NOV30OKCBKN": identifies one game across every market series.
    var gameCode: String { ticker.split(separator: "-").dropFirst().first.map(String.init) ?? ticker }
    var cleanTitle: String {
        title.replacingOccurrences(of: " Winner?", with: "").replacingOccurrences(of: "?", with: "")
    }
    var gameDate: Date? {
        let a = Array(gameCode)
        guard a.count >= 7, let yy = Int(String(a[0..<2])), let dd = Int(String(a[5..<7])) else { return nil }
        let months = ["JAN", "FEB", "MAR", "APR", "MAY", "JUN", "JUL", "AUG", "SEP", "OCT", "NOV", "DEC"]
        guard let mi = months.firstIndex(of: String(a[2..<5]).uppercased()) else { return nil }
        var c = DateComponents(); c.year = 2000 + yy; c.month = mi + 1; c.day = dd; c.hour = 12
        return Calendar.current.date(from: c)
    }
}

/// A pick on the parlay slip (stored on device).
struct ParlayLeg: Identifiable, Codable, Hashable {
    var ticker: String
    var eventTicker: String
    var eventTitle: String
    var marketTitle: String
    var pickLabel: String
    var yes: Bool
    var sport: String
    var entryProb: Double
    var entryCost: Double
    var probNow: Double
    var status: String
    var result: String?
    /// Imported from a photo of a slip: not a Kalshi market, so it is never refreshed from Kalshi.
    var custom: Bool? = nil
    var isCustom: Bool { custom == true }

    var id: String { ticker + (yes ? ":Y" : ":N") }
    var sportEnum: Sport? { Sport(rawValue: sport) }
    var settled: Bool { result != nil }
    /// nil while undecided
    var won: Bool? { result.map { ($0 == "yes") == yes } }
}

/// Live progress of a player-prop leg: what the player has so far against the number needed.
struct LegProgress: Hashable {
    var player: String
    var stat: String          // PTS, REB, AST, 3PT, G
    var current: Double
    var target: Double
    var under: Bool           // true: the player must stay below `target`
    var isFinal: Bool
    var gameLine: String

    var reached: Bool { current >= target }
    var fraction: Double { target > 0 ? min(1, max(0, current / target)) : 0 }
    var hit: Bool { !under && reached }
    var bust: Bool { under && reached }
    var statName: String {
        switch stat {
        case "PTS": return "PTS"
        case "REB": return "REB"
        case "AST": return "AST"
        case "3PT": return "3PM"
        case "G": return "GOALS"
        default: return stat
        }
    }
    var currentText: String { current.truncatingRemainder(dividingBy: 1) == 0 ? String(Int(current)) : String(format: "%.1f", current) }
    var targetText: String { target.truncatingRemainder(dividingBy: 1) == 0 ? String(Int(target)) : String(format: "%.1f", target) }
    var toGo: String {
        if under { return bust ? "over the limit" : "\(targetText) is the limit" }
        return reached ? "target reached" : "\(Int((target - current).rounded(.up))) to go"
    }
}
