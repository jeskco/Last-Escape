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
            .frame(width: width).padding(.vertical, 5)
            .foregroundStyle(on ? Neon.black : tint)
            .background(on ? AnyShapeStyle(tint) : AnyShapeStyle(tint.opacity(0.14)), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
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

    private enum PickGroup { case game, players }
    @State private var group: PickGroup = .game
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
                        winners = []; byCat = [:]; games = []; cur = nil; selected = nil; catIndex = 0; group = .game; failed = false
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
            selected = g.id; catIndex = 0; group = .game; propQuery = ""; showAllPlayers = false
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
            groupSwitch
            subChips
            Group {
                switch kind(catIndex) {
                case .game: gamePage(g)
                case .lines: linesPage(g, catIndex)
                case .props: propsPage(g, catIndex)
                case .lineup:
                    LineupBoard(sport: sport, away: g.away, home: g.home, awayShort: g.awayShort, homeShort: g.homeShort,
                                groups: Dictionary(cats.indices.filter(isPropCat).compactMap { i in catMarkets[i].map { (cats[i].label, $0) } }, uniquingKeysWith: { a, _ in a }),
                                order: cats.indices.filter { isPropCat($0) && catMarkets[$0] != nil }.map { cats[$0].label }) { m in toggle(m, g, yes: true) }
                }
            }
            .id("\(g.id)-\(catIndex)")
            .transition(.opacity)
            .frame(maxHeight: .infinity, alignment: .top)
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .glassTile(radius: 26)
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

    private var groupSwitch: some View {
        HStack(spacing: 0) {
            ForEach([(PickGroup.game, "GAME LINES", "scalemass.fill"), (PickGroup.players, "PLAYER PROPS", "person.fill")], id: \.1) { item in
                let on = group == item.0
                Button {
                    Haptic.tap(); Sfx.play(.app)
                    withAnimation(.snappy(duration: 0.2)) {
                        group = item.0
                        catIndex = item.0 == .game ? 0 : (playerCats.first ?? 0)
                        propQuery = ""; showAllPlayers = false
                    }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: item.2).font(.system(size: 12, weight: .bold))
                        Text(item.1).font(NF.title(15, .heavy)).tracking(1)
                    }
                    .frame(maxWidth: .infinity).frame(height: 36)
                    .foregroundStyle(on ? Neon.black : Color.white.opacity(0.75))
                    .background { if on { Capsule().fill(Color.white).matchedGeometryEffect(id: "grp", in: ns) } }
                }
                .buttonStyle(.plain)
                .disabled(item.0 == .players && playerCats.isEmpty)
                .opacity(item.0 == .players && playerCats.isEmpty ? 0.35 : 1)
            }
        }
        .padding(3)
        .background(Color.white.opacity(0.07), in: Capsule())
    }

    @ViewBuilder private var subChips: some View {
        let list = group == .game ? gameCats : playerCats
        if list.count > 1 {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(list, id: \.self) { i in
                        let on = catIndex == i
                        Button { Haptic.tap(); catIndex = i; propQuery = ""; showAllPlayers = false } label: {
                            Text(catName(i).uppercased()).font(NF.title(14, .heavy)).tracking(0.8)
                                .padding(.horizontal, 12).frame(height: 30)
                                .foregroundStyle(on ? Color.white : Color.white.opacity(0.6))
                                .background(Color.white.opacity(on ? 0.18 : 0.05), in: Capsule())
                                .overlay(Capsule().strokeBorder(Color.white.opacity(on ? 0.5 : 0.08)))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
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

    /// Big two-way button (team to win, over / under).
    private func bigChoice(_ title: String, sub: String, cents: Int, on: Bool, tint: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 2) {
                Text(title).font(NF.title(24, .black)).tracking(0.5).lineLimit(1).minimumScaleFactor(0.6)
                Text("\(cents)¢").font(NF.title(30, .black))
                Text(sub).font(NF.label(10.5, .heavy)).tracking(0.8).opacity(0.7)
            }
            .frame(maxWidth: .infinity).frame(height: 96)
            .foregroundStyle(on ? Neon.black : Color.white)
            .background(on ? AnyShapeStyle(tint) : AnyShapeStyle(Color.white.opacity(0.08)), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(on ? tint : Color.white.opacity(0.12), lineWidth: 1))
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

private struct LineupBoard: View {
    let sport: Sport
    let away: TeamInfo?
    let home: TeamInfo?
    let awayShort: String
    let homeShort: String
    let groups: [String: [KalshiMarket]]      // stat label -> markets
    let order: [String]
    let onPick: (KalshiMarket) -> Void
    @ObservedObject private var parlay = ParlayStore.shared
    @State private var stat = ""
    @State private var awayRoster: [RosterPlayer] = []
    @State private var homeRoster: [RosterPlayer] = []
    @State private var loaded = false
    @State private var detail: LineupPlayer?
    @State private var showBench = false

    private var activeStat: String { groups[stat] != nil ? stat : (order.first ?? "") }

    /// Players grouped by name for a stat.
    private func players(_ label: String) -> [String: [KalshiMarket]] {
        var d: [String: [KalshiMarket]] = [:]
        for m in groups[label] ?? [] { d[playerOf(m), default: []].append(m) }
        return d.mapValues { $0.sorted { (firstNumber(afterColon($0)) ?? 0) < (firstNumber(afterColon($1)) ?? 0) } }
    }

    private func norm(_ s: String) -> String { s.lowercased().filter { $0.isLetter || $0 == " " } }

    /// Starters = the five players with the biggest scoring lines on each roster, ordered by position.
    private func split(_ roster: [RosterPlayer]) -> (starters: [LineupPlayer], bench: [LineupPlayer]) {
        let current = players(activeStat)
        let rankSource = players(order.contains("Points") ? "Points" : (order.first ?? ""))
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

    var body: some View {
        let a = split(awayRoster), h = split(homeRoster)
        VStack(spacing: 12) {
            statPicker
            if !loaded {
                SkeletonCard(height: 420)
            } else if a.starters.isEmpty && h.starters.isEmpty {
                Text("Couldn't match Kalshi's players to the rosters yet. Use the stat tabs for this game.")
                    .font(NF.body(14)).foregroundStyle(Neon.textDim).multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity).neonCard(padding: 18)
            } else {
                VStack(spacing: 8) {
                    HStack(spacing: 6) {
                        teamHead(away, awayShort, tint: Color.white)
                        Color.clear.frame(width: 34)
                        teamHead(home, homeShort, tint: Color(white: 0.62))
                    }
                    .padding(.horizontal, 4)
                    ForEach(0..<max(a.starters.count, h.starters.count), id: \.self) { i in
                        ZStack {
                            HStack(spacing: 6) {
                                cell(i < a.starters.count ? a.starters[i] : nil, tint: Color.white, leading: true)
                                Color.clear.frame(width: 34)
                                cell(i < h.starters.count ? h.starters[i] : nil, tint: Color(white: 0.62), leading: false)
                            }
                            VStack(spacing: 0) {
                                Text("\(i + 1)").font(NF.title(18, .black)).foregroundStyle(Neon.black)
                            }
                            .frame(width: 30, height: 30)
                            .background(Color.white, in: Circle())
                            
                        }
                    }
                }
                bench(a.bench, h.bench)
            }
            Text("Starters are projected from Kalshi's biggest scoring lines and roster positions. Tap a player for their last 5 games.")
                .font(NF.label(10.5, .medium)).foregroundStyle(Neon.textFaint).multilineTextAlignment(.center).padding(.horizontal, 20)
        }
        .task(id: "\(away?.teamId ?? "")-\(home?.teamId ?? "")") {
            var x: [RosterPlayer] = [], y: [RosterPlayer] = []
            if let a = away { x = await RosterCache.shared.roster(sport, a.teamId) }
            if let h = home { y = await RosterCache.shared.roster(sport, h.teamId) }
            awayRoster = x; homeRoster = y
            withAnimation(.smooth(duration: 0.3)) { loaded = true }
        }
        .sheet(item: $detail) { p in
            ZStack {
                NeonBackground(sport: sport)
                ScrollView {
                    VStack(spacing: 12) {
                        PropPlayerCard(name: p.name, sport: sport, category: activeStat, markets: p.markets, onPick: onPick)
                    }
                    .padding(16).padding(.top, 10)
                }
            }
            .preferredColorScheme(.dark)
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
        }
    }

    private var statPicker: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(order, id: \.self) { l in
                    let on = activeStat == l
                    Button { Haptic.tap(); Sfx.play(.app); withAnimation(.smooth(duration: 0.25)) { stat = l } } label: {
                        Text(l.uppercased()).font(NF.title(14, .heavy)).tracking(0.8)
                            .padding(.horizontal, 11).padding(.vertical, 5)
                            .foregroundStyle(on ? Neon.black : Color.white.opacity(0.8))
                            .background(on ? AnyShapeStyle(Color.white) : AnyShapeStyle(Color.white.opacity(0.07)), in: Capsule())
                    }
                    .buttonStyle(PressStyle())
                }
            }
        }
    }

    private func teamHead(_ t: TeamInfo?, _ short: String, tint: Color) -> some View {
        HStack(spacing: 6) {
            LogoView(url: t?.logo, fallback: short, size: 26, sport: t != nil ? sport : nil, teamId: t?.teamId)
            Text(short).font(NF.title(20, .black)).tracking(0.6).foregroundStyle(tint)
        }
        .frame(maxWidth: .infinity)
    }

    private func best(_ ms: [KalshiMarket]) -> [KalshiMarket] {
        let real = ms.filter(isRealistic)
        return Array((real.isEmpty ? ms : real).sorted { abs($0.yesProb - 0.55) < abs($1.yesProb - 0.55) }.prefix(2))
            .sorted { (firstNumber(afterColon($0)) ?? 0) < (firstNumber(afterColon($1)) ?? 0) }
    }

    @ViewBuilder private func cell(_ p: LineupPlayer?, tint: Color, leading: Bool) -> some View {
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        if let p {
            let parts = p.name.split(separator: " ")
            let first = parts.first.map { String($0.prefix(1)) + "." } ?? ""
            let last = parts.dropFirst().joined(separator: " ")
            VStack(alignment: .leading, spacing: 7) {
                Button { Haptic.tap(); detail = p } label: {
                    HStack(spacing: 8) {
                        PlayerAvatar(name: p.name, sport: sport, size: 42).overlay(Circle().strokeBorder(tint.opacity(0.8), lineWidth: 1.5))
                        VStack(alignment: .leading, spacing: 0) {
                            Text(last.isEmpty ? p.name : "\(first) \(last)").font(NF.title(15, .heavy)).lineLimit(1).minimumScaleFactor(0.65)
                            Text(p.pos.isEmpty ? " " : p.pos.uppercased()).font(NF.label(9.5, .heavy)).tracking(1).foregroundStyle(Neon.textFaint)
                            if let pr = projection(p.markets) {
                                Text(String(format: "%.1f", pr)).font(NF.title(22, .black)).foregroundStyle(tint).padding(.top, -2)
                            }
                        }
                        Spacer(minLength: 0)
                    }
                }
                .buttonStyle(.plain)
                HStack(spacing: 5) {
                    ForEach(best(p.markets)) { m in
                        PickPill(top: (firstNumber(afterColon(m)).map { fmt($0) + "+" } ?? afterColon(m)), cents: Int((m.cost(yes: true) * 100).rounded()),
                                 on: parlay.has(m.ticker, yes: true), tint: Neon.win, width: 52) { onPick(m) }
                    }
                    Spacer(minLength: 0)
                }
            }
            .padding(9)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(shape.fill(LinearGradient(colors: [tint.opacity(0.16), tint.opacity(0.04)], startPoint: leading ? .leading : .trailing, endPoint: leading ? .trailing : .leading)))
            .overlay(shape.strokeBorder(tint.opacity(0.22)))
        } else {
            Color.clear.frame(maxWidth: .infinity)
        }
    }

    @ViewBuilder private func bench(_ a: [LineupPlayer], _ h: [LineupPlayer]) -> some View {
        if !a.isEmpty || !h.isEmpty {
            VStack(spacing: 8) {
                Button { Haptic.tap(); withAnimation(.smooth(duration: 0.3)) { showBench.toggle() } } label: {
                    HStack {
                        Text("BENCH").font(NF.title(17, .heavy)).tracking(1.4)
                        Text("\(a.count + h.count) players").font(NF.label(11, .medium)).foregroundStyle(Neon.textFaint)
                        Spacer()
                        Image(systemName: "chevron.down").font(.system(size: 12, weight: .heavy)).rotationEffect(.degrees(showBench ? 180 : 0))
                    }
                    .foregroundStyle(Neon.textDim)
                }
                .buttonStyle(.plain)
                if showBench {
                    HStack(alignment: .top, spacing: 8) {
                        benchColumn(a, tint: Color.white)
                        benchColumn(h, tint: Color(white: 0.62))
                    }
                    .transition(.opacity.combined(with: .offset(y: -6)))
                }
            }
            .neonCard(padding: 12)
        }
    }

    private func benchColumn(_ list: [LineupPlayer], tint: Color) -> some View {
        VStack(spacing: 6) {
            ForEach(list) { p in
                Button { Haptic.tap(); detail = p } label: {
                    HStack(spacing: 6) {
                        PlayerAvatar(name: p.name, sport: sport, size: 28)
                        VStack(alignment: .leading, spacing: -1) {
                            Text(p.name.split(separator: " ").last.map(String.init) ?? p.name).font(NF.body(13, .bold)).lineLimit(1)
                            Text(projection(p.markets).map { "PROJ " + String(format: "%.1f", $0) } ?? p.pos)
                                .font(NF.label(9.5, .heavy)).foregroundStyle(tint)
                        }
                        Spacer(minLength: 0)
                        if let m = best(p.markets).first {
                            PickPill(top: (firstNumber(afterColon(m)).map { fmt($0) + "+" } ?? ""), cents: Int((m.cost(yes: true) * 100).rounded()),
                                     on: parlay.has(m.ticker, yes: true), tint: Neon.win, width: 40) { onPick(m) }
                        }
                    }
                    .padding(6)
                    .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                }
                .buttonStyle(.plain)
            }
        }
        .frame(maxWidth: .infinity)
    }
}
