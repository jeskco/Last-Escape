import SwiftUI

struct PlayerView: View {
    let player: PlayerInfo
    var embedded = false
    @State private var profile: PlayerProfile?
    @State private var loading = true
    @State private var tab = 0
    @Namespace private var ns

    private var color: Color { Color.team(profile?.colorHex, fallback: player.sport.accent) }
    private var tabs: [String] { ["OVERVIEW", "STATS", "GAME LOG"] }

    var body: some View {
        ZStack {
            if !embedded { NeonBackground(sport: player.sport) }
            ScrollView {
                VStack(spacing: 18) {
                    hero
                    segments
                    if loading { SkeletonList(count: 3, height: 120) }
                    else if profile == nil { missing }
                    else {
                        Group {
                            switch tab {
                            case 0: overview
                            case 1: statsTab
                            default: gameLog
                            }
                        }
                        .id(tab)
                        .transition(.opacity.combined(with: .offset(y: 8)))
                    }
                }
                .animation(.smooth(duration: 0.28), value: tab)
                .animation(.smooth(duration: 0.3), value: loading)
                .padding(.vertical, 10)
                .padding(.bottom, 30)
            }
            .contentMargins(.bottom, embedded ? 16 : 76, for: .scrollContent)
        }
        .navigationTitle(player.name)
        .navigationBarTitleDisplayMode(.inline)
        .task {
            profile = try? await ESPNService.shared.playerProfile(player)
            loading = false
        }
    }

    // MARK: Hero

