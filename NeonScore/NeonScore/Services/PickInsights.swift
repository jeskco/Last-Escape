import SwiftUI

/// AI breakdown of one specific pick: why it can hit and why it can miss, using the player's recent games and the opponent.
struct PickInsight: Codable, Hashable {
    var verdict: String          // LEAN HIT / COIN FLIP / LEAN MISS
    var summary: String
    var pros: [String]
    var cons: [String]
    var at: Date = Date()
}

struct GameStat: Hashable { let date: String; let opp: String; let value: Double }

extension PlayerCache.Entry {
    /// Recent games (newest last) for an ESPN game-log column such as "PTS".
    func games(_ label: String, limit: Int = 10) -> [GameStat] {
        guard let idx = labels.firstIndex(of: label) else { return [] }
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "MMM d yyyy"
        let now = Date(); let year = Calendar.current.component(.year, from: now)
        let dated: [(Date, GameStat)] = rows.compactMap { r in
            guard idx < r.stats.count, let rg = r.stats[idx].range(of: #"[0-9]+(\.[0-9]+)?"#, options: .regularExpression),
                  let v = Double(r.stats[idx][rg]) else { return nil }
            var d = f.date(from: "\(r.subtitle) \(year)") ?? .distantPast
            if d > now.addingTimeInterval(7 * 86400) { d = f.date(from: "\(r.subtitle) \(year - 1)") ?? d }
            return (d, GameStat(date: r.subtitle, opp: r.title, value: v))
        }
        return Array(dated.sorted { $0.0 > $1.0 }.prefix(limit).reversed()).map { $0.1 }
    }
}

@MainActor
final class PickInsights: ObservableObject {
    static let shared = PickInsights()
    @Published private(set) var items: [String: PickInsight] = [:]
    @Published private(set) var loading: Set<String> = []
    @Published var errors: [String: String] = [:]

    private let storeKey = "pickInsights"

    init() {
        if let d = UserDefaults.standard.data(forKey: storeKey),
           let v = try? JSONDecoder().decode([String: PickInsight].self, from: d) { items = v }
    }

    private func save() {
        if let d = try? JSONEncoder().encode(items) { UserDefaults.standard.set(d, forKey: storeKey) }
    }

    func insight(for leg: ParlayLeg) -> PickInsight? { items[leg.id] }
    func isLoading(_ leg: ParlayLeg) -> Bool { loading.contains(leg.id) }

    private func statLabel(_ ticker: String) -> String? {
        let t = ticker.uppercased()
        if t.contains("PTS") { return "PTS" }
        if t.contains("REB") { return "REB" }
        if t.contains("AST") { return "AST" }
        if t.contains("3PT") { return "3PT" }
        if t.contains("GOAL") { return "G" }
        return nil
    }

