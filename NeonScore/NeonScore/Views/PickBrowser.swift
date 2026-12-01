import SwiftUI

// MARK: - Helpers

/// A tappable price chip: "YES 56¢".
struct PickPill: View {
    let top: String
    let cents: Int
    let on: Bool
    let tint: Color
    var width: CGFloat = 58
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: -1) {
                Text(top).font(NF.label(10, .heavy)).tracking(0.8).lineLimit(1).minimumScaleFactor(0.7)
                Text("\(cents)¢").font(NF.title(17, .heavy))
            }
            .frame(width: width).padding(.vertical, 6)
            .foregroundStyle(on ? Neon.black : tint)
            .background(on ? AnyShapeStyle(tint) : AnyShapeStyle(tint.opacity(0.14)), in: Capsule())
        }
        .buttonStyle(PressStyle())
        .animation(.snappy(duration: 0.2), value: on)
    }
}

private func dayLabel(_ d: Date?) -> String {
    guard let d else { return "UPCOMING" }
    let cal = Calendar.current
    if cal.isDateInToday(d) { return "TODAY" }
    if cal.isDateInTomorrow(d) { return "TOMORROW" }
    return d.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day()).uppercased()
}

private func firstNumber(_ s: String) -> Double? {
    guard let r = s.range(of: #"[0-9]+(\.[0-9]+)?"#, options: .regularExpression) else { return nil }
    return Double(s[r])
}

private func fmt(_ d: Double) -> String { d == d.rounded() ? String(Int(d)) : String(format: "%.1f", d) }

/// "Stephen Curry: 25+" -> "25+"
private func afterColon(_ m: KalshiMarket) -> String {
    let parts = m.yesLabel.split(separator: ":", maxSplits: 1)
    return parts.count > 1 ? parts[1].trimmingCharacters(in: .whitespaces) : m.yesLabel
}

private func pct(_ p: Double) -> Int { Int((p * 100).rounded()) }

/// Picks with roughly a 45-88% chance are the realistic ones; everything else is an alternate line.
private func isRealistic(_ m: KalshiMarket) -> Bool { (0.45...0.88).contains(m.yesProb) }

/// Stat value where the market's chance crosses 50% (a PrizePicks-style projection).
private func projection(_ ms: [KalshiMarket]) -> Double? {
    let pts = ms.compactMap { m -> (Double, Double)? in
        guard let x = firstNumber(afterColon(m)) else { return nil }
        return (x, m.yesProb)
    }.sorted { $0.0 < $1.0 }
    guard pts.count >= 2 else { return nil }
    for i in 0..<(pts.count - 1) {
        let (x1, p1) = pts[i], (x2, p2) = pts[i + 1]
        if p1 >= 0.5 && p2 <= 0.5 && p1 != p2 { return x1 + (x2 - x1) * (p1 - 0.5) / (p1 - p2) }
    }
    return (pts.first?.1 ?? 0) < 0.5 ? pts.first?.0 : pts.last?.0
}

/// One Kalshi game with everything resolved for display.
private struct GameInfo: Identifiable {
    var id: String { event.ticker }
    let event: KalshiEvent
    let awayName: String
    let homeName: String
    let awayCode: String
    let homeCode: String
    let awayMarket: KalshiMarket?
    let homeMarket: KalshiMarket?
    let away: TeamInfo?
    let home: TeamInfo?
    var awayShort: String { away?.short ?? awayCode }
    var homeShort: String { home?.short ?? homeCode }
}

// MARK: - Browser

struct MarketBrowserView: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var parlay = ParlayStore.shared
    @ObservedObject private var app = AppStore.shared
    @State private var sport: Sport = .nba
    @State private var winners: [KalshiEvent] = []
    @State private var byCat: [Int: [KalshiEvent]] = [:]
    @State private var selected: String?
    @State private var catIndex = 0
    @State private var loading = true
    @State private var failed = false
    @State private var propQuery = ""
    @State private var expandedAlt: Set<String> = []
    @State private var showAllPlayers = false
    // Derived once per change instead of on every render (this is what keeps scrolling smooth).
    @State private var games: [GameInfo] = []
    @State private var cur: GameInfo?
    @State private var catMarkets: [Int: [KalshiMarket]] = [:]
    @State private var spreadTxt: String?
    @State private var totalTxt: String?
    @State private var showSlip = false
    @Namespace private var ns

    private var cats: [KalshiService.Category] { KalshiService.categories(for: sport) }
    private let lineupIndex = 100
    private var defaultCat: Int { 0 }
    private func isPropCat(_ i: Int) -> Bool { cats.indices.contains(i) && i > 0 && ["Points", "Rebounds", "Assists", "3-Pointers", "Anytime TD", "Pass Yds", "Rush Yds", "Rec Yds", "Goals"].contains(cats[i].label) }

    // MARK: Derived data

    private func rebuildGames() {
        games = winners.sorted { ($0.gameDate ?? .distantFuture) < ($1.gameDate ?? .distantFuture) }.map(build)
        if selected == nil || !games.contains(where: { $0.id == selected }) { selected = games.first?.id }
        rebuildSelected()
    }

    private func rebuildSelected() {
        guard let g = games.first(where: { $0.id == selected }) ?? games.first else {
            cur = nil; catMarkets = [:]; spreadTxt = nil; totalTxt = nil; return
        }
        cur = g
        var out: [Int: [KalshiMarket]] = [0: g.event.markets]
        for i in cats.indices where i > 0 {
            let ms = (byCat[i] ?? []).filter { $0.gameCode == g.event.gameCode }.flatMap { $0.markets }
            if !ms.isEmpty { out[i] = ms }
        }
        catMarkets = out
        if let m = mainLine(out[1] ?? []), let n = firstNumber(m.yesLabel) {
            let l = m.yesLabel.lowercased()
            let who = l.contains(g.awayName.lowercased()) ? g.awayShort : (l.contains(g.homeName.lowercased()) ? g.homeShort : "")
            spreadTxt = "\(who) -\(fmt(n))".trimmingCharacters(in: .whitespaces)
        } else { spreadTxt = nil }
        if sport != .atp, sport != .wta, let m = mainLine(out[2] ?? []), let n = firstNumber(m.yesLabel) {
            totalTxt = "O/U \(fmt(n))"
        } else { totalTxt = nil }
        if catIndex == lineupIndex { if defaultCat != lineupIndex { catIndex = 0 } }
        else if !(out.keys.contains(catIndex)) { catIndex = defaultCat }
    }

    private func build(_ e: KalshiEvent) -> GameInfo {
        let title = e.cleanTitle
        let at = title.components(separatedBy: " at ")
        let vs = title.components(separatedBy: " vs ")
        let parts = at.count == 2 ? at : (vs.count == 2 ? vs : [title, ""])
        let rest = String(e.gameCode.dropFirst(7))
        let suffixes = e.markets.map { $0.ticker.split(separator: "-").last.map(String.init) ?? "" }
        var awayCode = "", homeCode = ""
        for s in suffixes where !s.isEmpty {
            if rest.hasPrefix(s) && awayCode.isEmpty { awayCode = s } else if rest.hasSuffix(s) { homeCode = s }
        }
        if awayCode.isEmpty || homeCode.isEmpty, suffixes.count == 2 { awayCode = suffixes[0]; homeCode = suffixes[1] }
        let aM = e.markets.first { ($0.ticker.split(separator: "-").last.map(String.init) ?? "") == awayCode } ?? e.markets.first
        let hM = e.markets.first { ($0.ticker.split(separator: "-").last.map(String.init) ?? "") == homeCode && $0.ticker != aM?.ticker }
            ?? (e.markets.count > 1 ? e.markets[1] : nil)
        return GameInfo(event: e, awayName: parts[0], homeName: parts.count > 1 ? parts[1] : "",
                        awayCode: awayCode, homeCode: homeCode, awayMarket: aM, homeMarket: hM,
                        away: team(parts[0], awayCode), home: parts.count > 1 ? team(parts[1], homeCode) : nil)
    }

    private func team(_ name: String, _ code: String) -> TeamInfo? {
        let pool = app.teamDirectory.values.filter { $0.sport == sport }
        let n = name.lowercased()
        if !code.isEmpty, let t = pool.first(where: { $0.short.uppercased() == code.uppercased() }) { return t }
        if let t = pool.first(where: { $0.name.lowercased() == n }) { return t }
        if !n.isEmpty, let t = pool.first(where: { $0.name.lowercased().hasPrefix(n) }) { return t }
        return pool.first { t in
            guard let last = t.name.lowercased().split(separator: " ").last else { return false }
            return n.contains(last)
        }
    }

    private func mainLine(_ ms: [KalshiMarket]) -> KalshiMarket? {
        ms.min { abs($0.yesProb - 0.5) < abs($1.yesProb - 0.5) }
    }

    private enum Kind { case game, lines, props, lineup }
    private func kind(_ i: Int) -> Kind {
        if i == lineupIndex { return .lineup }
        if i == 0 || !cats.indices.contains(i) { return .game }
        return ["Points", "Rebounds", "Assists", "3-Pointers", "Anytime TD", "Pass Yds", "Rush Yds", "Rec Yds", "Goals"].contains(cats[i].label) ? .props : .lines
    }

    // MARK: Body

    @StateObject private var ex = ExpandController<PickPanel>()

    struct PickPanel: Equatable { let name: String; let cat: Int }

    private func isPlayerKind(_ i: Int) -> Bool { i == lineupIndex || kind(i) == .props }

    private var gameCats: [Int] { cats.indices.filter { catMarkets[$0] != nil && !isPropCat($0) } }
    private var playerCats: [Int] {
        var l = cats.indices.filter { isPropCat($0) && catMarkets[$0] != nil }
        if !sport.isTennis, !l.isEmpty { l.insert(lineupIndex, at: 0) }
        return l
    }

    private func catName(_ i: Int) -> String { i == 0 ? "Moneyline" : (i == lineupIndex ? "Lineup" : cats[i].label) }

    var body: some View {
        ZStack {
            NeonBackground(sport: sport)
            VStack(spacing: 10) {
                TopBand(title: "Find picks") {
                    BandButton(icon: "xmark") { dismiss() }
                } extra: {
                    SportPicker(selection: $sport, onChange: { s in
                        Sfx.play(.app); Haptic.tap(); ex.close(animated: false)
                        winners = []; byCat = [:]; games = []; cur = nil; selected = nil; catIndex = 0; failed = false
                        Task { await load(for: s) }
                    }, inset: 0)
                }
                .closesPanel(ex.isOpen) { ex.close() }
                ExpandHost(ex: ex, title: { $0.name }) { content } detail: { p in
                    if let g = cur {
                        ScrollView {
                            PropPlayerCard(name: p.name, sport: sport, category: cats.indices.contains(p.cat) ? cats[p.cat].label : "",
                                           markets: playerGroups(catMarkets[p.cat] ?? []).first(where: { $0.0 == p.name })?.1 ?? []) { m in toggle(m, g, yes: true) }
                                .padding(10)
                        }
                        .scrollIndicators(.hidden)
                    }
                }
                doneBar
            }
        }
        .preferredColorScheme(.dark)
        .scrollIndicators(.hidden)
        .sheet(isPresented: $showSlip) { SlipSheet(onDone: { dismiss() }) }
        .onChange(of: app.teamDirectory.count) { _, _ in rebuildGames() }
        .task { await load(for: sport) }
    }

    @ViewBuilder private var content: some View {
        if loading && games.isEmpty {
            VStack(spacing: 10) { SkeletonCard(height: 60); SkeletonCard(height: 360) }.padding(.horizontal, 16)
        } else if failed && games.isEmpty { message("Couldn't reach Kalshi. Check your connection and switch sports to retry.", "wifi.exclamationmark") }
        else if games.isEmpty { message("No open games on Kalshi for this sport right now.", "sportscourt") }
        else {
            VStack(spacing: 10) {
                strip
                if let g = cur {
                    mainCard(g).id(g.id).transition(.opacity)
                }
            }
            .padding(.horizontal, 16)
            .animation(.snappy(duration: 0.2), value: selected)
        }
    }

    private func message(_ text: String, _ icon: String) -> some View {
        EmptyNote(icon: icon, text: text)
    }

    // MARK: Games

    private var strip: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) { ForEach(games) { g in stripChip(g).id(g.id) } }
                    .padding(.vertical, 2)
            }
            .frame(height: 58)
            .onChange(of: selected) { _, id in if let id { withAnimation(.snappy) { proxy.scrollTo(id, anchor: .center) } } }
        }
    }

    private func stripChip(_ g: GameInfo) -> some View {
        let on = g.id == cur?.id
        return Button {
            Haptic.tap(); Sfx.play(.app)
            selected = g.id; catIndex = 0; propQuery = ""; showAllPlayers = false
            rebuildSelected()
        } label: {
            HStack(spacing: 8) {
                HStack(spacing: -8) {
                    LogoView(url: g.away?.logo, fallback: g.awayShort, size: 28, sport: g.away != nil ? sport : nil, teamId: g.away?.teamId)
                    LogoView(url: g.home?.logo, fallback: g.homeShort, size: 28, sport: g.home != nil ? sport : nil, teamId: g.home?.teamId)
                }
                VStack(alignment: .leading, spacing: 0) {
                    Text("\(g.awayShort) @ \(g.homeShort)").font(NF.title(15, .heavy)).tracking(0.5).lineLimit(1)
                    Text(dayLabel(g.event.gameDate)).font(NF.label(9.5, .heavy)).tracking(1).foregroundStyle(Neon.textDim)
                }
            }
            .padding(.horizontal, 12).frame(height: 54)
            .foregroundStyle(.white)
            .background(Color.white.opacity(on ? 0.16 : 0.06), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Color.white.opacity(on ? 0.55 : 0.1), lineWidth: on ? 1.4 : 1))
        }
        .buttonStyle(PressStyle())
    }

    // MARK: The one big card

    private func mainCard(_ g: GameInfo) -> some View {
        VStack(spacing: 10) {
            matchHeader(g)
            tabRow
            Group {
                switch kind(catIndex) {
                case .game: gamePage(g)
                case .lines: linesPage(g, catIndex)
                case .props, .lineup:
                    PlayersBoard(sport: sport, away: g.away, home: g.home, awayShort: g.awayShort, homeShort: g.homeShort,
                                 groups: Dictionary(cats.indices.filter(isPropCat).compactMap { i in catMarkets[i].map { (cats[i].label, $0) } }, uniquingKeysWith: { a, _ in a }),
                                 stat: cats.indices.contains(catIndex) ? cats[catIndex].label : "",
                                 onPick: { m in toggle(m, g, yes: true) },
                                 onOpen: { name in ex.open(PickPanel(name: name, cat: catIndex), frameID: "row-\(name)") })
                }
            }
            .id("\(g.id)-\(catIndex)")
            .transition(.opacity)
            .frame(maxHeight: .infinity, alignment: .top)
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .glassTile(radius: 26)
        .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
        .animation(.snappy(duration: 0.2), value: catIndex)
    }

    private func matchHeader(_ g: GameInfo) -> some View {
        let a = g.awayMarket?.yesProb ?? 0.5, h = g.homeMarket?.yesProb ?? 0.5
        let total = max(0.01, a + h)
        return VStack(spacing: 8) {
            HStack(spacing: 0) {
                teamSide(g.away, code: g.awayCode, short: g.awayShort, p: g.awayMarket?.yesProb, trailing: false)
                VStack(spacing: 2) {
                    Text(dayLabel(g.event.gameDate)).font(NF.label(10, .heavy)).tracking(1.2).foregroundStyle(Neon.textDim)
                    if let s = spreadTxt { Text(s).font(NF.title(15, .heavy)) }
                    if let t = totalTxt { Text(t).font(NF.label(11, .semibold)).foregroundStyle(Neon.textDim) }
                }
                .frame(width: 92)
                teamSide(g.home, code: g.homeCode, short: g.homeShort, p: g.homeMarket?.yesProb, trailing: true)
            }
            GeometryReader { geo in
                HStack(spacing: 3) {
                    Capsule().fill(Color.white.opacity(0.9)).frame(width: max(6, (geo.size.width - 3) * a / total))
                    Capsule().fill(Color.white.opacity(0.28))
                }
            }
            .frame(height: 5)
        }
    }

    private func teamSide(_ t: TeamInfo?, code: String, short: String, p: Double?, trailing: Bool) -> some View {
        HStack(spacing: 8) {
            if !trailing { LogoView(url: t?.logo, fallback: code, size: 44, sport: t != nil ? sport : nil, teamId: t?.teamId) }
            VStack(alignment: trailing ? .trailing : .leading, spacing: -2) {
                Text(short).font(NF.title(22, .black)).tracking(0.5)
                Text(p.map { "\(pct($0))%" } ?? "–").font(NF.title(26, .black))
            }
            .frame(maxWidth: .infinity, alignment: trailing ? .trailing : .leading)
            if trailing { LogoView(url: t?.logo, fallback: code, size: 44, sport: t != nil ? sport : nil, teamId: t?.teamId) }
        }
        .frame(maxWidth: .infinity)
    }

    /// One plain text-tab row: game lines first, then the player stats.
    private var tabRow: some View {
        let list = cats.indices.filter { catMarkets[$0] != nil }
        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 18) {
                ForEach(list, id: \.self) { i in
                    let on = catIndex == i
                    Button { Haptic.tap(); Sfx.play(.app); catIndex = i; propQuery = ""; showAllPlayers = false } label: {
                        VStack(spacing: 4) {
                            Text((i == 0 ? "GAME" : cats[i].label).uppercased()).font(NF.title(17, .heavy)).tracking(0.8)
                                .foregroundStyle(on ? Color.white : Color.white.opacity(0.45))
                            Capsule().fill(on ? Color.white : Color.clear).frame(height: 2)
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 4)
        }
    }

    // MARK: Pages

    private func toggle(_ m: KalshiMarket, _ g: GameInfo, yes: Bool) {
        Haptic.tap(); Sfx.play(.star)
        withAnimation(.snappy) { parlay.toggle(m, event: g.event, sport: sport, yes: yes) }
    }

    private func caption(_ t: String) -> some View {
        Text(t).font(NF.label(11, .heavy)).tracking(1.4).foregroundStyle(Neon.textDim).frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Wide capsule choice (team to win, over / under): name on the left, price on the right.
    private func bigChoice(_ title: String, sub: String, cents: Int, on: Bool, tint: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                VStack(alignment: .leading, spacing: -1) {
                    Text(title).font(NF.title(22, .black)).tracking(0.4).lineLimit(1).minimumScaleFactor(0.6)
                    Text(sub).font(NF.label(10, .heavy)).tracking(0.6).opacity(0.65).lineLimit(1)
                }
                Spacer(minLength: 2)
                Text("\(cents)¢").font(NF.title(24, .black))
            }
            .padding(.horizontal, 18).frame(maxWidth: .infinity).frame(height: 62)
            .foregroundStyle(on ? Neon.black : Color.white)
            .background(on ? AnyShapeStyle(tint) : AnyShapeStyle(Color.white.opacity(0.09)), in: Capsule())
            .overlay(Capsule().strokeBorder(on ? tint : Color.white.opacity(0.14), lineWidth: 1))
        }
        .buttonStyle(PressStyle())
        .animation(.snappy(duration: 0.18), value: on)
    }

    private func gamePage(_ g: GameInfo) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                caption("WHO WINS")
                HStack(spacing: 10) {
                    if let m = g.awayMarket { bigChoice(g.awayShort, sub: "\(pct(m.yesProb))% to win", cents: Int((m.cost(yes: true) * 100).rounded()), on: parlay.has(m.ticker, yes: true), tint: .white) { toggle(m, g, yes: true) } }
                    if let m = g.homeMarket { bigChoice(g.homeShort, sub: "\(pct(m.yesProb))% to win", cents: Int((m.cost(yes: true) * 100).rounded()), on: parlay.has(m.ticker, yes: true), tint: .white) { toggle(m, g, yes: true) } }
                }
                let spreads = (catMarkets[1] ?? []).filter(isRealistic).sorted { abs($0.yesProb - 0.5) < abs($1.yesProb - 0.5) }
                if !spreads.isEmpty {
                    caption("SPREAD · LIKELY TO HIT")
                    VStack(spacing: 0) {
                        ForEach(Array(spreads.prefix(3).enumerated()), id: \.element.id) { i, m in
                            lineRow(m, g)
                            if i < min(3, spreads.count) - 1 { Divider().overlay(Color.white.opacity(0.08)) }
                        }
                    }
                }
                if let t = mainLine(catMarkets[2] ?? []), sport != .atp, sport != .wta {
                    caption("TOTAL · \(t.yesLabel.uppercased())")
                    HStack(spacing: 10) {
                        bigChoice("OVER", sub: "\(pct(t.yesProb))%", cents: Int((t.cost(yes: true) * 100).rounded()), on: parlay.has(t.ticker, yes: true), tint: Neon.win) { toggle(t, g, yes: true) }
                        bigChoice("UNDER", sub: "\(100 - pct(t.yesProb))%", cents: Int((t.cost(yes: false) * 100).rounded()), on: parlay.has(t.ticker, yes: false), tint: Neon.loss) { toggle(t, g, yes: false) }
                    }
                }
            }
        }
        .scrollIndicators(.hidden)
    }

    private func lineRow(_ m: KalshiMarket, _ g: GameInfo) -> some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 1) {
                Text(m.yesLabel).font(NF.body(15, .semibold)).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                Text("\(pct(m.yesProb))% chance").font(NF.label(11, .heavy)).foregroundStyle(isRealistic(m) ? Neon.win : Neon.textFaint)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            PickPill(top: "YES", cents: Int((m.cost(yes: true) * 100).rounded()), on: parlay.has(m.ticker, yes: true), tint: Neon.win) { toggle(m, g, yes: true) }
            PickPill(top: "NO", cents: Int((m.cost(yes: false) * 100).rounded()), on: parlay.has(m.ticker, yes: false), tint: Neon.loss) { toggle(m, g, yes: false) }
        }
        .padding(.vertical, 8)
    }

    /// Spreads and totals: realistic lines first, alternates after.
    private func linesPage(_ g: GameInfo, _ cat: Int) -> some View {
        let all = catMarkets[cat] ?? []
        let real = all.filter(isRealistic).sorted { abs($0.yesProb - 0.62) < abs($1.yesProb - 0.62) }
        let alt = all.filter { !isRealistic($0) }.sorted { abs($0.yesProb - 0.5) < abs($1.yesProb - 0.5) }
        let key = "\(g.id)-\(cat)"
        let open = expandedAlt.contains(key)
        return ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                if !real.isEmpty {
                    caption("LIKELY TO HIT")
                    VStack(spacing: 0) {
                        ForEach(Array(real.enumerated()), id: \.element.id) { i, m in
                            lineRow(m, g)
                            if i < real.count - 1 { Divider().overlay(Color.white.opacity(0.08)) }
                        }
                    }
                }
                if !alt.isEmpty {
                    Button {
                        Haptic.tap()
                        withAnimation(.snappy(duration: 0.25)) { if open { expandedAlt.remove(key) } else { expandedAlt.insert(key) } }
                    } label: {
                        HStack {
                            Text("ALT LINES · \(alt.count)").font(NF.title(15, .heavy)).tracking(1)
                            Spacer()
                            Image(systemName: open ? "chevron.up" : "chevron.down").font(.system(size: 12, weight: .bold))
                        }
                        .padding(.horizontal, 14).frame(height: 42)
                        .background(Color.white.opacity(0.07), in: Capsule())
                    }
                    .buttonStyle(PressStyle())
                    .padding(.top, 4)
                    if open {
                        VStack(spacing: 0) {
                            ForEach(Array(alt.enumerated()), id: \.element.id) { i, m in
                                lineRow(m, g).opacity(0.9)
                                if i < alt.count - 1 { Divider().overlay(Color.white.opacity(0.06)) }
                            }
                        }
                    }
                }
            }
        }
        .scrollIndicators(.hidden)
    }

    // MARK: Props: jumbo player tiles, tap one for the full breakdown

    private func playerGroups(_ ms: [KalshiMarket]) -> [(String, [KalshiMarket])] {
        var order: [String] = []
        var dict: [String: [KalshiMarket]] = [:]
        for m in ms {
            let name = m.yesLabel.split(separator: ":", maxSplits: 1).first.map { String($0).trimmingCharacters(in: .whitespaces) } ?? m.yesLabel
            if dict[name] == nil { order.append(name) }
            dict[name, default: []].append(m)
        }
        let groups = order.map { ($0, (dict[$0] ?? []).sorted { (firstNumber(afterColon($0)) ?? 0) < (firstNumber(afterColon($1)) ?? 0) }) }
        return groups.sorted { a, b in
            let ar = a.1.contains(where: isRealistic), br = b.1.contains(where: isRealistic)
            return ar && !br
        }
    }

    private func propsPage(_ g: GameInfo, _ cat: Int) -> some View {
        let q = propQuery.trimmingCharacters(in: .whitespaces).lowercased()
        let groups = playerGroups(catMarkets[cat] ?? []).filter { q.isEmpty || $0.0.lowercased().contains(q) }
        return VStack(spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(Neon.textDim).font(.system(size: 13))
                TextField("Find a player", text: $propQuery).font(NF.body(15, .medium))
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
            }
            .padding(.horizontal, 12).frame(height: 36)
            .background(Color.white.opacity(0.07), in: Capsule())
            if groups.isEmpty {
                Text("No players match.").font(NF.body(14)).foregroundStyle(Neon.textDim).frame(maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                        ForEach(groups, id: \.0) { grp in
                            Button { ex.open(PickPanel(name: grp.0, cat: cat), frameID: "pl-\(grp.0)") } label: { playerTile(grp.0, grp.1, cat) }
                                .buttonStyle(PressStyle())
                                .reportFrame("pl-\(grp.0)")
                        }
                    }
                }
                .scrollIndicators(.hidden)
            }
        }
    }

    private func playerTile(_ name: String, _ ms: [KalshiMarket], _ cat: Int) -> some View {
        let main = ms.min { abs($0.yesProb - 0.5) < abs($1.yesProb - 0.5) }
        let picked = ms.contains { parlay.has($0.ticker, yes: true) || parlay.has($0.ticker, yes: false) }
        return VStack(spacing: 5) {
            HStack(spacing: 8) {
                PlayerAvatar(name: name, sport: sport, size: 44)
                Text(name).font(NF.body(14, .heavy)).lineLimit(2).multilineTextAlignment(.leading).minimumScaleFactor(0.8)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            HStack {
                if let main, let n = firstNumber(afterColon(main)) {
                    Text("\(fmt(n))+").font(NF.title(24, .black))
                    Text(cats[cat].label.uppercased()).font(NF.label(9.5, .heavy)).tracking(0.8).foregroundStyle(Neon.textDim)
                    Spacer(minLength: 0)
                    Text("\(pct(main.yesProb))%").font(NF.title(18, .heavy)).foregroundStyle(isRealistic(main) ? Neon.win : Neon.textDim)
                }
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity)
        .background(Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(picked ? Neon.win.opacity(0.9) : Color.white.opacity(0.1), lineWidth: picked ? 1.5 : 1))
        .overlay(alignment: .topTrailing) {
            if picked { Image(systemName: "checkmark.circle.fill").font(.system(size: 14)).foregroundStyle(Neon.win).padding(6) }
        }
    }

    // MARK: Done bar

    private var doneBar: some View {
        Button { Haptic.success(); if parlay.legs.isEmpty { dismiss() } else { showSlip = true } } label: {
            HStack(spacing: 8) {
                Image(systemName: "ticket.fill")
                Text(parlay.legs.isEmpty ? "DONE" : "VIEW SLIP")
                    .font(NF.title(19, .heavy)).tracking(1.2)
                if !parlay.legs.isEmpty {
                    Text("\(parlay.legs.count)").font(NF.title(16, .heavy)).foregroundStyle(Neon.black)
                        .frame(minWidth: 26, minHeight: 26).background(Color.white, in: Circle())
                }
            }
            .foregroundStyle(.white).frame(maxWidth: .infinity).frame(height: 54)
            .background(Color.white.opacity(0.12), in: Capsule())
            .overlay(Capsule().strokeBorder(Color.white.opacity(0.4), lineWidth: 1))
        }
        .buttonStyle(PressStyle())
        .padding(.horizontal, 20).padding(.bottom, 8)
    }

    private func load(for s: Sport, force: Bool = false) async {
        guard let first = KalshiService.categories(for: s).first else { return }
        if winners.isEmpty { loading = true }
        failed = false
        Task { await app.loadTeamDirectory() }
        do {
            let list = try await KalshiCatalog.shared.events(first.series, force: force)
            guard s == sport else { return }
            winners = list
            rebuildGames()
        } catch {
            if s == sport && winners.isEmpty { failed = true }
        }
        loading = false
        // the other series (spread, total, props) fill in behind the scenes
        let all = KalshiService.categories(for: s)
        await withTaskGroup(of: (Int, [KalshiEvent]).self) { group in
            for (i, c) in all.enumerated() where i > 0 {
                group.addTask { (i, (try? await KalshiCatalog.shared.events(c.series, force: force)) ?? []) }
            }
            for await (i, evs) in group where s == sport { byCat[i] = evs; rebuildSelected() }
        }
    }
}

// MARK: - Player card: photo, projection, last-5 bar chart, realistic then alt picks

private struct Game5: Identifiable { let id: Int; let date: String; let opp: String; let value: Double }

private struct PropPlayerCard: View {
    let name: String
    let sport: Sport
    let category: String
    let markets: [KalshiMarket]            // sorted by threshold, low to high
    let onPick: (KalshiMarket) -> Void
    @ObservedObject private var parlay = ParlayStore.shared
    @State private var entry: PlayerCache.Entry?
    @State private var loaded = false
    @State private var focus: Double?

    private var real: [KalshiMarket] { markets.filter(isRealistic) }
    private var alt: [KalshiMarket] { markets.filter { !isRealistic($0) } }
    private var main: KalshiMarket? { markets.min { abs($0.yesProb - 0.5) < abs($1.yesProb - 0.5) } }
    private var line: Double? { focus ?? main.flatMap { firstNumber(afterColon($0)) } }

    private var statLabel: String? {
        switch category {
        case "Points": return "PTS"
        case "Rebounds": return "REB"
        case "Assists": return "AST"
        case "3-Pointers": return "3PT"
        case "Goals": return "G"
        default: return nil
        }
    }

    private var last5: [Game5] {
        guard let e = entry, let label = statLabel, let idx = e.labels.firstIndex(of: label) else { return [] }
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "MMM d yyyy"
        let now = Date(); let year = Calendar.current.component(.year, from: now)
        let dated: [(Date, GameLogRow, Double)] = e.rows.compactMap { r in
            guard idx < r.stats.count, let v = firstNumber(r.stats[idx]) else { return nil }
            var d = f.date(from: "\(r.subtitle) \(year)") ?? .distantPast
            if d > now.addingTimeInterval(7 * 86400) { d = f.date(from: "\(r.subtitle) \(year - 1)") ?? d }
            return (d, r, v)
        }
        let recent = Array(dated.sorted { $0.0 > $1.0 }.prefix(5).reversed())
        return recent.enumerated().map { Game5(id: $0.offset, date: $0.element.1.subtitle, opp: $0.element.1.title, value: $0.element.2) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                PlayerAvatar(name: name, sport: sport, size: 58)
                    .overlay(Circle().strokeBorder(Color.white.opacity(0.25), lineWidth: 1.5))
                VStack(alignment: .leading, spacing: 2) {
                    Text(name).font(NF.title(22, .heavy)).tracking(0.3).lineLimit(1).minimumScaleFactor(0.75)
                    Text(category.uppercased()).font(NF.label(11, .heavy)).tracking(1.4).foregroundStyle(Neon.textDim)
                }
                Spacer(minLength: 4)
                if let p = projection(markets) {
                    VStack(alignment: .trailing, spacing: -4) {
                        Text("PROJ").font(NF.label(10, .heavy)).tracking(1.4).foregroundStyle(Neon.textFaint)
                        Text(String(format: "%.1f", p)).font(NF.title(36, .black)).foregroundStyle(.white)
                    }
                }
            }
            if statLabel != nil { lastFive }
            pickRow("LIKELY", real, tint: Neon.win, width: 70)
            if !alt.isEmpty { pickRow("ALTS", alt, tint: Color.white.opacity(0.7), width: 64) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .neonCard(padding: 14)
        .task(id: name) {
            entry = await PlayerCache.shared.entry(name: name, sport: sport)
            withAnimation(.smooth(duration: 0.3)) { loaded = true }
        }
    }

    @ViewBuilder private var lastFive: some View {
        let games = last5
        if !loaded {
            RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.white.opacity(0.06)).frame(height: 150).shimmer()
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        } else if games.isEmpty {
            HStack(spacing: 8) {
                if let m = main {
                    Text("KALSHI LINE").font(NF.label(10, .heavy)).tracking(1.2).foregroundStyle(Neon.textFaint)
                    Text(chipLabel(m)).font(NF.title(22, .heavy))
                    Text("\(pct(m.yesProb))% to hit").font(NF.label(12, .heavy)).foregroundStyle(isRealistic(m) ? Neon.win : Neon.textDim)
                }
                Spacer()
                Text("no recent games found").font(NF.label(10, .medium)).foregroundStyle(Neon.textFaint)
            }
            .padding(12)
            .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        } else {
            let hits = line.map { l in games.filter { $0.value >= l }.count } ?? 0
            VStack(spacing: 8) {
                HStack {
                    Text("LAST 5 GAMES").font(NF.label(11, .heavy)).tracking(1.4).foregroundStyle(Neon.textDim)
                    Spacer()
                    if let l = line {
                        Text("\(hits)/\(games.count) cleared \(fmt(l))+").font(NF.title(15, .heavy)).tracking(0.5)
                            .foregroundStyle(hits >= 3 ? Neon.win : Neon.loss)
                            .padding(.horizontal, 9).padding(.vertical, 3)
                            .background((hits >= 3 ? Neon.win : Neon.loss).opacity(0.15), in: Capsule())
                    }
                }
                BarChart5(games: games, line: line)
            }
            .padding(12)
            .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Color.white.opacity(0.07)))
        }
    }

    private func chipLabel(_ m: KalshiMarket) -> String {
        if let n = firstNumber(afterColon(m)) { return fmt(n) + "+" }
        return afterColon(m)
    }

    @ViewBuilder private func pickRow(_ title: String, _ list: [KalshiMarket], tint: Color, width: CGFloat) -> some View {
        if !list.isEmpty {
            VStack(alignment: .leading, spacing: 5) {
                Text(title).font(NF.label(10, .heavy)).tracking(1.4).foregroundStyle(Neon.textFaint)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(list) { m in
                            PickPill(top: chipLabel(m), cents: Int((m.cost(yes: true) * 100).rounded()), on: parlay.has(m.ticker, yes: true), tint: tint, width: width) {
                                withAnimation(.smooth(duration: 0.3)) { focus = firstNumber(afterColon(m)) }
                                onPick(m)
                            }
                        }
                    }
                }
            }
        }
    }
}

