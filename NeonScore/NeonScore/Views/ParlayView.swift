import SwiftUI
import PhotosUI

// MARK: - Parlay Builder tab

private struct DashLine: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: 0, y: r.midY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.midY))
        return p
    }
}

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
    @State private var photoItem: PhotosPickerItem?
    @State private var importing = false
    @State private var importNote: String?
    @State private var seg = 0
    @Namespace private var segNS
    private let stakes: [Double] = [5, 10, 25, 50, 100]

    var body: some View {
        NavigationStack {
            ZStack {
                NeonBackground()
                VStack(spacing: 12) {
                    TopBand(title: "Parlay", subtitle: "Live odds · AI reality check") {
                        HStack(spacing: 8) {
                            PhotosPicker(selection: $photoItem, matching: .images) {
                                Image(systemName: "camera.viewfinder").font(.system(size: 16, weight: .bold))
                                    .foregroundStyle(Color.white.opacity(0.95)).frame(width: 40, height: 40)
                                    .background(Circle().fill(.ultraThinMaterial))
                                    .overlay(Circle().strokeBorder(Color.white.opacity(0.2), lineWidth: 1))
                            }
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
            .overlay { if importing { importingOverlay } }
            .onChange(of: photoItem) { _, item in
                guard let item else { return }
                photoItem = nil
                Task { await importPhoto(item) }
            }
            .alert("Slip photo", isPresented: Binding(get: { importNote != nil }, set: { if !$0 { importNote = nil } })) {
                Button("OK", role: .cancel) {}
            } message: { Text(importNote ?? "") }
            .toolbar(.hidden, for: .navigationBar)
            .sheet(isPresented: $showBrowser) { MarketBrowserView() }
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
                Text("Pick winners, spreads, totals and player props from live markets. NeonScore tracks every leg and shows the real chance it all hits.")
                    .font(NF.body(15)).foregroundStyle(Neon.textDim).multilineTextAlignment(.center).padding(.horizontal, 24)
                addButton.padding(.top, 6)
                scanButton
                Spacer()
            }
            .padding(.horizontal, 8)
            .transition(.opacity)
        } else {
            VStack(spacing: 10) {
                summaryTile
                FitGrid(items: store.legs, cardH: 112, tile: { l, _ in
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
        let vcol: Color = store.hasLost ? Neon.loss : (store.allWon ? Neon.win : Neon.cyan)
        let evPositive = store.expectedValue >= 0
        return VStack(spacing: 12) {
            HStack(spacing: 6) {
                Image(systemName: "ticket.fill").font(.system(size: 12, weight: .bold)).foregroundStyle(Neon.textDim)
                Text("\(store.legs.count)-LEG PARLAY").font(NF.label(11, .heavy)).tracking(1.6).foregroundStyle(Neon.textDim)
                Spacer(minLength: 6)
                Text(store.verdict.uppercased()).font(NF.label(11, .heavy)).tracking(1.1).foregroundStyle(vcol)
                    .lineLimit(1).minimumScaleFactor(0.7)
                    .padding(.horizontal, 10).padding(.vertical, 4)
                    .background(vcol.opacity(0.14), in: Capsule())
                    .overlay(Capsule().strokeBorder(vcol.opacity(0.35), lineWidth: 1))
            }
            HStack(spacing: 16) {
                ZStack {
                    Circle().stroke(Color.white.opacity(0.09), lineWidth: 9)
                    Circle().trim(from: 0, to: max(0.02, c)).stroke(Neon.gradient, style: StrokeStyle(lineWidth: 9, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .shadow(color: Neon.cyan.opacity(0.45), radius: 8)
                        .animation(.spring(response: 0.6, dampingFraction: 0.8), value: c)
                    VStack(spacing: -4) {
                        Text("\(Int((c * 100).rounded()))%").font(NF.title(32, .black))
                            .contentTransition(.numericText()).animation(.snappy, value: Int(c * 100))
                        Text("CHANCE").font(NF.label(9, .heavy)).tracking(1.4).foregroundStyle(Neon.textDim)
                    }
                }
                .frame(width: 100, height: 100)
                VStack(alignment: .leading, spacing: 4) {
                    Text("PAYS").font(NF.label(11, .heavy)).tracking(1.4).foregroundStyle(Neon.textFaint)
                    Text(store.money(store.payout)).font(NF.title(36, .black)).lineLimit(1).minimumScaleFactor(0.55)
                    HStack(spacing: 5) {
                        Image(systemName: evPositive ? "arrow.up.right" : "arrow.down.right").font(.system(size: 11, weight: .heavy))
                        Text("EXP. VALUE \(store.money(store.expectedValue))").font(NF.label(12, .heavy)).tracking(0.4)
                            .lineLimit(1).minimumScaleFactor(0.7)
                    }
                    .foregroundStyle(evPositive ? Neon.win : Neon.loss)
                    .padding(.horizontal, 9).padding(.vertical, 4)
                    .background((evPositive ? Neon.win : Neon.loss).opacity(0.13), in: Capsule())
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            DashLine().stroke(Color.white.opacity(0.18), style: StrokeStyle(lineWidth: 1, dash: [5, 4])).frame(height: 1)
            HStack(spacing: 6) {
                ForEach(stakes, id: \.self) { s in
                    let on = store.stake == s
                    Button { Haptic.tap(); Sfx.play(.app); withAnimation(.snappy) { store.stake = s } } label: {
                        Text("$\(Int(s))").font(NF.title(16, .heavy)).frame(maxWidth: .infinity).padding(.vertical, 7)
                            .foregroundStyle(on ? Neon.black : Color.white)
                            .background(on ? AnyShapeStyle(Neon.gradient) : AnyShapeStyle(Color.white.opacity(0.07)), in: Capsule())
                            .shadow(color: on ? Neon.cyan.opacity(0.35) : Color.clear, radius: 8, y: 2)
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
        .padding(14)
        .frame(maxWidth: .infinity)
        .background(alignment: .topLeading) {
            Circle().fill(vcol.opacity(0.20)).frame(width: 190, height: 190).blur(radius: 55).offset(x: -50, y: -60)
        }
        .glassTile(radius: 26)
        .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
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

    private func splitPick(_ s: String) -> (tag: String?, name: String) {
        let t = s.trimmingCharacters(in: .whitespaces)
        if t.hasPrefix("YES · ") { return ("YES", String(t.dropFirst(6))) }
        if t.hasPrefix("NO · ") { return ("NO", String(t.dropFirst(5))) }
        return (nil, t)
    }

    private func legTile(_ l: ParlayLeg) -> some View {
        let p = store.legProb(l)
        let parts = splitPick(l.pickLabel)
        let accent: Color = l.sportEnum?.accent ?? Neon.cyan
        let col: Color = l.won == true ? Neon.win : (l.won == false ? Neon.loss : probColor(p))
        let frac: Double = l.won == true ? 1.0 : (l.won == false ? 0.04 : p)
        let prop = l.pickLabel.contains(":") ? l.pickLabel.split(separator: ":").first.map { String($0).trimmingCharacters(in: .whitespaces) } : nil
        let pr = store.progress[l.id]
        return VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                Image(systemName: l.sportEnum?.symbol ?? "ticket.fill")
                    .font(.system(size: 10, weight: .bold)).foregroundStyle(accent)
                    .frame(width: 20, height: 20).background(Circle().fill(accent.opacity(0.16)))
                if let tag = parts.tag {
                    Text(tag).font(NF.label(9.5, .heavy)).tracking(1.2).foregroundStyle(Neon.textDim)
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(Color.white.opacity(0.08), in: Capsule())
                }
                Spacer(minLength: 4)
                if let w = l.won {
                    Text(w ? "WON" : "LOST").font(NF.title(17, .black)).foregroundStyle(col)
                } else {
                    Text("\(Int((p * 100).rounded()))%").font(NF.title(26, .black)).foregroundStyle(col)
                        .contentTransition(.numericText()).animation(.snappy, value: Int(p * 100))
                }
            }
            HStack(spacing: 8) {
                if let prop, let sp = l.sportEnum, sp.hasTeams || sp.isTennis { PlayerAvatar(name: prop, sport: sp, size: 30) }
                Text(parts.name).font(NF.body(15, .heavy)).lineLimit(2).minimumScaleFactor(0.75).multilineTextAlignment(.leading)
            }
            Spacer(minLength: 0)
            if let pr {
                PropProgress(p: pr)
            } else {
                Text(l.eventTitle.replacingOccurrences(of: " Winner?", with: "").replacingOccurrences(of: "?", with: ""))
                    .font(NF.label(10.5, .medium)).foregroundStyle(Neon.textFaint).lineLimit(1)
                Capsule().fill(Color.white.opacity(0.10)).frame(height: 4)
                    .overlay(alignment: .leading) {
                        GeometryReader { g in
                            Capsule().fill(LinearGradient(colors: [col.opacity(0.55), col], startPoint: .leading, endPoint: .trailing))
                                .frame(width: max(6, g.size.width * CGFloat(frac)))
                        }
                    }
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 10)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .glassTile()
    }

    @ViewBuilder private func detail(_ p: ParlayPanel) -> some View {
        switch p {
        case .leg(let id):
            if let l = store.legs.first(where: { $0.id == id }) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        legLine(l)
                        if let pr = store.progress[l.id] { PropProgress(p: pr, big: true) }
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

    // MARK: Slip photo import

    private var scanButton: some View {
        PhotosPicker(selection: $photoItem, matching: .images) {
            HStack(spacing: 8) {
                Image(systemName: "camera.viewfinder").font(.system(size: 17, weight: .bold))
                Text("IMPORT FROM A SLIP PHOTO").font(NF.title(16, .heavy)).tracking(1)
            }
            .foregroundStyle(Color.white).frame(maxWidth: .infinity).padding(.vertical, 12)
            .background(Color.white.opacity(0.10), in: Capsule())
            .overlay(Capsule().strokeBorder(Color.white.opacity(0.22), lineWidth: 1))
        }
        .padding(.horizontal, 16)
    }

    private var importingOverlay: some View {
        ZStack {
            Color.black.opacity(0.55).ignoresSafeArea()
            VStack(spacing: 12) {
                ProgressView().tint(.white).scaleEffect(1.3)
                Text("READING YOUR SLIP…").font(NF.title(17, .heavy)).tracking(1.4)
                Text("Picks the app doesn't list are added anyway.").font(NF.label(12, .medium)).foregroundStyle(Neon.textDim)
            }
            .padding(24).glassTile(radius: 24)
        }
        .transition(.opacity)
    }

    @MainActor private func importPhoto(_ item: PhotosPickerItem) async {
        withAnimation(.easeOut(duration: 0.15)) { importing = true }
        defer { withAnimation(.easeOut(duration: 0.15)) { importing = false } }
        do {
            guard let data = try await item.loadTransferable(type: Data.self), let img = UIImage(data: data) else {
                throw AIError.failed("Couldn't open that photo.")
            }
            let r = try await SlipScanner.scan(img)
            guard !r.picks.isEmpty else {
                importNote = "I couldn't find any picks in that photo. Try a closer, clearer screenshot of the slip."
                return
            }
            if ex.isOpen { ex.close(animated: false) }
            store.addImported(r.picks)
            if let st = r.stake, st > 0 { store.stake = st }
            Haptic.tap()
            importing = false
            try? await Task.sleep(nanoseconds: 450_000_000)
            ex.open(.insights, frameID: "summary")
            await store.runAnalysis()
        } catch {
            importNote = (error as? LocalizedError)?.errorDescription ?? "Couldn't read that slip. Try again."
        }
    }

    // MARK: Pieces

    private var addButton: some View {
        Button { Sfx.play(.whoosh); Haptic.tap(); showBrowser = true } label: {
            HStack(spacing: 8) {
                Image(systemName: "plus.circle.fill").font(.system(size: 18, weight: .bold))
                Text(store.legs.isEmpty ? "FIND PICKS" : "ADD MORE PICKS").font(NF.title(19, .heavy)).tracking(1.2)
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
            Text("Pick winners, spreads, totals and player props from live markets. NeonScore tracks every leg, shows the real chance it all hits, and updates as the games play.")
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
                Task { await store.runAnalysis() }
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
            Text("Chances come from live market prices and the AI's read of them. They are estimates, not guarantees, and not financial advice. NeonScore does not place trades.")
                .font(NF.label(11, .medium)).foregroundStyle(Neon.textFaint).multilineTextAlignment(.center)
        }
        .padding(.horizontal, 28)
    }
}



/// Live "18 / 25 PTS" with a bar that fills toward the target. Green when reached (or still under for an under), red when an under busts.
struct PropProgress: View {
    let p: LegProgress
    var big = false

    private var color: Color { p.hit ? Neon.win : (p.bust ? Neon.loss : Color.white) }

    var body: some View {
        VStack(alignment: .leading, spacing: big ? 10 : 3) {
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                Text(p.currentText).font(NF.title(big ? 40 : 15, .black)).foregroundStyle(color)
                    .contentTransition(.numericText()).animation(.snappy, value: p.current)
                Text("/ \(p.under ? "U " : "")\(p.targetText) \(p.statName)")
                    .font(NF.label(big ? 15 : 10.5, .heavy)).foregroundStyle(Neon.textDim).lineLimit(1).minimumScaleFactor(0.7)
                Spacer(minLength: 4)
                if big {
                    if p.isFinal { Text("FINAL").font(NF.label(12, .heavy)).tracking(1).foregroundStyle(Neon.textDim) } else { LivePill() }
                } else if p.hit {
                    Image(systemName: "checkmark.circle.fill").font(.system(size: 12, weight: .bold)).foregroundStyle(Neon.win)
                } else if p.bust {
                    Image(systemName: "xmark.circle.fill").font(.system(size: 12, weight: .bold)).foregroundStyle(Neon.loss)
                }
            }
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.12))
                    Capsule().fill(color.opacity(p.hit || p.bust ? 1 : 0.9))
                        .frame(width: max(big ? 12 : 7, g.size.width * p.fraction))
                        .animation(.spring(response: 0.5, dampingFraction: 0.85), value: p.fraction)
                }
            }
            .frame(height: big ? 14 : 6)
            if big {
                HStack {
                    Text(p.toGo.uppercased()).font(NF.label(12, .heavy)).tracking(1).foregroundStyle(color)
                    Spacer()
                    Text(p.gameLine).font(NF.label(12, .medium)).foregroundStyle(Neon.textFaint).lineLimit(1).minimumScaleFactor(0.7)
                }
            }
        }
        .padding(big ? 14 : 0)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background { if big { RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Color.white.opacity(0.07)) } }
    }
}