    private var hero: some View {
        let shape = RoundedRectangle(cornerRadius: 30, style: .continuous)
        let name = profile?.name ?? player.name
        let line = [profile?.position, (profile?.jersey).flatMap { $0.isEmpty ? nil : "#\($0)" }]
            .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: "  ·  ")
        return VStack(spacing: 12) {
            Headshot(url: profile?.headshot ?? player.headshot, name: name, size: 118)
                .overlay(Circle().strokeBorder(color, lineWidth: 3))
                .shadow(color: color.opacity(0.6), radius: 20)
            Text(name).font(NF.display(34, .black)).multilineTextAlignment(.center)
                .lineLimit(2).minimumScaleFactor(0.7)
            if !line.isEmpty {
                Text(line.uppercased()).font(NF.label(13, .heavy)).tracking(1).foregroundStyle(Neon.textDim)
            }
            teamChip
        }
        .frame(maxWidth: .infinity)
        .padding(18)
        .background(
            ZStack {
                shape.fill(Neon.surface.opacity(0.88))
                shape.fill(RadialGradient(colors: [color.opacity(0.45), .clear], center: .top, startRadius: 0, endRadius: 280))
            }
        )
        .overlay(shape.strokeBorder(Color.white.opacity(0.14)))
        .shadow(color: Color.black.opacity(0.4), radius: 14, y: 6)
        .padding(.horizontal, 16)
    }

    @ViewBuilder private var teamChip: some View {
        if let p = profile, !p.teamName.isEmpty {
            let label = HStack(spacing: 8) {
                LogoView(url: p.teamLogo, fallback: String(p.teamName.prefix(3)), size: 22,
                         sport: player.sport.hasTeams ? player.sport : nil, teamId: p.teamId)
                Text(p.teamName).font(NF.label(14, .heavy)).lineLimit(1)
            }
            .padding(.horizontal, 12).padding(.vertical, 7)
            .background(Color.white.opacity(0.09), in: Capsule())
            if player.sport.hasTeams, let tid = p.teamId {
                NavigationLink(value: TeamInfo(sport: player.sport, teamId: tid, name: p.teamName, short: "", logo: p.teamLogo)) { label }
                    .buttonStyle(PressStyle())
            } else { label }
        }
    }

    private var segments: some View {
        HStack(spacing: 0) {
            ForEach(Array(tabs.enumerated()), id: \.offset) { i, title in
                Button { Haptic.tap(); withAnimation(.snappy) { tab = i } } label: {
                    Text(title).font(NF.label(13, .heavy)).tracking(0.8)
                        .foregroundStyle(tab == i ? Color.black : Color.white.opacity(0.8))
                        .frame(maxWidth: .infinity).padding(.vertical, 10)
                        .background {
                            if tab == i { Capsule().fill(Neon.cyan).matchedGeometryEffect(id: "pseg", in: ns) }
                        }
                }
                .buttonStyle(.plain)
            }
        }
        .padding(4)
        .background(Color.white.opacity(0.07), in: Capsule())
        .overlay(Capsule().strokeBorder(Color.white.opacity(0.10)))
        .padding(.horizontal, 16)
    }

    private var missing: some View {
        Text("No profile data available for this player.").font(NF.body(15)).foregroundStyle(Neon.textDim).padding(.top, 30)
    }

    // MARK: Overview

    private var overview: some View {
        VStack(spacing: 18) {
            if let p = profile, !p.summary.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    SectionTitle(text: p.summaryTitle.isEmpty ? "Season" : p.summaryTitle)
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 4), spacing: 10) {
                        ForEach(p.summary) { t in
                            VStack(spacing: 2) {
                                Text(t.value).font(NF.display(26, .black)).foregroundStyle(color)
                                    .lineLimit(1).minimumScaleFactor(0.6)
                                Text(t.label).font(NF.label(11, .heavy)).tracking(0.6).foregroundStyle(Neon.textDim)
                                    .lineLimit(1).minimumScaleFactor(0.7)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                            .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        }
                    }
                }
                .neonCard()
                .padding(.horizontal, 16)
            }
            if let p = profile, !p.bio.isEmpty {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                    ForEach(p.bio) { t in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(t.label).font(NF.label(10, .heavy)).tracking(1).foregroundStyle(Neon.textFaint)
                            Text(t.value).font(NF.body(15, .semibold)).lineLimit(2).minimumScaleFactor(0.8)
                        }
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        .neonCard(padding: 12)
                    }
                }
                .padding(.horizontal, 16)
            }
            if let p = profile, p.summary.isEmpty, p.bio.isEmpty { missing }
            if let first = profile?.tables.first {
                tableCard(first)
            }
        }
    }

    // MARK: Stats

    private var statsTab: some View {
        VStack(spacing: 16) {
            if let tables = profile?.tables, !tables.isEmpty {
                ForEach(tables) { t in tableCard(t) }
            } else {
                Text("No season stats available.").font(NF.body(15)).foregroundStyle(Neon.textDim).padding(.top, 30)
            }
        }
    }

    private func tableCard(_ t: StatTable) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionTitle(text: t.title)
            ScrollView(.horizontal, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 0) {
                    statRow(label: "", values: t.labels, header: true, zebra: false, highlight: false)
                    ForEach(Array(t.rows.enumerated()), id: \.element.id) { i, r in
                        statRow(label: r.label, values: r.values, header: false, zebra: i % 2 == 1, highlight: r.highlight)
                    }
                }
            }
        }
        .neonCard()
        .padding(.horizontal, 16)
    }

    private func statRow(label: String, values: [String], header: Bool, zebra: Bool, highlight: Bool) -> some View {
        HStack(spacing: 0) {
            Text(label).font(NF.label(13, .heavy)).foregroundStyle(highlight ? Neon.gold : .white)
                .frame(width: 92, alignment: .leading).lineLimit(1).minimumScaleFactor(0.7)
            ForEach(Array(values.enumerated()), id: \.offset) { _, v in
                Text(v).font(header ? NF.label(11, .heavy) : NF.label(14, highlight ? .heavy : .medium))
                    .foregroundStyle(header ? Neon.cyan : (highlight ? Neon.gold : .white))
                    .frame(width: 50, alignment: .trailing).lineLimit(1).minimumScaleFactor(0.7)
            }
        }
        .padding(.vertical, 6).padding(.horizontal, 6)
        .background(zebra ? Color.white.opacity(0.04) : Color.clear, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }

    // MARK: Game log

    private var gameLog: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let p = profile, !p.gameLog.isEmpty {
                SectionTitle(text: "Recent games").padding(.horizontal, 16)
                ScrollView(.horizontal, showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 0) {
                        logRow(title: "", sub: "", result: "", values: p.gameLogLabels, header: true, zebra: false)
                        ForEach(Array(p.gameLog.enumerated()), id: \.element.id) { i, g in
                            logRow(title: g.title, sub: g.subtitle, result: g.result, values: g.stats, header: false, zebra: i % 2 == 1)
                        }
                    }
                }
                .neonCard()
                .padding(.horizontal, 16)
            } else {
                Text("No game log available.").font(NF.body(15)).foregroundStyle(Neon.textDim)
                    .frame(maxWidth: .infinity).padding(.top, 30)
            }
        }
    }

    private func logRow(title: String, sub: String, result: String, values: [String], header: Bool, zebra: Bool) -> some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
                Text(title).font(NF.label(13, .heavy)).lineLimit(1)
                if !sub.isEmpty || !result.isEmpty {
                    Text([sub, result].filter { !$0.isEmpty }.joined(separator: " · "))
                        .font(NF.label(10, .semibold)).foregroundStyle(Neon.textFaint).lineLimit(1)
                }
            }
            .frame(width: 124, alignment: .leading)
            ForEach(Array(values.enumerated()), id: \.offset) { _, v in
                Text(v).font(header ? NF.label(11, .heavy) : NF.label(14, .medium))
                    .foregroundStyle(header ? Neon.cyan : .white)
                    .frame(width: 46, alignment: .trailing).lineLimit(1).minimumScaleFactor(0.7)
            }
        }
        .padding(.vertical, 6).padding(.horizontal, 6)
        .background(zebra ? Color.white.opacity(0.04) : Color.clear, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }
}
