import Foundation
import SwiftUI

@MainActor
final class ParlayStore: ObservableObject {
    static let shared = ParlayStore()

    @Published var legs: [ParlayLeg] = [] { didSet { saveLegs() } }
    @Published var stake: Double = UserDefaults.standard.object(forKey: "parlayStake") as? Double ?? 10 {
        didSet { UserDefaults.standard.set(stake, forKey: "parlayStake") }
    }
    @Published var games: [Match] = []
    @Published var kalshiOK = true
    @Published var updatedAt: Date?
    @Published var analysis: String?
    @Published var analysisAt: Date?
    @Published var analysisError: String?
    @Published var analyzing = false
    @Published var liveLocal: String?
    @Published var liveAI: String?
    @Published var liveAIAt: Date?

    private var lastLiveSig = ""
    private var lastLiveAt = Date.distantPast

    private init() {
        if let data = UserDefaults.standard.data(forKey: "parlayLegs"),
           let list = try? JSONDecoder().decode([ParlayLeg].self, from: data) { legs = list }
    }

    private func saveLegs() {
        if let d = try? JSONEncoder().encode(legs) { UserDefaults.standard.set(d, forKey: "parlayLegs") }
    }

    // MARK: Slip editing

    func has(_ ticker: String, yes: Bool) -> Bool { legs.contains { $0.ticker == ticker && $0.yes == yes } }

    func toggle(_ m: KalshiMarket, event: KalshiEvent, sport: Sport, yes: Bool) {
        if let i = legs.firstIndex(where: { $0.ticker == m.ticker }) {
            let same = legs[i].yes == yes
            legs.remove(at: i)
            if same { analysis = nil; return }
        }
        let side = yes ? "YES" : "NO"
        let leg = ParlayLeg(ticker: m.ticker, eventTicker: event.ticker, eventTitle: event.title, marketTitle: m.title,
                            pickLabel: "\(side) · \(m.yesLabel)", yes: yes, sport: sport.rawValue,
                            entryProb: m.prob(yes: yes), entryCost: m.cost(yes: yes), probNow: m.prob(yes: yes),
                            status: m.status, result: m.result)
        legs.append(leg)
        analysis = nil
        Task { await refresh() }
    }

    /// Adds picks read from a slip photo. They are kept on the slip only (one-time use), never written to any market list.
    func addImported(_ picks: [SlipPick]) {
        for p in picks {
            let leg = p.makeLeg()
            if legs.contains(where: { $0.id == leg.id }) { continue }
            legs.append(leg)
        }
        analysis = nil
        Task { await refresh() }
    }

    func remove(_ leg: ParlayLeg) {
        legs.removeAll { $0.id == leg.id }
        analysis = nil
    }

    func clear() { legs = []; analysis = nil; liveLocal = nil; liveAI = nil }

    // MARK: Math

    func legProb(_ l: ParlayLeg) -> Double {
        if let w = l.won { return w ? 1 : 0 }
        return l.probNow
    }
    var combined: Double { legs.isEmpty ? 0 : legs.map(legProb).reduce(1, *) }
    var payoutMultiple: Double { legs.map { 1 / max(0.01, $0.entryCost) }.reduce(1, *) }
    var payout: Double { stake * payoutMultiple }
    var expectedValue: Double { combined * payout - stake }
    var hasLost: Bool { legs.contains { $0.won == false } }
    var allWon: Bool { !legs.isEmpty && legs.allSatisfy { $0.won == true } }

    var verdict: String {
        if hasLost { return "Dead" }
        if allWon { return "Cashed" }
        switch combined {
        case 0.6...: return "Strong"
        case 0.35..<0.6: return "Decent"
        case 0.15..<0.35: return "Long shot"
        default: return "Lottery ticket"
        }
    }

