import SwiftUI

// MARK: - Shared pieces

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

// MARK: - Browser: list of games

struct MarketBrowserView: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var parlay = ParlayStore.shared
    @State private var sport: Sport = .nba
    @State private var games: [KalshiEvent] = []
    @State private var loading = true
    @State private var failed = false
    @State private var query = ""

    private var primary: KalshiService.Category? { KalshiService.categories(for: sport).first }

    private var shown: [KalshiEvent] {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        let list = q.isEmpty ? games : games.filter { g in
            g.title.lowercased().contains(q) || g.markets.contains { $0.yesLabel.lowercased().contains(q) }
        }
        return list.sorted { ($0.gameDate ?? .distantFuture) < ($1.gameDate ?? .distantFuture) }
    }

    private var grouped: [(String, [KalshiEvent])] {
        var order: [String] = []
        var dict: [String: [KalshiEvent]] = [:]
        for g in shown {
            let k = dayLabel(g.gameDate)
            if dict[k] == nil { order.append(k) }
            dict[k, default: []].append(g)
        }
        return order.map { ($0, dict[$0] ?? []) }
    }

    var body: some View {
        NavigationStack {
            ZStack {
                NeonBackground(sport: sport)
                ScrollView {
                    VStack(spacing: 12) {
                        HStack {
                            ScreenTitle(eyebrow: "Kalshi", title: "Find picks", subtitle: "Choose a game, then your picks")
                            Spacer()
                            Button { dismiss() } label: {
                                Image(systemName: "xmark").font(.system(size: 14, weight: .heavy))
                                    .frame(width: 38, height: 38).background(Color.white.opacity(0.1), in: Circle())
                            }.buttonStyle(PressStyle())
                        }
                        .padding(.horizontal, 20)
                        SportPicker(selection: $sport) { s in
                            Sfx.play(.app); Haptic.tap()
                            query = ""; failed = false
                            games = []
                            Task { await load(for: s) }
                        }
                        searchField
                        content
                    }
                    .containerRelativeFrame(.horizontal)
                    .padding(.vertical, 12).padding(.bottom, 90)
                    .animation(.smooth(duration: 0.3), value: games.map(\.id))
                    .animation(.smooth(duration: 0.25), value: query)
                }
                .refreshable { await load(for: sport, force: true) }
            }
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: KalshiEvent.self) { e in GameMarketsView(game: e, sport: sport) }
            .task { await load(for: sport) }
        }
        .overlay(alignment: .bottom) { doneBar }
        .preferredColorScheme(.dark)
        .scrollIndicators(.hidden)
    }

    @ViewBuilder private var content: some View {
        if loading && games.isEmpty { SkeletonList(count: 5, height: 104) }
        else if failed && games.isEmpty { message("Couldn't reach Kalshi. Pull down to retry.", "wifi.exclamationmark") }
        else if shown.isEmpty { message(query.isEmpty ? "No open games on Kalshi for this sport right now." : "Nothing matches “\(query)”.", "magnifyingglass") }
        else {
            ForEach(Array(grouped.enumerated()), id: \.element.0) { gi, group in
                VStack(spacing: 8) {
                    SectionTitle(text: group.0, trailing: "\(group.1.count) \(group.1.count == 1 ? "game" : "games")")
                    ForEach(Array(group.1.enumerated()), id: \.element.id) { i, g in gameCard(g).appear(i) }
                }
                .padding(.horizontal, 16)
            }
        }
    }

    private var searchField: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass").foregroundStyle(Neon.cyan)
            TextField("Search teams or players", text: $query)
                .font(NF.body(16, .medium)).textInputAutocapitalization(.never).autocorrectionDisabled()
            if !query.isEmpty {
                Button { query = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(Neon.textFaint) }
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 10)
        .background(Color.white.opacity(0.08), in: Capsule())
        .overlay(Capsule().strokeBorder(Color.white.opacity(0.12)))
        .padding(.horizontal, 16)
    }

    private func message(_ text: String, _ icon: String) -> some View {
        VStack(spacing: 10) {
            Image(systemName: icon).font(.system(size: 38)).foregroundStyle(Neon.gradientDiag)
            Text(text).font(NF.body(15)).foregroundStyle(Neon.textDim).multilineTextAlignment(.center)
        }
        .padding(.top, 40).padding(.horizontal, 30)
    }

    /// One game: tap the header for every market, or quick-pick a side right here.
    private func gameCard(_ g: KalshiEvent) -> some View {
        VStack(spacing: 10) {
            NavigationLink(value: g) {
                HStack(spacing: 8) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(g.cleanTitle).font(NF.body(16, .bold)).lineLimit(2).multilineTextAlignment(.leading)
                        Text("All picks for this game").font(NF.label(12, .medium)).foregroundStyle(Neon.textDim)
                    }
                    Spacer(minLength: 4)
                    Image(systemName: "chevron.right").font(.system(size: 12, weight: .bold)).foregroundStyle(Neon.textFaint)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            HStack(spacing: 8) {
                ForEach(Array(g.markets.prefix(2))) { m in
                    quickPick(m, game: g)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .neonCard(padding: 12)
    }

    private func quickPick(_ m: KalshiMarket, game: KalshiEvent) -> some View {
        let on = parlay.has(m.ticker, yes: true)
        return Button {
            Haptic.tap(); Sfx.play(.star)
            withAnimation(.snappy) { parlay.toggle(m, event: game, sport: sport, yes: true) }
        } label: {
            HStack(spacing: 6) {
                Text(m.yesLabel).font(NF.body(14, .bold)).lineLimit(1).minimumScaleFactor(0.7)
                Spacer(minLength: 2)
                Text("\(Int((m.cost(yes: true) * 100).rounded()))¢").font(NF.title(18, .heavy))
            }
            .padding(.horizontal, 12).padding(.vertical, 9)
            .frame(maxWidth: .infinity)
            .foregroundStyle(on ? Neon.black : Color.white)
            .background(on ? AnyShapeStyle(Neon.cyan) : AnyShapeStyle(Color.white.opacity(0.09)), in: RoundedRectangle(cornerRadius: 13, style: .continuous))
        }
        .buttonStyle(PressStyle())
        .animation(.snappy(duration: 0.2), value: on)
    }

    private var doneBar: some View {
        Button { Haptic.success(); dismiss() } label: {
            HStack {
                Image(systemName: "ticket.fill")
                Text(parlay.legs.isEmpty ? "DONE" : "VIEW SLIP · \(parlay.legs.count) \(parlay.legs.count == 1 ? "PICK" : "PICKS")")
                    .font(NF.title(19, .heavy)).tracking(1.2)
            }
            .foregroundStyle(Neon.black).frame(maxWidth: .infinity).padding(.vertical, 14)
            .background(Neon.gradient, in: Capsule())
            .shadow(color: Neon.cyan.opacity(0.35), radius: 14, y: 4)
        }
        .buttonStyle(PressStyle())
        .padding(.horizontal, 20).padding(.bottom, 10)
    }

    private func load(for s: Sport, force: Bool = false) async {
        guard let cat = KalshiService.categories(for: s).first else { return }
        if games.isEmpty { loading = true }
        failed = false
        do {
            let list = try await KalshiCatalog.shared.events(cat.series, force: force)
            if s == sport { games = list }
        } catch {
            if s == sport && games.isEmpty { failed = true }
        }
        loading = false
    }
}

// MARK: - One game: categories and markets

struct GameMarketsView: View {
    let game: KalshiEvent
    let sport: Sport
    @ObservedObject private var parlay = ParlayStore.shared
    @State private var data: [Int: [KalshiMarket]] = [:]
    @State private var loading = true
    @State private var catIndex = 0
    @State private var expanded: Set<Int> = []
    @Namespace private var ns

    private var cats: [KalshiService.Category] { KalshiService.categories(for: sport) }
    private var available: [Int] { cats.indices.filter { !(data[$0] ?? []).isEmpty } }

    private enum Kind { case winner, lines, props }
    private func kind(_ i: Int) -> Kind {
        if i == 0 { return .winner }
        let l = cats[i].label
        return ["Points", "Rebounds", "Assists", "3-Pointers", "Anytime TD", "Pass Yds", "Rush Yds", "Rec Yds", "Goals"].contains(l) ? .props : .lines
    }

    var body: some View {
        ZStack {
            NeonBackground(sport: sport)
            ScrollView {
                VStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(dayLabel(game.gameDate)).font(NF.label(11, .heavy)).tracking(2).foregroundStyle(Neon.cyan)
                        Text(game.cleanTitle).font(NF.title(32, .black)).tracking(0.4).fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 20)
                    if loading && data.count <= 1 { chipsPlaceholder }
                    else if available.count > 1 { chips }
                    if available.contains(catIndex) || catIndex == 0 {
                        Group { catContent(catIndex) }
                            .id(catIndex)
                            .transition(.opacity.combined(with: .offset(y: 8)))
                    }
                }
                .containerRelativeFrame(.horizontal)
                .padding(.top, 6).padding(.bottom, 90)
                .animation(.smooth(duration: 0.28), value: catIndex)
                .animation(.smooth(duration: 0.3), value: available)
            }
        }
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
    }

    private var chipsPlaceholder: some View {
        HStack(spacing: 8) {
            ForEach(0..<3, id: \.self) { _ in Capsule().fill(Color.white.opacity(0.07)).frame(width: 84, height: 30).shimmer().clipShape(Capsule()) }
        }
    }

    private var chips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(available, id: \.self) { i in
                    let on = catIndex == i
                    Button { Haptic.tap(); Sfx.play(.app); catIndex = i } label: {
                        HStack(spacing: 5) {
                            Text(cats[i].label.uppercased()).font(NF.title(16, .heavy)).tracking(1)
                            Text("\((data[i] ?? []).count)").font(NF.label(11, .bold))
                                .padding(.horizontal, 5).padding(.vertical, 1)
                                .background(on ? Color.black.opacity(0.18) : Color.white.opacity(0.1), in: Capsule())
                        }
                        .padding(.horizontal, 13).padding(.vertical, 6)
                        .foregroundStyle(on ? Neon.black : Color.white.opacity(0.85))
                        .background {
                            ZStack {
                                Capsule().fill(Color.white.opacity(0.07))
                                if on { Capsule().fill(Neon.cyan).matchedGeometryEffect(id: "catPill", in: ns) }
                            }
                        }
                    }
                    .buttonStyle(PressStyle())
                }
            }
            .padding(.horizontal, 16)
        }
    }

    @ViewBuilder private func catContent(_ i: Int) -> some View {
        let markets = data[i] ?? []
        switch kind(i) {
        case .winner:
            HStack(spacing: 10) {
                ForEach(Array(markets.prefix(2))) { m in sideCard(m) }
            }
            .padding(.horizontal, 16)
        case .props:
            VStack(spacing: 10) {
                let groups = playerGroups(markets)
                let open = expanded.contains(i)
                ForEach(Array((open ? groups : Array(groups.prefix(6))).enumerated()), id: \.element.0) { gi, g in
                    propCard(g.0, g.1).appear(gi)
                }
                moreButton(i, total: groups.count, shown: 6)
            }
            .padding(.horizontal, 16)
        case .lines:
            VStack(spacing: 8) {
                let open = expanded.contains(i)
                let list = open ? markets : Array(markets.prefix(8))
                VStack(spacing: 0) {
                    ForEach(Array(list.enumerated()), id: \.element.id) { idx, m in
                        lineRow(m)
                        if idx < list.count - 1 { Divider().overlay(Color.white.opacity(0.08)) }
                    }
                }
                .neonCard(padding: 12)
                moreButton(i, total: markets.count, shown: 8)
            }
            .padding(.horizontal, 16)
        }
    }

    @ViewBuilder private func moreButton(_ i: Int, total: Int, shown: Int) -> some View {
        if total > shown {
            let open = expanded.contains(i)
            Button {
                Haptic.tap()
                withAnimation(.smooth(duration: 0.3)) { if open { expanded.remove(i) } else { expanded.insert(i) } }
            } label: {
                Text(open ? "Show fewer" : "Show all \(total)").font(NF.title(16, .heavy)).tracking(1)
                    .foregroundStyle(Neon.cyan).frame(maxWidth: .infinity).padding(.vertical, 10)
                    .background(Neon.cyan.opacity(0.12), in: Capsule())
            }
            .buttonStyle(PressStyle())
        }
    }

    private func toggle(_ m: KalshiMarket, yes: Bool) {
        Haptic.tap(); Sfx.play(.star)
        withAnimation(.snappy) { parlay.toggle(m, event: game, sport: sport, yes: yes) }
    }

    private func cents(_ m: KalshiMarket, _ yes: Bool) -> Int { Int((m.cost(yes: yes) * 100).rounded()) }

    private func sideCard(_ m: KalshiMarket) -> some View {
        let on = parlay.has(m.ticker, yes: true)
        return Button { toggle(m, yes: true) } label: {
            VStack(spacing: 6) {
                Text(m.yesLabel).font(NF.title(22, .black)).tracking(0.4).lineLimit(2).multilineTextAlignment(.center).minimumScaleFactor(0.7)
                Text("\(cents(m, true))¢").font(NF.title(38, .black))
                Text("\(Int((m.yesProb * 100).rounded()))% CHANCE").font(NF.label(11, .heavy)).tracking(1)
                    .foregroundStyle(on ? Neon.black.opacity(0.7) : Neon.textDim)
            }
            .frame(maxWidth: .infinity).padding(.vertical, 18).padding(.horizontal, 8)
            .foregroundStyle(on ? Neon.black : Color.white)
            .background(on ? AnyShapeStyle(Neon.gradient) : AnyShapeStyle(Neon.surface.opacity(0.85)), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(Color.white.opacity(on ? 0 : 0.14)))
        }
        .buttonStyle(PressStyle())
        .animation(.snappy(duration: 0.2), value: on)
    }

    private func lineRow(_ m: KalshiMarket) -> some View {
        HStack(spacing: 8) {
            Text(m.yesLabel).font(NF.body(14, .semibold)).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            PickPill(top: "YES", cents: cents(m, true), on: parlay.has(m.ticker, yes: true), tint: Neon.win) { toggle(m, yes: true) }
            PickPill(top: "NO", cents: cents(m, false), on: parlay.has(m.ticker, yes: false), tint: Neon.loss) { toggle(m, yes: false) }
        }
        .padding(.vertical, 7)
    }

    private func playerGroups(_ ms: [KalshiMarket]) -> [(String, [KalshiMarket])] {
        var order: [String] = []
        var dict: [String: [KalshiMarket]] = [:]
        for m in ms {
            let name = m.yesLabel.split(separator: ":", maxSplits: 1).first.map { String($0).trimmingCharacters(in: .whitespaces) } ?? m.yesLabel
            if dict[name] == nil { order.append(name) }
            dict[name, default: []].append(m)
        }
        return order.map { ($0, dict[$0] ?? []) }
    }

    private func threshold(_ m: KalshiMarket) -> String {
        let parts = m.yesLabel.split(separator: ":", maxSplits: 1)
        return parts.count > 1 ? parts[1].trimmingCharacters(in: .whitespaces) : m.yesLabel
    }

    private func propCard(_ name: String, _ ms: [KalshiMarket]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(name).font(NF.body(15, .bold)).lineLimit(1)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(ms) { m in
                        PickPill(top: threshold(m).uppercased(), cents: cents(m, true), on: parlay.has(m.ticker, yes: true), tint: Neon.cyan, width: 84) {
                            toggle(m, yes: true)
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .neonCard(padding: 12)
    }

    private func load() async {
        var out: [Int: [KalshiMarket]] = [0: game.markets]
        let code = game.gameCode
        let list = cats
        await withTaskGroup(of: (Int, [KalshiMarket]).self) { group in
            for (i, c) in list.enumerated() where i > 0 {
                group.addTask {
                    let evs = (try? await KalshiCatalog.shared.events(c.series)) ?? []
                    return (i, evs.filter { $0.gameCode == code }.flatMap { $0.markets })
                }
            }
            for await (i, m) in group where !m.isEmpty { out[i] = m }
        }
        data = out
        loading = false
    }
}
