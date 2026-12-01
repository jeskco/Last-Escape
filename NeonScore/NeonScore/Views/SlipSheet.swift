import SwiftUI

/// Glassy blue summary of every pick on the slip, with live chance, price and recent-form stats.
struct SlipSheet: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var store = ParlayStore.shared
    var onDone: () -> Void = {}
    @State private var open: Set<String> = []

    private let glassBlue = Color.white

    var body: some View {
        ZStack {
            Neon.black.ignoresSafeArea()
            ScrollView {
                VStack(spacing: 14) {
                    header
                    summary
                    ForEach(Array(store.legs.enumerated()), id: \.element.id) { i, l in
                        pickCard(l).appear(i)
                    }
                    Button { Haptic.success(); dismiss(); onDone() } label: {
                        Text("OPEN FULL SLIP").font(NF.title(19, .heavy)).tracking(1.4).foregroundStyle(.white)
                            .frame(maxWidth: .infinity).padding(.vertical, 14)
                            .background(Color.white.opacity(0.14), in: Capsule())
                            .overlay(Capsule().strokeBorder(Color.white.opacity(0.35)))
                            
                    }
                    .buttonStyle(PressStyle())
                }
                .padding(16).padding(.bottom, 20)
            }
            .contentMargins(.bottom, 10, for: .scrollContent)
        }
        .preferredColorScheme(.dark)
        .scrollIndicators(.hidden)
        .presentationDetents([.fraction(0.62), .large])
        .presentationDragIndicator(.visible)
        .presentationCornerRadius(34)
        .presentationBackground(Neon.black)
    }

    private func glass<V: View>(_ v: V, radius: CGFloat = 24) -> some View {
        v.background {
            ZStack {
                RoundedRectangle(cornerRadius: radius, style: .continuous).fill(.ultraThinMaterial)
                RoundedRectangle(cornerRadius: radius, style: .continuous).fill(LinearGradient(colors: [Color.white.opacity(0.09), Color.white.opacity(0.03)], startPoint: .topLeading, endPoint: .bottomTrailing))
            }
        }
        .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous)
            .strokeBorder(LinearGradient(colors: [Color.white.opacity(0.5), Color.white.opacity(0.08)], startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1))
        
    }

    private var header: some View {
        HStack {
            VStack(alignment: .leading, spacing: 0) {
                Text("YOUR SLIP").font(NF.label(11, .heavy)).tracking(3).foregroundStyle(Neon.textDim)
                Text("\(store.legs.count) \(store.legs.count == 1 ? "PICK" : "PICKS")").font(NF.title(40, .black)).tracking(1)
            }
            Spacer()
            Button { dismiss() } label: {
                Image(systemName: "xmark").font(.system(size: 14, weight: .heavy))
                    .frame(width: 36, height: 36).background(.ultraThinMaterial, in: Circle())
                    .overlay(Circle().strokeBorder(Color.white.opacity(0.25)))
            }
            .buttonStyle(PressStyle())
        }
        .padding(.top, 14)
    }

    private var summary: some View {
        let c = store.combined
        return glass(HStack(spacing: 16) {
            ZStack {
                Circle().stroke(Color.white.opacity(0.15), lineWidth: 9)
                Circle().trim(from: 0, to: max(0.02, c)).stroke(LinearGradient(colors: [Color.white.opacity(0.95), Color.white.opacity(0.6)], startPoint: .top, endPoint: .bottom),
                                                              style: StrokeStyle(lineWidth: 9, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                VStack(spacing: -4) {
                    Text("\(Int((c * 100).rounded()))%").font(NF.title(32, .black))
                    Text("ALL HIT").font(NF.label(9, .heavy)).tracking(1.4).foregroundStyle(.white.opacity(0.6))
                }
            }
            .frame(width: 104, height: 104)
            VStack(spacing: 8) {
                row("Stake", store.money(store.stake))
                row("Pays", store.money(store.payout))
                row("Profit", store.money(store.payout - store.stake), color: Neon.win)
                row("Exp. value", store.money(store.expectedValue), color: store.expectedValue >= 0 ? Neon.win : Neon.loss)
            }
        }
        .padding(16))
    }

    private func row(_ k: String, _ v: String, color: Color = .white) -> some View {
        HStack {
            Text(k.uppercased()).font(NF.label(10.5, .heavy)).tracking(1).foregroundStyle(.white.opacity(0.55))
            Spacer(minLength: 4)
            Text(v).font(NF.label(16, .heavy)).foregroundStyle(color).lineLimit(1).minimumScaleFactor(0.7)
        }
    }

    private func pickCard(_ l: ParlayLeg) -> some View {
        let p = store.legProb(l)
        let split = l.pickLabel.split(separator: ":", maxSplits: 1).map { String($0).trimmingCharacters(in: .whitespaces) }
        let isProp = split.count == 2 && l.sportEnum != nil
        return glass(VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                if isProp, let sp = l.sportEnum { PlayerAvatar(name: split[0], sport: sp, size: 46).overlay(Circle().strokeBorder(Color.white.opacity(0.4), lineWidth: 1)) }
                VStack(alignment: .leading, spacing: 1) {
                    Text(l.pickLabel).font(NF.title(20, .heavy)).tracking(0.3).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                    Text(l.eventTitle.replacingOccurrences(of: "?", with: "")).font(NF.label(11.5, .medium)).foregroundStyle(.white.opacity(0.6)).lineLimit(1)
                }
                Spacer(minLength: 4)
                VStack(alignment: .trailing, spacing: -3) {
                    Text("\(Int((p * 100).rounded()))%").font(NF.title(30, .black))
                        .foregroundStyle(p >= 0.65 ? Neon.win : (p >= 0.4 ? Neon.gold : Neon.loss))
                    Text("CHANCE").font(NF.label(9, .heavy)).tracking(1.2).foregroundStyle(.white.opacity(0.5))
                }
                Button { Haptic.tap(); withAnimation(.smooth(duration: 0.3)) { store.remove(l) } } label: {
                    Image(systemName: "xmark").font(.system(size: 10, weight: .heavy)).foregroundStyle(.white.opacity(0.7))
                        .frame(width: 24, height: 24).background(Color.white.opacity(0.12), in: Circle())
                }
                .buttonStyle(.borderless)
            }
            HStack(spacing: 8) {
                chip("PRICE", "\(Int((l.entryCost * 100).rounded()))¢")
                chip("ENTRY", "\(Int((l.entryProb * 100).rounded()))%")
                let d = Int(((l.probNow - l.entryProb) * 100).rounded())
                chip("MOVE", d == 0 ? "–" : (d > 0 ? "▲\(d)" : "▼\(abs(d))"))
                if let w = l.won { chip("RESULT", w ? "WON" : "LOST") }
            }
            let isOpen = open.contains(l.id)
            Button {
                Haptic.tap()
                withAnimation(.snappy(duration: 0.25)) { if isOpen { open.remove(l.id) } else { open.insert(l.id) } }
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "sparkles").font(.system(size: 12, weight: .bold))
                    Text(isOpen ? "HIDE AI TAKE & LAST 5" : "SHOW AI TAKE & LAST 5").font(NF.title(14, .heavy)).tracking(1)
                    Spacer()
                    Image(systemName: "chevron.down").font(.system(size: 12, weight: .heavy)).rotationEffect(.degrees(isOpen ? 180 : 0))
                }
                .foregroundStyle(.white.opacity(0.85))
                .padding(.horizontal, 14).frame(height: 38)
                .background(Color.white.opacity(0.08), in: Capsule())
            }
            .buttonStyle(.plain)
            if isOpen {
                VStack(alignment: .leading, spacing: 10) {
                    if isProp, let sp = l.sportEnum, l.yes { LegForm(name: split[0], sport: sp, ticker: l.ticker, label: split[1]) }
                    PickInsightView(leg: l, accent: Color.white)
                }
                .transition(.opacity)
            }
        }
        .padding(14))
    }

    private func chip(_ k: String, _ v: String) -> some View {
        VStack(spacing: -1) {
            Text(k).font(NF.label(9, .heavy)).tracking(1.1).foregroundStyle(.white.opacity(0.5))
            Text(v).font(NF.title(17, .heavy))
        }
        .frame(maxWidth: .infinity).padding(.vertical, 6)
        .background(Color.white.opacity(0.09), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
    }
}

