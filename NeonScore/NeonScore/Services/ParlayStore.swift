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
    @Published var progress: [String: LegProgress] = [:]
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
        var sports = Set(legs.compactMap { $0.sportEnum })
        // imported props with no league: look at the basketball and hockey slates
        if legs.contains(where: { $0.isCustom && $0.sportEnum == nil && Self.statKind($0) != nil }) { sports.formUnion([.nba, .nhl]) }
        var found: [Match] = []
        let cal = Calendar.current
        let days = [Date(), cal.date(byAdding: .day, value: -1, to: Date()) ?? Date()]
        await withTaskGroup(of: [Match].self) { group in
            for s in sports { for d in days { group.addTask { (try? await ESPNService.shared.scoreboard(s, date: d)) ?? [] } } }
            for await list in group { found += list }
        }
        if !found.isEmpty { games = found }
        await updateProgress()
        updatedAt = Date()
        await maybeLiveUpdate()
    }

    // MARK: Live player progress

    private var boxCache: [String: (at: Date, final: Bool, data: [String: [String: String]])] = [:]

    static func statKind(_ l: ParlayLeg) -> String? {
        guard l.pickLabel.contains(":") else { return nil }          // player props only
        let t = l.ticker.uppercased()
        for k in ["PTS", "REB", "AST", "3PT"] where t.contains(k) { return k }
        if t.contains("GOAL") || t.hasSuffix("-G") { return "G" }
        let s = l.pickLabel.lowercased()
        if s.contains("point") { return "PTS" }
        if s.contains("rebound") { return "REB" }
        if s.contains("assist") { return "AST" }
        if s.contains("three") || s.contains("3-pt") || s.contains("3pt") { return "3PT" }
        if s.contains("goal") { return "G" }
        return nil
    }

    /// (number, mustStayUnder). "25+" and "Over 24.5" both need 25; "Under 24.5" and a NO on "25+" must stay below.
    static func target(_ l: ParlayLeg) -> (Double, Bool)? {
        let parts = l.pickLabel.split(separator: ":", maxSplits: 1).map(String.init)
        guard parts.count == 2, let r = parts[1].range(of: #"[0-9]+(\.[0-9]+)?"#, options: .regularExpression),
              let v = Double(parts[1][r]) else { return nil }
        let t = parts[1].lowercased()
        if t.contains("under") || !l.yes { return (v, true) }
        if t.contains("over") && !t.contains("+") { return (v.rounded(.down) + 1, false) }
        return (v, false)
    }

    private static func norm(_ s: String) -> String {
        String(s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil).lowercased().filter { $0.isLetter || $0 == " " })
            .trimmingCharacters(in: .whitespaces)
    }

    private func find(_ name: String, in box: [String: [String: String]]) -> [String: String]? {
        let want = Self.norm(name)
        guard !want.isEmpty else { return nil }
        var table: [String: [String: String]] = [:]
        for (k, v) in box { table[Self.norm(k)] = v }
        if let v = table[want] { return v }
        let w = want.split(separator: " ").map(String.init)
        guard let last = w.last else { return nil }
        let same = table.filter { $0.key.split(separator: " ").last.map(String.init) == last }
        if let first = w.first, w.count > 1, let hit = same.first(where: { $0.key.hasPrefix(String(first.prefix(1))) }) { return hit.value }
        return same.count == 1 ? same.first?.value : nil
    }

    private func box(for g: Match) async -> [String: [String: String]]? {
        if let c = boxCache[g.id], c.final || Date().timeIntervalSince(c.at) < 12 { return c.data }
        guard let d = try? await ESPNService.shared.boxPlayers(for: g) else { return boxCache[g.id]?.data }
        boxCache[g.id] = (Date(), g.state == .finished, d)
        return d
    }

    private func updateProgress() async {
        let props = legs.filter { Self.statKind($0) != nil && Self.target($0) != nil }
        guard !props.isEmpty else { if !progress.isEmpty { progress = [:] }; return }
        var next: [String: LegProgress] = [:]
        for l in props {
            guard let stat = Self.statKind(l), let (target, under) = Self.target(l) else { continue }
            var name = l.pickLabel.split(separator: ":", maxSplits: 1).first.map(String.init) ?? ""
            if let dot = name.lastIndex(of: "·") { name = String(name[name.index(after: dot)...]) }
            name = name.trimmingCharacters(in: .whitespaces)
            var candidates: [Match] = []
            if let g = game(for: l) { candidates = [g] }
            else if l.isCustom {
                candidates = games.filter {
                    ($0.state == .live || ($0.state == .finished && Date().timeIntervalSince($0.start ?? .distantPast) < 8 * 3600))
                        && (l.sportEnum == nil || $0.sport == l.sportEnum)
                }
            }
            for g in candidates where g.state != .upcoming {
                guard let b = await box(for: g), let row = find(name, in: b), let raw = row[stat] else { continue }
                let numeric = stat == "3PT" ? String(raw.split(separator: "-").first ?? "") : raw
                guard let cur = Double(numeric.trimmingCharacters(in: .whitespaces)) else { continue }
                next[l.id] = LegProgress(player: name, stat: stat, current: cur, target: target, under: under,
                                         isFinal: g.state == .finished, gameLine: liveLine(g))
                break
            }
        }
        if next != progress { progress = next }

        // Imported picks have no market to settle them, so settle from the box score.
        var updated = legs
        var changed = false
        for i in updated.indices where updated[i].isCustom && updated[i].result == nil {
            guard let p = progress[updated[i].id] else { continue }
            let ok: Bool? = p.under ? (p.reached ? false : (p.isFinal ? true : nil)) : (p.reached ? true : (p.isFinal ? false : nil))
            if let ok { updated[i].result = ok ? "yes" : "no"; changed = true }
        }
        if changed { legs = updated }
    }

    // MARK: AI

    private func context(live: Bool) -> String {
        var lines: [String] = []
        for (i, l) in legs.enumerated() {
            var s = "\(i + 1). \(l.pickLabel) — \(l.eventTitle) [\(l.marketTitle)]. Market chance when added \(Int(l.entryProb * 100))%, now \(Int(legProb(l) * 100))%."
            if let w = l.won { s += w ? " RESULT: WON." : " RESULT: LOST." }
            if let p = progress[l.id] {
                s += " LIVE STAT: \(p.player) has \(p.currentText) \(p.statName), needs \(p.under ? "to stay under" : "at least") \(p.targetText)\(p.isFinal ? " (game over)" : "")."
            }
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
    You are the user's sharp best friend who bets for a living, talking to them privately inside their scores app. You are NOT a yes-man. Your job is to help them make or save money on this parlay, not to make them feel good. \
    Never name the price provider or any company. Never restate things they can already see (the legs, the prices, the payout, the combined percentage) unless you are using a number to prove a point. \
    Say what you actually think and make a call. Be blunt, specific and a little funny, like a friend texting. If the parlay is bad, say so plainly and say why. If it is good, say that too and say what the only real risk is.
    Cover, in this order, only what matters:
    1. The call: start with "Verdict: PLAY IT", "Verdict: TRIM IT" or "Verdict: PASS" and one sentence why.
    2. The weakest leg and exactly what to do with it (cut it, swap it for a safer line, or keep it) and how that changes the odds of cashing. Name the leg.
    3. Correlation or false security: legs that are secretly the same bet, legs that fight each other, or a leg that looks safe but is not (injury or minutes risk, blowout and garbage-time risk, back-to-back, matchup).
    4. Whether the payout is worth the risk, and stake advice (for example, cut the stake, or this is a small-stake lotto ticket only).
    5. If games are live: what to do right now (hold, hedge, or let it ride), based on the live stats and the clock.
    Use only the data given plus general sports knowledge. If you don't know injuries or lineups, say that is the one thing to check before locking it in. Do not invent stats. \
    Plain text only, no markdown symbols, no headers. Short paragraphs or "• " bullets. Maximum 150 words. End with one line starting "Reality:" with your honest overall chance as a range. You are not a financial advisor and never promise outcomes.
    """

    func runAnalysis() async {
        guard !legs.isEmpty else { return }
        analyzing = true; analysisError = nil
        defer { analyzing = false }
        do {
            let text = try await AIService.ask(system: Self.system,
                                               prompt: context(live: false) + "\n\nGive me your honest call on this parlay.")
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
        let prompt = context(live: true) + "\n\nThis is a live update. In under 80 words tell me what to do right now (hold, hedge or let it ride) and which leg is the one to sweat. Skip anything I can see on screen. End with a line starting \"Reality:\"."
        if let text = try? await AIService.ask(system: Self.system, prompt: prompt, maxTokens: 400) {
            liveAI = text; liveAIAt = Date()
        }
    }
}
