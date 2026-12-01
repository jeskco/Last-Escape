import SwiftUI

// MARK: - Parlay Builder tab

private enum ParlayPanel: Equatable {
    case leg(String)
    case slip
    case insights
}

struct ParlayView: View {
    var active: Bool
    @ObservedObject private var store = ParlayStore.shared
    @StateObject private var ex = ExpandController<ParlayPanel>()
    @State private var showBrowser = false
    @State private var showAI = false
    @State private var seg = 0
    @Namespace private var segNS
    private let stakes: [Double] = [5, 10, 25, 50, 100]

    var body: some View {
        NavigationStack {
            ZStack {
                NeonBackground()
                VStack(spacing: 12) {
                    TopBand(title: "Parlay", subtitle: "Kalshi prices · AI reality check") {
                        HStack(spacing: 8) {
                            BandButton(icon: AIService.hasKey ? "sparkles" : "key.fill", tint: AIService.hasKey ? Neon.cyan : Neon.gold) { showAI = true }
                            BandButton(icon: "plus", filled: true) { Sfx.play(.whoosh); showBrowser = true }
                        }
                    }
                    .closesPanel(ex.isOpen) { ex.close() }
                    ExpandHost(ex: ex, title: { p in
                        switch p {
                        case .leg(let id): return store.legs.first(where: { $0.id == id })?.pickLabel ?? "Pick"
                        case .slip: return "Your slip · \(store.legs.count)"
                        case .insights: return "Insights"
                        }
                    }) { home } detail: { detail($0) }
                }
                .padding(.bottom, 74)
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

    // MARK: Home (fits one screen)

    @ViewBuilder private var home: some View {
        if store.legs.isEmpty {
            VStack(spacing: 14) {
                Spacer()
                Image(systemName: "ticket.fill").font(.system(size: 56)).foregroundStyle(Neon.gradientDiag)
                Text("Build your parlay").font(NF.title(30, .heavy)).tracking(0.6)
                Text("Pick winners, spreads, totals and player props from live Kalshi markets. NeonScore tracks every leg and shows the real chance it all hits.")
                    .font(NF.body(15)).foregroundStyle(Neon.textDim).multilineTextAlignment(.center).padding(.horizontal, 24)
                addButton.padding(.top, 6)
                Spacer()
            }
            .padding(.horizontal, 8)
            .transition(.opacity)
        } else {
            VStack(spacing: 10) {
                summaryTile
                FitGrid(items: store.legs, tile: { l, _ in
                    Button { ex.open(.leg(l.id), frameID: "leg-\(l.id)") } label: { legTile(l) }
                        .buttonStyle(PressStyle()).reportFrame("leg-\(l.id)")
                }, onMore: { ex.open(.slip, frameID: "more") })
                .animation(.easeInOut(duration: 0.25), value: store.legs.count)
            }
            .padding(.horizontal, 16)
        }
    }

    private var summaryTile: some View {
        let c = store.combined
        return VStack(spacing: 10) {
            HStack(spacing: 14) {
                ZStack {
                    Circle().stroke(Color.white.opacity(0.1), lineWidth: 8)
                    Circle().trim(from: 0, to: max(0.02, c)).stroke(Neon.gradient, style: StrokeStyle(lineWidth: 8, lineCap: .round))
                        .rotationEffect(.degrees(-90)).animation(.spring(response: 0.6, dampingFraction: 0.8), value: c)
                    VStack(spacing: -4) {
                        Text("\(Int((c * 100).rounded()))%").font(NF.title(30, .black))
                            .contentTransition(.numericText()).animation(.snappy, value: Int(c * 100))
                        Text("CHANCE").font(NF.label(9, .heavy)).tracking(1.4).foregroundStyle(Neon.textDim)
                    }
                }
                .frame(width: 92, height: 92)
                VStack(alignment: .leading, spacing: 5) {
                    Text(store.verdict.uppercased()).font(NF.title(22, .black)).tracking(1).lineLimit(1).minimumScaleFactor(0.7)
                        .foregroundStyle(store.hasLost ? Neon.loss : (store.allWon ? Neon.win : Neon.cyan))
                    stat("Pays", store.money(store.payout))
                    stat("Exp. value", store.money(store.expectedValue), color: store.expectedValue >= 0 ? Neon.win : Neon.loss)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            HStack(spacing: 6) {
                ForEach(stakes, id: \.self) { s in
                    let on = store.stake == s
                    Button { Haptic.tap(); Sfx.play(.app); withAnimation(.snappy) { store.stake = s } } label: {
                        Text("$\(Int(s))").font(NF.title(15, .heavy)).frame(maxWidth: .infinity).padding(.vertical, 5)
                            .foregroundStyle(on ? Neon.black : Color.white)
                            .background(on ? AnyShapeStyle(Neon.cyan) : AnyShapeStyle(Color.white.opacity(0.08)), in: Capsule())
                    }
                    .buttonStyle(PressStyle())
                }
            }
            HStack(spacing: 8) {
                pill("INSIGHTS", icon: "sparkles", tint: Neon.cyan, badge: store.hasLiveLegs ? "LIVE" : nil) { ex.open(.insights, frameID: "summary") }
                pill("SLIP", icon: "list.bullet", tint: .white, badge: "\(store.legs.count)") { ex.open(.slip, frameID: "summary") }
                pill("CLEAR", icon: "trash", tint: Neon.loss, badge: nil) { Haptic.tap(); withAnimation(.smooth(duration: 0.3)) { store.clear() } }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity)
        .glassTile(radius: 24)
        .reportFrame("summary")
    }

    private func pill(_ t: String, icon: String, tint: Color, badge: String?, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: icon).font(.system(size: 12, weight: .bold))
                Text(t).font(NF.title(14, .heavy)).tracking(0.8)
                if let badge { Text(badge).font(NF.label(10, .heavy)).padding(.horizontal, 5).background(tint.opacity(0.22), in: Capsule()) }
            }
            .foregroundStyle(tint).frame(maxWidth: .infinity).padding(.vertical, 8)
            .background(tint.opacity(0.12), in: Capsule())
        }
        .buttonStyle(PressStyle())
    }

    private func legTile(_ l: ParlayLeg) -> some View {
        let p = store.legProb(l)
        let prop = l.pickLabel.contains(":") ? l.pickLabel.split(separator: ":").first.map { String($0).trimmingCharacters(in: .whitespaces) } : nil
        return HStack(spacing: 8) {
            if let prop, let sp = l.sportEnum, sp.hasTeams || sp.isTennis { PlayerAvatar(name: prop, sport: sp, size: 38) }
            VStack(alignment: .leading, spacing: 2) {
                Text(l.pickLabel).font(NF.body(13.5, .heavy)).lineLimit(3).multilineTextAlignment(.leading).minimumScaleFactor(0.8)
                Text(l.eventTitle.replacingOccurrences(of: " Winner?", with: "").replacingOccurrences(of: "?", with: ""))
                    .font(NF.label(10, .medium)).foregroundStyle(Neon.textFaint).lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if let w = l.won {
                Text(w ? "WON" : "LOST").font(NF.title(17, .black)).foregroundStyle(w ? Neon.win : Neon.loss)
            } else {
                Text("\(Int((p * 100).rounded()))%").font(NF.title(24, .black)).foregroundStyle(probColor(p))
                    .contentTransition(.numericText()).animation(.snappy, value: Int(p * 100))
            }
        }
        .padding(.horizontal, 10)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .glassTile()
    }

    @ViewBuilder private func detail(_ p: ParlayPanel) -> some View {
        switch p {
        case .leg(let id):
            if let l = store.legs.first(where: { $0.id == id }) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        legLine(l)
                        PickInsightView(leg: l)
                        Button(role: .destructive) {
                            Haptic.tap(); withAnimation(.smooth(duration: 0.3)) { store.remove(l) }; ex.close()
                        } label: {
                            Label("Remove pick", systemImage: "trash").font(NF.title(16, .heavy)).tracking(1)
                                .foregroundStyle(Neon.loss).frame(maxWidth: .infinity).padding(.vertical, 10)
                                .background(Neon.loss.opacity(0.13), in: Capsule())
                        }
                        .buttonStyle(PressStyle())
                    }
                    .padding(14)
                }
                .scrollIndicators(.hidden)
            }
        case .slip:
            ScrollView { slipSection.padding(.vertical, 8) }.scrollIndicators(.hidden)
        case .insights:
            ScrollView { insightsSection.padding(.vertical, 8) }.scrollIndicators(.hidden)
        }
    }

    // MARK: Pieces

    private var header: some View {
        HStack(alignment: .center) {
            ScreenTitle(title: "Parlay", subtitle: "Kalshi prices · AI reality check")
            Spacer(minLength: 0)
            Button { Sfx.play(.whoosh); Haptic.tap(); showBrowser = true } label: {
                Image(systemName: "plus").font(.system(size: 16, weight: .heavy)).foregroundStyle(Neon.black)
                    .frame(width: 42, height: 42).background(Neon.gradient, in: Circle())
                    .shadow(color: Neon.cyan.opacity(0.3), radius: 8)
            }
            .buttonStyle(PressStyle())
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
                .padding(.horizontal, 14)
            addButton.padding(.top, 6)
        }
        .padding(.horizontal, 16).padding(.top, 24)
    }

    private var segmented: some View {
        HStack(spacing: 4) {
            segButton(0, "SLIP", badge: "\(store.legs.count)")
            segButton(1, "INSIGHTS", badge: store.hasLiveLegs ? "LIVE" : nil)
        }
        .padding(4)
        .background(Color.white.opacity(0.07), in: Capsule())
        .overlay(Capsule().strokeBorder(Color.white.opacity(0.10)))
        .padding(.horizontal, 16)
    }

    private func segButton(_ i: Int, _ title: String, badge: String?) -> some View {
        let on = seg == i
        return Button { Haptic.tap(); Sfx.play(.app); seg = i } label: {
            HStack(spacing: 6) {
                Text(title).font(NF.title(17, .heavy)).tracking(1)
                if let badge {
                    Text(badge).font(NF.label(11, .heavy))
                        .padding(.horizontal, 6).padding(.vertical, 1)
                        .background(on ? Color.black.opacity(0.18) : (badge == "LIVE" ? Neon.magenta.opacity(0.25) : Color.white.opacity(0.12)), in: Capsule())
                }
            }
            .foregroundStyle(on ? Neon.black : Color.white.opacity(0.85))
            .frame(maxWidth: .infinity).padding(.vertical, 8)
            .background { if on { Capsule().fill(Neon.cyan).matchedGeometryEffect(id: "segPill", in: segNS) } }
        }
        .buttonStyle(.plain)
    }

    // MARK: Slip (grouped by game)

    private var gameGroups: [(String, [ParlayLeg])] {
        var order: [String] = []
        var dict: [String: [ParlayLeg]] = [:]
        for l in store.legs {
            let code = l.eventTicker.split(separator: "-").dropFirst().first.map(String.init) ?? l.eventTicker
            if dict[code] == nil { order.append(code) }
            dict[code, default: []].append(l)
        }
        return order.map { ($0, dict[$0] ?? []) }
    }

    private var slipSection: some View {
        VStack(spacing: 10) {
            ForEach(Array(gameGroups.enumerated()), id: \.element.0) { i, g in gameGroup(g.1).appear(i) }
            HStack(spacing: 10) {
                Button { Sfx.play(.whoosh); Haptic.tap(); showBrowser = true } label: {
                    Label("Add picks", systemImage: "plus").font(NF.title(17, .heavy)).tracking(1)
                        .frame(maxWidth: .infinity).padding(.vertical, 11)
                        .foregroundStyle(Neon.cyan).background(Neon.cyan.opacity(0.13), in: Capsule())
                }
                .buttonStyle(PressStyle())
                Button(role: .destructive) { Haptic.tap(); withAnimation(.smooth(duration: 0.3)) { store.clear() } } label: {
                    Text("Clear").font(NF.title(17, .heavy)).tracking(1)
                        .padding(.horizontal, 22).padding(.vertical, 11)
                        .foregroundStyle(Neon.loss).background(Neon.loss.opacity(0.13), in: Capsule())
                }
                .buttonStyle(PressStyle())
            }
        }
        .padding(.horizontal, 16)
    }

    private func probColor(_ p: Double) -> Color { p >= 0.65 ? Neon.win : (p >= 0.4 ? Neon.gold : Neon.loss) }

    private func gameGroup(_ legs: [ParlayLeg]) -> some View {
        let first = legs[0]
        let game = store.game(for: first)
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: first.sportEnum?.symbol ?? "ticket.fill")
                    .font(.system(size: 12, weight: .bold)).foregroundStyle(first.sportEnum?.accent ?? Neon.cyan)
                Text(first.eventTitle.replacingOccurrences(of: " Winner?", with: "").replacingOccurrences(of: "?", with: ""))
                    .font(NF.label(13, .heavy)).tracking(0.4).foregroundStyle(Neon.textDim).lineLimit(1)
                Spacer(minLength: 4)
                if let g = game, g.state == .live { LivePill(text: "LIVE") }
                else if let g = game, g.state == .finished { Text("FINAL").font(NF.label(11, .heavy)).tracking(1).foregroundStyle(Neon.textDim) }
                else if let t = game?.start { Text(t.formatted(.dateTime.hour().minute())).font(NF.label(12, .semibold)).foregroundStyle(Neon.textDim) }
            }
            if let g = game, g.state != .upcoming {
                Text(store.liveLine(g)).font(NF.label(14, .bold)).foregroundStyle(.white)
                    .lineLimit(1).minimumScaleFactor(0.8)
            }
            VStack(spacing: 0) {
                ForEach(Array(legs.enumerated()), id: \.element.id) { idx, l in
                    legLine(l)
                    if idx < legs.count - 1 { Rectangle().fill(Neon.cyan.opacity(0.14)).frame(height: 1) }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .neonCard(highlight: game?.state == .live, padding: 12)
    }

    private func legLine(_ l: ParlayLeg) -> some View {
        let p = store.legProb(l)
        let delta = Int(((l.probNow - l.entryProb) * 100).rounded())
        let prop = l.pickLabel.contains(":") ? l.pickLabel.split(separator: ":").first.map { String($0).trimmingCharacters(in: .whitespaces) } : nil
        return HStack(spacing: 10) {
            if let prop, let sp = l.sportEnum, sp.hasTeams || sp.isTennis { PlayerAvatar(name: prop, sport: sp, size: 40) }
            VStack(alignment: .leading, spacing: 1) {
                Text(l.pickLabel).font(NF.body(15, .bold)).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                if l.marketTitle != l.eventTitle {
                    Text(l.marketTitle).font(NF.label(11, .medium)).foregroundStyle(Neon.textFaint).lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            VStack(alignment: .trailing, spacing: -2) {
                if let w = l.won {
                    Text(w ? "WON" : "LOST").font(NF.title(22, .black)).foregroundStyle(w ? Neon.win : Neon.loss)
                } else {
                    Text("\(Int((p * 100).rounded()))%").font(NF.title(26, .black)).foregroundStyle(probColor(p))
                        .contentTransition(.numericText()).animation(.snappy, value: Int(p * 100))
                    if delta != 0 {
                        Text(delta > 0 ? "▲ \(delta)" : "▼ \(abs(delta))").font(NF.label(10, .heavy))
                            .foregroundStyle(delta > 0 ? Neon.win : Neon.loss)
                    }
                }
            }
            Button { Haptic.tap(); withAnimation(.smooth(duration: 0.3)) { store.remove(l) } } label: {
                Image(systemName: "xmark").font(.system(size: 10, weight: .heavy)).foregroundStyle(Neon.textFaint)
                    .frame(width: 24, height: 24).background(Color.white.opacity(0.07), in: Circle())
            }
            .buttonStyle(.borderless)
        }
        .padding(.vertical, 8)
    }

    // MARK: Insights

    private var insightsSection: some View {
        VStack(spacing: 12) {
            if store.hasLiveLegs { liveCard }
            pickBreakdowns
            realityCard
            disclaimer
        }
    }

    private var pickBreakdowns: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionTitle(text: "Pick by pick")
            ForEach(store.legs) { l in
                VStack(alignment: .leading, spacing: 8) {
                    Text(l.pickLabel).font(NF.title(19, .heavy)).tracking(0.3)
                    PickInsightView(leg: l)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(12)
                .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
            Button {
                Haptic.tap()
                Task { for l in store.legs { await PickInsights.shared.generate(l) } }
            } label: {
                Label("ANALYZE ALL PICKS", systemImage: "sparkles").font(NF.title(16, .heavy)).tracking(1)
                    .foregroundStyle(Neon.cyan).frame(maxWidth: .infinity).padding(.vertical, 10)
                    .background(Neon.cyan.opacity(0.13), in: Capsule())
            }
            .buttonStyle(PressStyle())
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .neonCard(padding: 14)
        .padding(.horizontal, 16)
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
                Text("Add an AI key (top right) for automatic AI commentary as the games play.")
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

// MARK: - AI key

struct AIKeyCard: View {
    @State private var text = ""
    @State private var saved = !(Secrets.get(AIService.keyName) ?? "").isEmpty
    @AppStorage("aiAutoLive") private var autoLive = true

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionTitle(text: "AI analyst")
            Label(AIService.hasKey ? "Claude is connected" : "No AI key", systemImage: AIService.hasKey ? "checkmark.seal.fill" : "key.fill")
                .font(NF.label(14, .heavy)).foregroundStyle(AIService.hasKey ? Neon.win : Neon.gold)
            Text("The parlay analyst runs on Claude. A key is already built into this app. You can paste a different Anthropic key below to override it. It stays on this device and is sent only to Anthropic.")
                .font(NF.label(12, .medium)).foregroundStyle(Neon.textDim).fixedSize(horizontal: false, vertical: true)
            HStack {
                SecureField(saved ? "Custom key saved · paste a new one to replace" : "sk-ant-…", text: $text)
                    .font(NF.body(15)).textInputAutocapitalization(.never).autocorrectionDisabled()
                Button {
                    let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !t.isEmpty else { return }
                    Secrets.set(t, for: AIService.keyName); text = ""; saved = true; Haptic.success()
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
                Button(role: .destructive) { Secrets.set("", for: AIService.keyName); saved = false } label: {
                    Text("Remove custom key").font(NF.label(13, .heavy)).foregroundStyle(Neon.loss)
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
        .scrollIndicators(.hidden)
    }
}
