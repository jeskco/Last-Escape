import SwiftUI

// MARK: - Parlay Builder tab

struct ParlayView: View {
    var active: Bool
    @ObservedObject private var store = ParlayStore.shared
    @State private var showBrowser = false
    @State private var showAI = false
    private let stakes: [Double] = [5, 10, 25, 50, 100]

    var body: some View {
        NavigationStack {
            ZStack {
                NeonBackground()
                ScrollView {
                    VStack(spacing: 16) {
                        header
                        addButton
                        if store.legs.isEmpty { emptyState } else {
                            legsSection
                            summaryCard
                            if store.hasLiveLegs { liveCard }
                            realityCard
                            disclaimer
                        }
                    }
                    .containerRelativeFrame(.horizontal)
                    .padding(.vertical, 10).padding(.bottom, 30)
                }
                .refreshable { await store.refresh() }
            }
            .toolbar(.hidden, for: .navigationBar)
            .sheet(isPresented: $showBrowser) { MarketBrowserView() }
            .sheet(isPresented: $showAI) { AIKeySheet() }
            .task(id: active) {
                guard active else { return }
                while !Task.isCancelled {
                    await store.refresh()
                    try? await Task.sleep(nanoseconds: 20_000_000_000)
                }
            }
        }
    }

    // MARK: Pieces

    private var header: some View {
        HStack(alignment: .center) {
            ScreenTitle(title: "Parlay", subtitle: "Kalshi prices · AI reality check")
            Spacer(minLength: 0)
            Button { Haptic.tap(); showAI = true } label: {
                Image(systemName: AIService.hasKey ? "sparkles" : "key.fill")
                    .font(.system(size: 16, weight: .bold)).foregroundStyle(AIService.hasKey ? Neon.cyan : Neon.gold)
                    .frame(width: 42, height: 42)
                    .background(Color.white.opacity(0.08), in: Circle())
                    .overlay(Circle().strokeBorder(Color.white.opacity(0.14)))
            }
            .buttonStyle(PressStyle())
        }
        .padding(.horizontal, 20)
    }

    private var addButton: some View {
        Button { Sfx.play(.whoosh); Haptic.tap(); showBrowser = true } label: {
            HStack(spacing: 8) {
                Image(systemName: "plus.circle.fill").font(.system(size: 18, weight: .bold))
                Text(store.legs.isEmpty ? "FIND PICKS ON KALSHI" : "ADD MORE PICKS").font(NF.title(19, .heavy)).tracking(1.2)
            }
            .foregroundStyle(Neon.black)
            .frame(maxWidth: .infinity).padding(.vertical, 13)
            .background(Neon.gradient, in: Capsule())
            .shadow(color: Neon.cyan.opacity(0.3), radius: 12, y: 4)
        }
        .buttonStyle(PressStyle())
        .padding(.horizontal, 16)
    }

    private var emptyState: some View {
        VStack(spacing: 12) {
            Image(systemName: "ticket.fill").font(.system(size: 50)).foregroundStyle(Neon.gradientDiag)
            Text("Build your parlay").font(NF.title(28, .heavy)).tracking(0.6)
            Text("Pick winners, spreads, totals and player props from live Kalshi markets. NeonScore tracks every leg, shows the real chance it all hits, and updates as the games play.")
                .font(NF.body(15)).foregroundStyle(Neon.textDim).multilineTextAlignment(.center)
        }
        .padding(.horizontal, 30).padding(.top, 30)
    }

    private var legsSection: some View {
        VStack(spacing: 10) {
            SectionTitle(text: "Your slip", trailing: "\(store.legs.count) \(store.legs.count == 1 ? "leg" : "legs")")
            ForEach(Array(store.legs.enumerated()), id: \.element.id) { i, l in legRow(l).appear(i) }
            Button(role: .destructive) { Haptic.tap(); withAnimation(.snappy) { store.clear() } } label: {
                Text("Clear slip").font(NF.label(13, .heavy)).foregroundStyle(Neon.loss.opacity(0.9))
            }
            .padding(.top, 2)
        }
        .padding(.horizontal, 16)
        .animation(.snappy, value: store.legs)
    }