    /// Plain-language warnings computed on device (no AI needed).
    var flags: [String] {
        var out: [String] = []
        if hasLost { out.append("At least one leg has already lost, so this parlay can't hit.") }
        let groups = Dictionary(grouping: legs, by: { $0.eventTicker.split(separator: "-").prefix(2).joined(separator: "-") })
        for (_, g) in groups where g.count > 1 {
            out.append("\(g.count) legs come from the same game (\(g[0].eventTitle)). Their outcomes are linked, so multiplying the odds misstates the real chance.")
        }
        let open = legs.filter { !$0.settled }
        if let weak = open.min(by: { $0.probNow < $1.probNow }), weak.probNow < 0.5, legs.count > 1 {
            out.append("Weakest leg: \(weak.pickLabel) at \(Int((weak.probNow * 100).rounded()))%.")
        }
        if legs.count >= 4 { out.append("\(legs.count) legs: every extra leg multiplies the risk. Most parlays this long miss.") }
        if payoutMultiple > 1, expectedValue < 0 {
            out.append("At today's prices the expected value is \(money(expectedValue)) per \(money(stake)) stake. Market spreads and fees take a cut on every leg.")
        }
        if legs.contains(where: { $0.probNow > 0.9 && !$0.settled }) {
            out.append("A leg above 90% adds little payout but still adds risk. It may not be worth including.")
        }
        return out
    }

    func money(_ v: Double) -> String {
        let s = String(format: "$%.2f", abs(v))
        return v < 0 ? "-" + s : s
    }

    // MARK: Games / live

    func game(for leg: ParlayLeg) -> Match? {
        let hay = (leg.eventTitle + " " + leg.marketTitle).lowercased()
        let tick = leg.eventTicker.uppercased()
        func hit(_ s: Side) -> Bool {
            let name = s.name.lowercased()
            if hay.contains(name) { return true }
            let parts = name.split(separator: " ").map(String.init)
            if let nick = parts.last, nick.count > 3, hay.contains(nick) { return true }
            let city = parts.dropLast().joined(separator: " ")
            if city.count > 3, hay.contains(city) { return true }
            let code = s.short.uppercased()
            if code.count >= 2, tick.contains(code) { return true }
            return false
        }
        return games.first { $0.sport.rawValue == leg.sport && hit($0.home) && hit($0.away) }
    }

    func liveLine(_ m: Match) -> String {
        "\(m.away.short) \(m.away.score) – \(m.home.score) \(m.home.short) · \(m.statusText)"
    }

    var hasLiveLegs: Bool { legs.contains { game(for: $0)?.state == .live } }

    func refresh() async {
        guard !legs.isEmpty else { return }
        let snapshot = legs.filter { !$0.isCustom }
        var fetched: [String: KalshiMarket] = [:]
        var ok = false
        await withTaskGroup(of: (String, KalshiMarket?).self) { group in
            for l in snapshot {
                group.addTask { (l.ticker, try? await KalshiService.shared.market(l.ticker)) }
            }
            for await (t, m) in group { if let m { fetched[t] = m; ok = true } }
        }
        if !snapshot.isEmpty { kalshiOK = ok }
        if ok {
            var next = legs
            for i in next.indices {
                if let m = fetched[next[i].ticker] {
                    next[i].probNow = m.prob(yes: next[i].yes)
                    next[i].status = m.status
                    next[i].result = m.result
                }
            }
            if next != legs { legs = next }
        }
        // today's games for the sports on the slip
        let sports = Set(legs.compactMap { $0.sportEnum })
        var found: [Match] = []
        let cal = Calendar.current
        let days = [Date(), cal.date(byAdding: .day, value: -1, to: Date()) ?? Date()]
        await withTaskGroup(of: [Match].self) { group in
            for s in sports { for d in days { group.addTask { (try? await ESPNService.shared.scoreboard(s, date: d)) ?? [] } } }
            for await list in group { found += list }
        }
        if !found.isEmpty { games = found }
        updatedAt = Date()
        await maybeLiveUpdate()
    }

    // MARK: AI