/// Five themed bars (oldest to newest) with a dashed line at the prop line. Opponent and date sit under each bar.
private struct BarChart5: View {
    let games: [Game5]
    let line: Double?
    @State private var grown = false
    private let chartH: CGFloat = 104

    var body: some View {
        let top = max(games.map(\.value).max() ?? 1, line ?? 0) * 1.18
        VStack(spacing: 6) {
            ZStack(alignment: .bottom) {
                HStack(alignment: .bottom, spacing: 9) {
                    ForEach(games) { g in
                        let ok = line.map { g.value >= $0 } ?? true
                        let h = max(8, chartH * CGFloat(g.value / max(top, 1)))
                        VStack(spacing: 3) {
                            Text(fmt(g.value)).font(NF.title(16, .heavy)).foregroundStyle(ok ? Neon.win : Neon.loss)
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .fill(ok ? AnyShapeStyle(LinearGradient(colors: [Neon.win, Neon.win.opacity(0.4)], startPoint: .top, endPoint: .bottom))
                                         : AnyShapeStyle(LinearGradient(colors: [Neon.loss.opacity(0.9), Neon.loss.opacity(0.3)], startPoint: .top, endPoint: .bottom)))
                                .frame(height: grown ? h : 4)
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
                .frame(height: chartH + 20, alignment: .bottom)
                if let l = line {
                    let y = chartH * CGFloat(l / max(top, 1))
                    ZStack(alignment: .trailing) {
                        Rectangle().fill(Color.clear).frame(height: 1)
                            .overlay(DashLine().stroke(Color.white.opacity(0.75), style: StrokeStyle(lineWidth: 1.2, dash: [5, 4])))
                        Text(fmt(l)).font(NF.label(10, .heavy)).foregroundStyle(Neon.black)
                            .padding(.horizontal, 5).padding(.vertical, 1).background(Color.white, in: Capsule())
                    }
                    .offset(y: -y)
                    .opacity(grown ? 1 : 0)
                }
            }
            .frame(height: chartH + 20)
            HStack(alignment: .top, spacing: 9) {
                ForEach(games) { g in
                    VStack(spacing: 0) {
                        Text(g.opp.isEmpty ? "–" : g.opp.uppercased()).font(NF.label(11, .heavy)).foregroundStyle(.white.opacity(0.9)).lineLimit(1).minimumScaleFactor(0.7)
                        Text(g.date).font(NF.label(9.5, .medium)).foregroundStyle(Neon.textFaint).lineLimit(1)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
        }
        .animation(.smooth(duration: 0.35), value: line)
        .onAppear { withAnimation(.spring(response: 0.6, dampingFraction: 0.78).delay(0.05)) { grown = true } }
    }
}

private struct DashLine: Shape {
    func path(in r: CGRect) -> Path { var p = Path(); p.move(to: CGPoint(x: 0, y: r.midY)); p.addLine(to: CGPoint(x: r.maxX, y: r.midY)); return p }
}


// MARK: - Lineup board: starters side by side (1-5), bench below

private func playerOf(_ m: KalshiMarket) -> String {
    m.yesLabel.split(separator: ":", maxSplits: 1).first.map { String($0).trimmingCharacters(in: .whitespaces) } ?? m.yesLabel
}

private func posRank(_ pos: String) -> Double {
    switch pos.uppercased() {
    case "PG": return 1
    case "G", "SG": return 2
    case "GF", "SF": return 3
    case "F": return 3.5
    case "PF": return 4
    case "FC", "C": return 5
    default: return 3
    }
}

private actor RosterCache {
    static let shared = RosterCache()
    private var cache: [String: [RosterPlayer]] = [:]
    func roster(_ sport: Sport, _ id: String) async -> [RosterPlayer] {
        let key = "\(sport.rawValue)|\(id)"
        if let c = cache[key] { return c }
        let r = (try? await ESPNService.shared.roster(sport: sport, teamId: id)) ?? []
        if !r.isEmpty { cache[key] = r }
        return r
    }
}

private struct LineupPlayer: Identifiable {
    let name: String
    let pos: String
    let markets: [KalshiMarket]       // for the selected stat, sorted by threshold
    var id: String { name }
}

private struct PlayersBoard: View {
    let sport: Sport
    let away: TeamInfo?
    let home: TeamInfo?
    let awayShort: String
    let homeShort: String
    let groups: [String: [KalshiMarket]]      // stat label -> markets
    let stat: String
    let onPick: (KalshiMarket) -> Void
    let onOpen: (String) -> Void
    @ObservedObject private var parlay = ParlayStore.shared
    @State private var awayRoster: [RosterPlayer] = []
    @State private var homeRoster: [RosterPlayer] = []
    @State private var loaded = false
    @State private var side = 0

    private func players(_ label: String) -> [String: [KalshiMarket]] {
        var d: [String: [KalshiMarket]] = [:]
        for m in groups[label] ?? [] { d[playerOf(m), default: []].append(m) }
        return d.mapValues { $0.sorted { (firstNumber(afterColon($0)) ?? 0) < (firstNumber(afterColon($1)) ?? 0) } }
    }

    private func norm(_ s: String) -> String { s.lowercased().filter { $0.isLetter || $0 == " " } }

    /// Starters = the five players with the biggest scoring lines on a roster, ordered by position; the rest are bench.
    private func split(_ roster: [RosterPlayer]) -> (starters: [LineupPlayer], bench: [LineupPlayer]) {
        let current = players(stat)
        let rankSource = players(groups["Points"] != nil ? "Points" : (groups.keys.sorted().first ?? ""))
        var found: [(RosterPlayer, [KalshiMarket])] = []
        for r in roster {
            if let ms = current[current.keys.first { norm($0) == norm(r.name) } ?? ""] { found.append((r, ms)) }
        }
        func proj(_ r: RosterPlayer) -> Double {
            let k = rankSource.keys.first { norm($0) == norm(r.name) }
            return k.flatMap { projection(rankSource[$0] ?? []) } ?? 0
        }
        let ranked = found.sorted { proj($0.0) > proj($1.0) }
        let starters = ranked.prefix(5).sorted { posRank($0.0.pos) < posRank($1.0.pos) }
        let bench = ranked.dropFirst(5)
        return (starters.map { LineupPlayer(name: $0.0.name, pos: $0.0.pos, markets: $0.1) },
                bench.map { LineupPlayer(name: $0.0.name, pos: $0.0.pos, markets: $0.1) })
    }

    /// Three lines around where Kalshi has the player for today (closest to a coin flip), low to high.
    private func three(_ ms: [KalshiMarket]) -> [KalshiMarket] {
        Array(ms.sorted { abs($0.yesProb - 0.5) < abs($1.yesProb - 0.5) }.prefix(3))
            .sorted { (firstNumber(afterColon($0)) ?? 0) < (firstNumber(afterColon($1)) ?? 0) }
    }

    var body: some View {
        let a = split(awayRoster), h = split(homeRoster)
        let cur = side == 0 ? a : h
        let matched = !(a.starters.isEmpty && h.starters.isEmpty)
        VStack(spacing: 8) {
            teamSwitch
            if !loaded {
                ProgressView().tint(.white).frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    VStack(spacing: 0) {
                        if matched {
                            ForEach(Array(cur.starters.enumerated()), id: \.element.id) { i, p in
                                row(p, number: i + 1)
                            }
                            if !cur.bench.isEmpty {
                                Text("BENCH").font(NF.label(11, .heavy)).tracking(1.6).foregroundStyle(Neon.textDim)
                                    .frame(maxWidth: .infinity, alignment: .leading).padding(.top, 14).padding(.bottom, 2)
                                ForEach(cur.bench) { p in row(p, number: nil) }
                            }
                        } else {
                            // rosters did not match Kalshi's names: still list every player with a line
                            let all = players(stat).map { LineupPlayer(name: $0.key, pos: "", markets: $0.value) }
                                .sorted { (projection($0.markets) ?? 0) > (projection($1.markets) ?? 0) }
                            ForEach(all) { p in row(p, number: nil) }
                        }
                    }
                }
                .scrollIndicators(.hidden)
            }
        }
        .task(id: "\(away?.teamId ?? "")-\(home?.teamId ?? "")") {
            var x: [RosterPlayer] = [], y: [RosterPlayer] = []
            if let a = away { x = await RosterCache.shared.roster(sport, a.teamId) }
            if let h = home { y = await RosterCache.shared.roster(sport, h.teamId) }
            awayRoster = x; homeRoster = y
            withAnimation(.snappy(duration: 0.2)) { loaded = true }
        }
    }

    private var teamSwitch: some View {
        HStack(spacing: 8) {
            ForEach([(0, away, awayShort), (1, home, homeShort)], id: \.0) { item in
                let on = side == item.0
                Button { Haptic.tap(); withAnimation(.snappy(duration: 0.2)) { side = item.0 } } label: {
                    HStack(spacing: 6) {
                        LogoView(url: item.1?.logo, fallback: item.2, size: 24, sport: item.1 != nil ? sport : nil, teamId: item.1?.teamId)
                        Text(item.2).font(NF.title(18, .black)).tracking(0.6)
                    }
                    .frame(maxWidth: .infinity).frame(height: 38)
                    .foregroundStyle(on ? Color.white : Color.white.opacity(0.5))
                    .background(Color.white.opacity(on ? 0.14 : 0.04), in: Capsule())
                    .overlay(Capsule().strokeBorder(Color.white.opacity(on ? 0.5 : 0.08)))
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func row(_ p: LineupPlayer, number: Int?) -> some View {
        let last = p.name.split(separator: " ").dropFirst().joined(separator: " ")
        return VStack(spacing: 0) {
            HStack(spacing: 8) {
                Button { Haptic.tap(); onOpen(p.name) } label: {
                    HStack(spacing: 8) {
                        PlayerAvatar(name: p.name, sport: sport, size: 38)
                        VStack(alignment: .leading, spacing: 0) {
                            Text(last.isEmpty ? p.name : last).font(NF.title(17, .heavy)).lineLimit(1).minimumScaleFactor(0.6)
                            Text([p.pos.uppercased(), projection(p.markets).map { String(format: "%.1f", $0) }].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · "))
                                .font(NF.label(10.5, .heavy)).tracking(0.5).foregroundStyle(Neon.textDim).lineLimit(1)
                        }
                        Spacer(minLength: 0)
                    }
                }
                .buttonStyle(.plain)
                .frame(maxWidth: .infinity, alignment: .leading)
                HStack(spacing: 5) {
                    ForEach(three(p.markets)) { m in capsule(m) }
                }
            }
            .frame(height: 58)
            .reportFrame("row-\(p.name)")
            Rectangle().fill(Color.white.opacity(0.07)).frame(height: 1)
        }
    }

    private func capsule(_ m: KalshiMarket) -> some View {
        let on = parlay.has(m.ticker, yes: true)
        let line = firstNumber(afterColon(m)).map { fmt($0) + "+" } ?? afterColon(m)
        return Button { onPick(m) } label: {
            VStack(spacing: -1) {
                Text(line).font(NF.title(16, .heavy))
                Text("\(Int((m.cost(yes: true) * 100).rounded()))¢").font(NF.label(10.5, .heavy)).opacity(on ? 0.7 : 0.6)
            }
            .frame(width: 54, height: 42)
            .foregroundStyle(on ? Neon.black : Color.white)
            .background(on ? AnyShapeStyle(Neon.win) : AnyShapeStyle(Color.white.opacity(0.09)), in: Capsule())
            .overlay(Capsule().strokeBorder(on ? Neon.win : Color.white.opacity(0.14)))
        }
        .buttonStyle(PressStyle())
        .animation(.snappy(duration: 0.18), value: on)
    }
}