    private func probColor(_ p: Double) -> Color { p >= 0.65 ? Neon.win : (p >= 0.4 ? Neon.gold : Neon.loss) }

    private func legRow(_ l: ParlayLeg) -> some View {
        let p = store.legProb(l)
        let game = store.game(for: l)
        let delta = Int(((l.probNow - l.entryProb) * 100).rounded())
        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: l.sportEnum?.symbol ?? "ticket.fill")
                    .font(.system(size: 15, weight: .bold)).foregroundStyle(l.sportEnum?.accent ?? Neon.cyan)
                    .frame(width: 32, height: 32).background(Color.white.opacity(0.07), in: Circle())
                VStack(alignment: .leading, spacing: 2) {
                    Text(l.pickLabel).font(NF.body(16, .bold)).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                    Text(l.eventTitle).font(NF.label(12, .medium)).foregroundStyle(Neon.textDim).lineLimit(1)
                    if l.marketTitle != l.eventTitle {
                        Text(l.marketTitle).font(NF.label(11, .medium)).foregroundStyle(Neon.textFaint).lineLimit(1)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                VStack(alignment: .trailing, spacing: 0) {
                    if let w = l.won {
                        Text(w ? "WON" : "LOST").font(NF.title(24, .black)).foregroundStyle(w ? Neon.win : Neon.loss)
                    } else {
                        Text("\(Int((p * 100).rounded()))%").font(NF.title(30, .black)).foregroundStyle(probColor(p))
                            .contentTransition(.numericText()).animation(.snappy, value: Int(p * 100))
                        if delta != 0 {
                            Text(delta > 0 ? "▲ \(delta)" : "▼ \(abs(delta))").font(NF.label(11, .heavy))
                                .foregroundStyle(delta > 0 ? Neon.win : Neon.loss)
                        }
                    }
                }
                Button { Haptic.tap(); withAnimation(.snappy) { store.remove(l) } } label: {
                    Image(systemName: "xmark").font(.system(size: 11, weight: .heavy)).foregroundStyle(Neon.textFaint)
                        .frame(width: 26, height: 26).background(Color.white.opacity(0.07), in: Circle())
                }
                .buttonStyle(.borderless)
            }
            if let g = game, g.state != .upcoming {
                HStack(spacing: 8) {
                    if g.state == .live { LivePill(text: "LIVE") }
                    else { Text("FINAL").font(NF.label(11, .heavy)).tracking(1).foregroundStyle(Neon.textDim) }
                    Text(store.liveLine(g)).font(NF.label(13, .semibold)).foregroundStyle(.white.opacity(0.9)).lineLimit(1).minimumScaleFactor(0.8)
                }
            } else if let g = game, let t = g.start {
                Label("Starts \(t.formatted(.dateTime.weekday(.abbreviated).hour().minute()))", systemImage: "clock")
                    .font(NF.label(12, .semibold)).foregroundStyle(Neon.textDim)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .neonCard(highlight: game?.state == .live, padding: 12)
    }

    private var summaryCard: some View {
        let c = store.combined
        return VStack(spacing: 14) {
            HStack(spacing: 16) {
                ZStack {
                    Circle().stroke(Color.white.opacity(0.1), lineWidth: 9)
                    Circle().trim(from: 0, to: max(0.02, c)).stroke(Neon.gradient, style: StrokeStyle(lineWidth: 9, lineCap: .round))
                        .rotationEffect(.degrees(-90)).animation(.spring(response: 0.6, dampingFraction: 0.8), value: c)
                    VStack(spacing: -4) {
                        Text("\(Int((c * 100).rounded()))%").font(NF.title(38, .black))
                            .contentTransition(.numericText()).animation(.snappy, value: Int(c * 100))
                        Text("CHANCE").font(NF.label(10, .heavy)).tracking(1.5).foregroundStyle(Neon.textDim)
                    }
                }
                .frame(width: 118, height: 118)
                VStack(alignment: .leading, spacing: 8) {
                    Text(store.verdict.uppercased()).font(NF.title(26, .black)).tracking(1)
                        .foregroundStyle(store.hasLost ? Neon.loss : (store.allWon ? Neon.win : Neon.cyan))
                    stat("Pays", store.money(store.payout))
                    stat("Profit", store.money(store.payout - store.stake))
                    stat("Exp. value", store.money(store.expectedValue), color: store.expectedValue >= 0 ? Neon.win : Neon.loss)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            HStack(spacing: 8) {
                Text("STAKE").font(NF.label(11, .heavy)).tracking(1.2).foregroundStyle(Neon.textDim)
                ForEach(stakes, id: \.self) { s in
                    let on = store.stake == s
                    Button { Haptic.tap(); Sfx.play(.app); withAnimation(.snappy) { store.stake = s } } label: {
                        Text("$\(Int(s))").font(NF.title(17, .heavy))
                            .frame(maxWidth: .infinity).padding(.vertical, 6)
                            .foregroundStyle(on ? Neon.black : Color.white)
                            .background(on ? AnyShapeStyle(Neon.cyan) : AnyShapeStyle(Color.white.opacity(0.08)), in: Capsule())
                    }
                    .buttonStyle(PressStyle())
                }
            }
        }
        .frame(maxWidth: .infinity)
        .neonCard(padding: 14)
        .padding(.horizontal, 16)
    }

    private func stat(_ k: String, _ v: String, color: Color = .white) -> some View {
        HStack {
            Text(k.uppercased()).font(NF.label(11, .heavy)).tracking(1).foregroundStyle(Neon.textFaint)
            Spacer(minLength: 6)
            Text(v).font(NF.label(16, .heavy)).foregroundStyle(color).lineLimit(1).minimumScaleFactor(0.7)
        }
    }

    private var liveCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack { LivePill(text: "LIVE UPDATE"); Spacer()
                if let t = store.updatedAt { Text("Updated \(t.formatted(.dateTime.hour().minute().second()))").font(NF.label(11, .medium)).foregroundStyle(Neon.textFaint) }
            }
            if let n = store.liveLocal {
                Text(n).font(NF.body(14, .medium)).foregroundStyle(.white.opacity(0.9)).fixedSize(horizontal: false, vertical: true)
            }
            if let ai = store.liveAI {
                Divider().overlay(Color.white.opacity(0.12))
                Label("AI", systemImage: "sparkles").font(NF.label(11, .heavy)).foregroundStyle(Neon.cyan)
                Text(ai).font(NF.body(14, .medium)).foregroundStyle(.white.opacity(0.92)).fixedSize(horizontal: false, vertical: true)
            } else if !AIService.hasKey {
                Text("Add an AI key (top right, Gemini is free) for automatic AI commentary as the games play.")
                    .font(NF.label(12, .medium)).foregroundStyle(Neon.textFaint)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .neonCard(highlight: true, padding: 14)
        .padding(.horizontal, 16)
    }

    private var realityCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionTitle(text: "Reality check")
            ForEach(Array(store.flags.enumerated()), id: \.offset) { _, f in
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 12)).foregroundStyle(Neon.gold).padding(.top, 3)
                    Text(f).font(NF.body(14, .medium)).foregroundStyle(.white.opacity(0.9)).fixedSize(horizontal: false, vertical: true)
                }
            }
            if store.flags.isEmpty {
                Text("No red flags from the numbers. Run the AI check for a second opinion.").font(NF.body(14)).foregroundStyle(Neon.textDim)
            }
            if let a = store.analysis {
                Divider().overlay(Color.white.opacity(0.12))
                Label("AI ANALYST", systemImage: "sparkles").font(NF.label(11, .heavy)).tracking(1).foregroundStyle(Neon.cyan)
                Text(a).font(NF.body(15, .medium)).foregroundStyle(.white.opacity(0.95)).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
                if let t = store.analysisAt { Text(t.formatted(.dateTime.hour().minute())).font(NF.label(11, .medium)).foregroundStyle(Neon.textFaint) }
            }
            if let e = store.analysisError {
                Text(e).font(NF.label(13, .semibold)).foregroundStyle(Neon.loss)
            }
            Button {
                Haptic.tap()
                if AIService.hasKey { Task { await store.runAnalysis() } } else { showAI = true }
            } label: {
                HStack(spacing: 8) {
                    if store.analyzing { ProgressView().tint(Neon.black) } else { Image(systemName: "sparkles") }
                    Text(store.analyzing ? "ANALYZING…" : (store.analysis == nil ? "ASK THE AI ANALYST" : "RE-RUN ANALYSIS")).font(NF.title(17, .heavy)).tracking(1)
                }
                .foregroundStyle(Neon.black).frame(maxWidth: .infinity).padding(.vertical, 11)
                .background(Neon.cyan, in: Capsule())
            }
            .buttonStyle(PressStyle()).disabled(store.analyzing)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .neonCard(padding: 14)
        .padding(.horizontal, 16)
    }

    private var disclaimer: some View {
        VStack(spacing: 6) {
            if let l = store.legs.first, let url = URL(string: "https://kalshi.com/events/\(l.eventTicker)") {
                Link(destination: url) {
                    Label("Open on Kalshi to place picks", systemImage: "arrow.up.right.square")
                        .font(NF.label(13, .heavy)).foregroundStyle(Neon.cyan)
                }
            }
            Text("Chances come from Kalshi market prices and the AI's read of them. They are estimates, not guarantees, and not financial advice. NeonScore does not place trades.")
                .font(NF.label(11, .medium)).foregroundStyle(Neon.textFaint).multilineTextAlignment(.center)
        }
        .padding(.horizontal, 28)
    }
}