/// Last five games for a player prop, with the line marked.
struct LegForm: View {
    let name: String
    let sport: Sport
    let ticker: String
    let label: String
    @State private var games: [(String, Double)] = []
    @State private var done = false

    private var statLabel: String? {
        let t = ticker.uppercased()
        if t.contains("PTS") { return "PTS" }
        if t.contains("REB") { return "REB" }
        if t.contains("AST") { return "AST" }
        if t.contains("3PT") { return "3PT" }
        if t.contains("GOAL") { return "G" }
        return nil
    }
    private var line: Double? {
        guard let r = label.range(of: #"[0-9]+(\.[0-9]+)?"#, options: .regularExpression) else { return nil }
        return Double(label[r])
    }

    var body: some View {
        Group {
            if statLabel == nil { EmptyView() }
            else if !done { RoundedRectangle(cornerRadius: 12).fill(Color.white.opacity(0.08)).frame(height: 54).shimmer() }
            else if games.isEmpty { Text("No recent games found for \(name).").font(NF.label(11, .medium)).foregroundStyle(.white.opacity(0.5)) }
            else {
                let l = line ?? 0
                let hits = games.filter { $0.1 >= l }.count
                VStack(spacing: 6) {
                    HStack {
                        Text("LAST 5").font(NF.label(10, .heavy)).tracking(1.4).foregroundStyle(Neon.textDim)
                        Spacer()
                        Text("\(hits)/\(games.count) cleared").font(NF.title(14, .heavy)).foregroundStyle(hits >= 3 ? Neon.win : Neon.loss)
                    }
                    HStack(alignment: .bottom, spacing: 7) {
                        ForEach(Array(games.enumerated()), id: \.offset) { _, g in
                            let ok = g.1 >= l
                            let top = max(games.map(\.1).max() ?? 1, l) * 1.1
                            VStack(spacing: 2) {
                                Text(g.1 == g.1.rounded() ? String(Int(g.1)) : String(format: "%.1f", g.1)).font(NF.label(11, .heavy))
                                RoundedRectangle(cornerRadius: 5, style: .continuous)
                                    .fill(ok ? Neon.win : Neon.magenta.opacity(0.7))
                                    .frame(height: max(6, 38 * CGFloat(g.1 / max(top, 1))))
                                Text(g.0).font(NF.label(9, .heavy)).foregroundStyle(.white.opacity(0.6)).lineLimit(1).minimumScaleFactor(0.6)
                            }
                            .frame(maxWidth: .infinity)
                        }
                    }
                    .frame(height: 70, alignment: .bottom)
                }
                .padding(10)
                .background(Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
        }
        .task {
            guard let label = statLabel else { done = true; return }
            let e = await PlayerCache.shared.entry(name: name, sport: sport)
            if let idx = e.labels.firstIndex(of: label) {
                let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "MMM d yyyy"
                let now = Date(); let year = Calendar.current.component(.year, from: now)
                let dated: [(Date, String, Double)] = e.rows.compactMap { r in
                    guard idx < r.stats.count, let rg = r.stats[idx].range(of: #"[0-9]+(\.[0-9]+)?"#, options: .regularExpression),
                          let v = Double(r.stats[idx][rg]) else { return nil }
                    var d = f.date(from: "\(r.subtitle) \(year)") ?? .distantPast
                    if d > now.addingTimeInterval(7 * 86400) { d = f.date(from: "\(r.subtitle) \(year - 1)") ?? d }
                    return (d, r.title.isEmpty ? r.subtitle : r.title, v)
                }
                games = dated.sorted { $0.0 > $1.0 }.prefix(5).reversed().map { ($0.1, $0.2) }
            }
            done = true
        }
    }
}