    func generate(_ leg: ParlayLeg, force: Bool = false) async {
        if !force, items[leg.id] != nil { return }
        guard !loading.contains(leg.id) else { return }
        guard AIService.hasKey else { errors[leg.id] = AIError.noKey.errorDescription; return }
        loading.insert(leg.id); errors[leg.id] = nil
        defer { loading.remove(leg.id) }

        let sport = leg.sportEnum
        let parts = leg.pickLabel.split(separator: ":", maxSplits: 1).map { String($0).trimmingCharacters(in: .whitespaces) }
        let isProp = parts.count == 2
        var facts: [String] = []
        facts.append("Pick: \(leg.pickLabel) — \(leg.yes ? "YES (it happens)" : "NO (it does not happen)")")
        facts.append("Game: \(leg.eventTitle.replacingOccurrences(of: "?", with: ""))")
        facts.append("Market: \(leg.marketTitle)")
        facts.append("Market chance now: \(Int((leg.probNow * 100).rounded()))% (when added: \(Int((leg.entryProb * 100).rounded()))%). Price paid: \(Int((leg.entryCost * 100).rounded())) cents.")
        if let sport { facts.append("League: \(sport.fullName)") }

        if isProp, let sport, let stat = statLabel(leg.ticker) {
            let e = await PlayerCache.shared.entry(name: parts[0], sport: sport)
            let games = e.games(stat, limit: 10)
            let line = parts[1].range(of: #"[0-9]+(\.[0-9]+)?"#, options: .regularExpression).flatMap { Double(parts[1][$0]) }
            if !games.isEmpty {
                let list = games.map { "\($0.date) \($0.opp): \(Int($0.value))" }.joined(separator: "; ")
                facts.append("\(parts[0]) \(stat) in last \(games.count) games (oldest to newest): \(list)")
                let avg = games.map(\.value).reduce(0, +) / Double(games.count)
                facts.append(String(format: "Average over those games: %.1f", avg))
                if let line {
                    let under = parts[1].lowercased().contains("under")
                    func ok(_ v: Double) -> Bool { under ? v < line : v >= line }
                    let hits = games.filter { ok($0.value) }.count
                    let l5 = games.suffix(5)
                    let verb = under ? "Stayed under" : "Cleared"
                    facts.append("\(verb) \(line.formatted()) in \(hits) of last \(games.count) games, and \(l5.filter { ok($0.value) }.count) of last \(l5.count).")
                }
            } else {
                facts.append("No recent game log was available for \(parts[0]).")
            }
        } else if let sport {
            // Team markets: add recent form for both sides if we can find them.
            facts.append("This is a team market in \(sport.fullName); use what you know about both teams' form, pace and matchup.")
        }

        let others = ParlayStore.shared.legs.filter { $0.id != leg.id }
        if !others.isEmpty {
            facts.append("Other legs in the same parlay: " + others.map { "\($0.pickLabel) (\($0.eventTitle.replacingOccurrences(of: "?", with: "")))" }.joined(separator: "; "))
        }

        let system = """
        You are the user's sharp best friend who bets for a living, advising on ONE leg of their parlay. You are NOT a yes-man: if the pick is bad, say to cut it. Never name the price provider or any company.
        Do not state the obvious or restate what they can see (the line, the market chance, the price, the player being good). Every point must be specific and useful: matchup, minutes and role, pace, rest, game script and blowout risk, usage, recent trend versus the line, and how this leg interacts with the other legs in the parlay (correlation, or fighting each other).
        Use the numbers provided first. You may add well-known context only if you are fairly sure; otherwise say it is unknown and say what to check before betting (for example injury report or starting lineup). Never invent stats, injuries or lineups. Your knowledge may be out of date, so avoid claiming current injuries or trades.
        Reply with ONLY compact JSON, no markdown, in exactly this shape:
        {"verdict":"LEAN HIT" | "COIN FLIP" | "LEAN MISS","summary":"your direct advice in one or two sentences, starting with KEEP, CUT or SWAP. For SWAP name the safer line.","pros":["reason it can hit",...],"cons":["reason it can miss",...]}
        Give 3 pros and 3 cons, each under 22 words, specific to this player or team and tonight's opponent. When the pick is NO, pros are reasons the NO wins. Be honest about the cons even when the verdict is positive.
        """
        do {
            let text = try await AIService.ask(system: system, prompt: facts.joined(separator: "\n"), maxTokens: 700)
            guard let s = text.firstIndex(of: "{"), let e = text.lastIndex(of: "}"),
                  let data = String(text[s...e]).data(using: .utf8),
                  let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { throw AIError.empty }
            let pros = (obj["pros"] as? [String]) ?? []
            let cons = (obj["cons"] as? [String]) ?? []
            items[leg.id] = PickInsight(verdict: (obj["verdict"] as? String ?? "COIN FLIP").uppercased(),
                                        summary: obj["summary"] as? String ?? "", pros: pros, cons: cons)
            save()
        } catch {
            errors[leg.id] = (error as? LocalizedError)?.errorDescription ?? "Couldn't reach the AI."
        }
    }
}

/// Why this pick can hit, why it can miss.
struct PickInsightView: View {
    let leg: ParlayLeg
    var accent: Color = Neon.cyan
    @ObservedObject private var ins = PickInsights.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let i = ins.insight(for: leg) {
                HStack {
                    Label("AI TAKE", systemImage: "sparkles").font(NF.label(10, .heavy)).tracking(1.4).foregroundStyle(accent)
                    Spacer()
                    Text(i.verdict).font(NF.title(14, .heavy)).tracking(0.8)
                        .padding(.horizontal, 9).padding(.vertical, 3)
                        .foregroundStyle(Neon.black).background(color(i.verdict), in: Capsule())
                }
                Text(i.summary).font(NF.body(14, .semibold)).fixedSize(horizontal: false, vertical: true)
                reasons("WHY IT CAN HIT", i.pros, Neon.win, "checkmark.circle.fill")
                reasons("WHY IT CAN MISS", i.cons, Neon.loss, "xmark.circle.fill")
                Button { Task { await ins.generate(leg, force: true) } } label: {
                    Text(ins.isLoading(leg) ? "REFRESHING…" : "REFRESH").font(NF.label(10.5, .heavy)).tracking(1.2).foregroundStyle(.white.opacity(0.55))
                }
                .buttonStyle(.plain).disabled(ins.isLoading(leg))
            } else {
                Button { Haptic.tap(); Task { await ins.generate(leg) } } label: {
                    HStack(spacing: 8) {
                        if ins.isLoading(leg) { ProgressView().tint(Neon.black) } else { Image(systemName: "sparkles") }
                        Text(ins.isLoading(leg) ? "ANALYZING THIS PICK…" : "WHY THIS PICK?").font(NF.title(16, .heavy)).tracking(1)
                    }
                    .foregroundStyle(Neon.black).frame(maxWidth: .infinity).padding(.vertical, 9)
                    .background(accent, in: Capsule())
                }
                .buttonStyle(PressStyle()).disabled(ins.isLoading(leg))
            }
            if let e = ins.errors[leg.id] { Text(e).font(NF.label(12, .semibold)).foregroundStyle(Neon.loss) }
        }
        .animation(.smooth(duration: 0.3), value: ins.items[leg.id])
    }

    private func color(_ v: String) -> Color { v.contains("HIT") ? Neon.win : (v.contains("MISS") ? Neon.loss : Neon.gold) }

    @ViewBuilder private func reasons(_ title: String, _ list: [String], _ tint: Color, _ icon: String) -> some View {
        if !list.isEmpty {
            VStack(alignment: .leading, spacing: 5) {
                Text(title).font(NF.label(10, .heavy)).tracking(1.4).foregroundStyle(tint)
                ForEach(Array(list.enumerated()), id: \.offset) { _, r in
                    HStack(alignment: .top, spacing: 7) {
                        Image(systemName: icon).font(.system(size: 12)).foregroundStyle(tint).padding(.top, 2)
                        Text(r).font(NF.body(13.5, .medium)).foregroundStyle(.white.opacity(0.92)).fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
    }
}