// MARK: - Market browser

struct MarketBrowserView: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var parlay = ParlayStore.shared
    @State private var sport: Sport = .nba
    @State private var catIndex = 0
    @State private var events: [KalshiEvent] = []
    @State private var loading = true
    @State private var failed = false
    @State private var query = ""
    @State private var expanded: Set<String> = []

    private var categories: [KalshiService.Category] { KalshiService.categories(for: sport) }

    private var shown: [KalshiEvent] {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        guard !q.isEmpty else { return events }
        return events.filter { e in
            e.title.lowercased().contains(q) || e.markets.contains { $0.yesLabel.lowercased().contains(q) || $0.title.lowercased().contains(q) }
        }
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            NeonBackground(sport: sport)
            ScrollView {
                VStack(spacing: 14) {
                    HStack {
                        ScreenTitle(eyebrow: "Kalshi", title: "Find picks", subtitle: "Live market prices")
                        Spacer()
                        Button { dismiss() } label: {
                            Image(systemName: "xmark").font(.system(size: 14, weight: .heavy))
                                .frame(width: 38, height: 38).background(Color.white.opacity(0.1), in: Circle())
                        }.buttonStyle(PressStyle())
                    }
                    .padding(.horizontal, 20)
                    SportPicker(selection: $sport) { _ in catIndex = 0; Sfx.play(.app); Haptic.tap() }
                    categoryBar
                    searchField
                    if loading { SkeletonList(count: 4, height: 110) }
                    else if failed {
                        message("Couldn't reach Kalshi. Check your connection and pull to retry.", "wifi.exclamationmark")
                    } else if shown.isEmpty {
                        message(query.isEmpty ? "No open markets in this category right now." : "Nothing matches “\(query)”.", "magnifyingglass")
                    } else {
                        ForEach(Array(shown.prefix(60).enumerated()), id: \.element.id) { i, e in eventCard(e).appear(i) }
                    }
                }
                .containerRelativeFrame(.horizontal)
                .padding(.vertical, 12).padding(.bottom, 90)
            }
            .refreshable { await load() }
            doneBar
        }
        .preferredColorScheme(.dark)
        .task(id: "\(sport.rawValue)-\(catIndex)") { await load() }
    }

    private var categoryBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(Array(categories.enumerated()), id: \.offset) { i, c in
                    let on = catIndex == i
                    Button { Haptic.tap(); Sfx.play(.app); withAnimation(.snappy) { catIndex = i } } label: {
                        Text(c.label.uppercased()).font(NF.title(16, .heavy)).tracking(1)
                            .padding(.horizontal, 13).padding(.vertical, 6)
                            .foregroundStyle(on ? Neon.black : Color.white.opacity(0.85))
                            .background(on ? AnyShapeStyle(Neon.cyan) : AnyShapeStyle(Color.white.opacity(0.08)), in: Capsule())
                    }
                    .buttonStyle(PressStyle())
                }
            }
            .padding(.horizontal, 16)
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
        .padding(.horizontal, 14).padding(.vertical, 11)
        .background(Color.white.opacity(0.08), in: Capsule())
        .overlay(Capsule().strokeBorder(Color.white.opacity(0.12)))
        .padding(.horizontal, 16)
    }

    private func message(_ text: String, _ icon: String) -> some View {
        VStack(spacing: 10) {
            Image(systemName: icon).font(.system(size: 40)).foregroundStyle(Neon.gradientDiag)
            Text(text).font(NF.body(15)).foregroundStyle(Neon.textDim).multilineTextAlignment(.center)
        }
        .padding(.top, 40).padding(.horizontal, 30)
    }

    private func eventCard(_ e: KalshiEvent) -> some View {
        let open = expanded.contains(e.id)
        let list = open ? e.markets : Array(e.markets.prefix(4))
        return VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 1) {
                Text(e.title).font(NF.body(16, .bold)).lineLimit(2)
                if !e.subtitle.isEmpty { Text(e.subtitle).font(NF.label(12, .medium)).foregroundStyle(Neon.textDim).lineLimit(1) }
            }
            ForEach(list) { m in marketRow(m, event: e) }
            if e.markets.count > 4 {
                Button { Haptic.tap(); withAnimation(.snappy) { if open { expanded.remove(e.id) } else { expanded.insert(e.id) } } } label: {
                    Text(open ? "Show less" : "Show all \(e.markets.count)").font(NF.label(13, .heavy)).foregroundStyle(Neon.cyan)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.plain)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .neonCard(padding: 12)
        .padding(.horizontal, 16)
    }

    private func marketRow(_ m: KalshiMarket, event: KalshiEvent) -> some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 1) {
                Text(m.yesLabel).font(NF.body(14, .semibold)).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                if m.title != m.yesLabel && m.title != event.title {
                    Text(m.title).font(NF.label(11, .medium)).foregroundStyle(Neon.textFaint).lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            pickButton(m, event: event, yes: true)
            pickButton(m, event: event, yes: false)
        }
    }

    private func pickButton(_ m: KalshiMarket, event: KalshiEvent, yes: Bool) -> some View {
        let on = parlay.has(m.ticker, yes: yes)
        let cents = Int((m.cost(yes: yes) * 100).rounded())
        return Button {
            Haptic.tap(); Sfx.play(.star)
            withAnimation(.snappy) { parlay.toggle(m, event: event, sport: sport, yes: yes) }
        } label: {
            VStack(spacing: -1) {
                Text(yes ? "YES" : "NO").font(NF.label(10, .heavy)).tracking(0.8)
                Text("\(cents)¢").font(NF.title(17, .heavy))
            }
            .frame(width: 56).padding(.vertical, 5)
            .foregroundStyle(on ? Neon.black : (yes ? Neon.win : Neon.loss))
            .background(on ? AnyShapeStyle(yes ? Neon.win : Neon.loss) : AnyShapeStyle((yes ? Neon.win : Neon.loss).opacity(0.14)),
                        in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .buttonStyle(PressStyle())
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

    private func load() async {
        guard categories.indices.contains(catIndex) else { return }
        loading = true; failed = false
        let want = "\(sport.rawValue)-\(catIndex)"
        do {
            let list = try await KalshiService.shared.events(series: categories[catIndex].series)
            if want == "\(sport.rawValue)-\(catIndex)" { events = list }
        } catch {
            if want == "\(sport.rawValue)-\(catIndex)" { events = []; failed = true }
        }
        loading = false
    }
}

// MARK: - AI key

struct AIKeyCard: View {
    @State private var provider = AIService.provider
    @State private var text = ""
    @State private var saved = AIService.hasKey
    @State private var tick = 0
    @AppStorage("aiAutoLive") private var autoLive = true

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionTitle(text: "AI analyst")
            HStack(spacing: 8) {
                ForEach(AIProvider.allCases) { p in
                    let on = provider == p
                    Button {
                        Haptic.tap(); provider = p; AIService.provider = p; text = ""; saved = AIService.hasKey
                    } label: {
                        Text(p.title.uppercased()).font(NF.title(16, .heavy)).tracking(1)
                            .frame(maxWidth: .infinity).padding(.vertical, 7)
                            .foregroundStyle(on ? Neon.black : Color.white.opacity(0.85))
                            .background(on ? AnyShapeStyle(Neon.cyan) : AnyShapeStyle(Color.white.opacity(0.08)), in: Capsule())
                    }
                    .buttonStyle(PressStyle())
                }
            }
            Text("\(provider.help) Your key stays on this device and is sent only to \(provider == .gemini ? "Google" : "Anthropic"). Without a key you still get the on-device math, flags and live scores.")
                .font(NF.label(12, .medium)).foregroundStyle(Neon.textDim).fixedSize(horizontal: false, vertical: true)
            HStack {
                SecureField(saved ? "Key saved · paste a new one to replace" : provider.placeholder, text: $text)
                    .font(NF.body(15)).textInputAutocapitalization(.never).autocorrectionDisabled()
                Button {
                    let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !t.isEmpty else { return }
                    Secrets.set(t, for: provider.keyName); text = ""; saved = true; Haptic.success()
                } label: {
                    Text("SAVE").font(NF.title(15, .heavy)).tracking(1).foregroundStyle(Neon.black)
                        .padding(.horizontal, 12).padding(.vertical, 6).background(Neon.cyan, in: Capsule())
                }
                .buttonStyle(PressStyle())
            }
            .padding(.horizontal, 12).padding(.vertical, 8)
            .background(Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            Toggle(isOn: $autoLive) {
                Text("Auto-update live legs with AI").font(NF.body(14, .semibold))
            }.tint(Neon.cyan)
            if saved {
                Button(role: .destructive) { Secrets.set("", for: provider.keyName); saved = false } label: {
                    Text("Remove key").font(NF.label(13, .heavy)).foregroundStyle(Neon.loss)
                }
            }
        }
        .neonCard()
    }
}

struct AIKeySheet: View {
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        ZStack {
            NeonBackground()
            ScrollView {
                VStack(spacing: 16) {
                    HStack {
                        ScreenTitle(eyebrow: "Parlay", title: "AI setup")
                        Spacer()
                        Button { dismiss() } label: {
                            Image(systemName: "xmark").font(.system(size: 14, weight: .heavy))
                                .frame(width: 38, height: 38).background(Color.white.opacity(0.1), in: Circle())
                        }.buttonStyle(PressStyle())
                    }
                    AIKeyCard()
                }
                .padding(16)
            }
        }
        .preferredColorScheme(.dark)
    }
}