    private func context(live: Bool) -> String {
        var lines: [String] = []
        for (i, l) in legs.enumerated() {
            var s = "\(i + 1). \(l.pickLabel) — \(l.eventTitle) [\(l.marketTitle)]. Market chance when added \(Int(l.entryProb * 100))%, now \(Int(legProb(l) * 100))%."
            if let w = l.won { s += w ? " RESULT: WON." : " RESULT: LOST." }
            if let g = game(for: l) {
                switch g.state {
                case .live: s += " LIVE: \(liveLine(g))."
                case .finished: s += " FINAL: \(liveLine(g))."
                case .upcoming: s += " Starts \(g.start?.formatted(.dateTime.hour().minute()) ?? "soon")."
                }
            }
            lines.append(s)
        }
        return """
        Parlay with \(legs.count) legs, stake \(money(stake)), estimated payout \(money(payout)) if every leg wins at the prices paid.
        Combined chance from market prices (assuming independence): \(Int((combined * 100).rounded()))%.
        Legs:
        \(lines.joined(separator: "\n"))
        Warnings detected: \(flags.isEmpty ? "none" : flags.joined(separator: " | "))
        """
    }

    private static let system = """
    You are a sharp, honest sports betting analyst inside a scores app. The user builds parlays from Kalshi prediction-market prices. \
    Prices are the market's implied probabilities. You only know what is in the data provided, plus general sports knowledge; if you don't know \
    injuries or lineups, say so instead of guessing. Give a realistic reality check on the chance the whole parlay hits. Call out correlated legs, \
    the weakest leg, and any leg that is already won or lost. Plain text only, no markdown symbols, no headers. Use short paragraphs or "• " bullets. \
    Maximum 170 words. End with one line starting "Reality:" giving your honest overall chance as a range. You are not a financial advisor and never promise outcomes.
    """

    func runAnalysis() async {
        guard !legs.isEmpty else { return }
        analyzing = true; analysisError = nil
        defer { analyzing = false }
        do {
            let text = try await AIService.ask(system: Self.system,
                                               prompt: context(live: false) + "\n\nGive the reality check.")
            analysis = text; analysisAt = Date()
        } catch {
            analysisError = (error as? LocalizedError)?.errorDescription ?? "Couldn't reach the AI."
        }
    }

    /// Local live summary plus (with an API key) an automatic AI update when something meaningful changes.
    private func maybeLiveUpdate() async {
        let live = legs.filter { game(for: $0)?.state == .live }
        guard !live.isEmpty else { liveLocal = nil; liveAI = nil; return }
        var parts: [String] = []
        for l in live {
            guard let g = game(for: l) else { continue }
            let d = Int(((l.probNow - l.entryProb) * 100).rounded())
            let arrow = d > 0 ? "▲\(d)" : (d < 0 ? "▼\(abs(d))" : "–")
            parts.append("• \(l.pickLabel): \(Int((l.probNow * 100).rounded()))% (\(arrow) since added) · \(liveLine(g))")
        }
        liveLocal = parts.joined(separator: "\n")
        var sig = ""
        for l in live {
            sig += "\(l.ticker):\(Int(l.probNow * 20))"
            if let g = game(for: l) { sig += g.home.score + g.away.score + g.statusText }
        }
        let auto = UserDefaults.standard.object(forKey: "aiAutoLive") as? Bool ?? true
        guard AIService.hasKey, auto, sig != lastLiveSig, Date().timeIntervalSince(lastLiveAt) > 75 else { return }
        lastLiveSig = sig; lastLiveAt = Date()
        let prompt = context(live: true) + "\n\nThis is a live update. In under 90 words say what changed, which legs are on track or in trouble right now, and what to watch next. End with a line starting \"Reality:\"."
        if let text = try? await AIService.ask(system: Self.system, prompt: prompt, maxTokens: 400) {
            liveAI = text; liveAIAt = Date()
        }
    }
}
