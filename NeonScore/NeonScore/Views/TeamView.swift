import SwiftUI

struct TeamView: View {
    @EnvironmentObject var store: AppStore
    let team: TeamInfo
    var embedded = false
    @State private var page: TeamPage?
    @State private var loading = true
    @State private var tab = 0
    @Namespace private var ns

    private var color: Color { Color.team(page?.colorHex, fallback: team.sport.accent) }

    private var upcoming: [Match] {
        (page?.games ?? []).filter { $0.state != .finished }
            .sorted { ($0.start ?? .distantFuture) < ($1.start ?? .distantFuture) }
    }
    private var results: [Match] {
        (page?.games ?? []).filter { $0.state == .finished }
            .sorted { ($0.start ?? .distantPast) > ($1.start ?? .distantPast) }
    }

    var body: some View {
        ZStack {
            if !embedded { NeonBackground(sport: team.sport) }
            ScrollView {
                VStack(spacing: 18) {
                    hero
                    segments
                    if loading { SkeletonList(count: 3, height: 120) }
                    else if tab == 0 { schedule.transition(.opacity.combined(with: .offset(y: 8))) }
                    else { roster.transition(.opacity.combined(with: .offset(y: 8))) }
                }
                .animation(.smooth(duration: 0.28), value: tab)
                .animation(.smooth(duration: 0.3), value: loading)
                .padding(.vertical, 10)
                .padding(.bottom, 30)
            }
            .contentMargins(.bottom, embedded ? 16 : 76, for: .scrollContent)
        }
        .navigationTitle(team.short)
        .navigationBarTitleDisplayMode(.inline)
        .task {
            page = try? await ESPNService.shared.teamPage(team)
            loading = false
        }
    }

    private var hero: some View {
        let shape = RoundedRectangle(cornerRadius: 30, style: .continuous)
        return VStack(spacing: 12) {
            LogoView(url: team.logo, fallback: team.short, size: 100, sport: team.sport, teamId: team.teamId)
                .shadow(color: color.opacity(0.6), radius: 20)
            Text(page?.name ?? team.name).font(NF.display(34, .black)).multilineTextAlignment(.center)
                .lineLimit(2).minimumScaleFactor(0.7)
            HStack(spacing: 8) {
                if let r = page?.record, !r.isEmpty { InfoChip(icon: "chart.bar.fill", text: r) }
                if let s = page?.standing, !s.isEmpty { InfoChip(icon: "trophy.fill", text: s, tint: Neon.gold) }
            }
            if let v = page?.venue, !v.isEmpty { InfoChip(icon: "mappin.and.ellipse", text: v, tint: Neon.magenta) }
            Button { store.toggle(team) } label: {
                HStack(spacing: 8) {
                    Image(systemName: store.isFavorite(team) ? "star.fill" : "star")
                    Text(store.isFavorite(team) ? "FOLLOWING" : "FOLLOW").font(NF.label(14, .heavy)).tracking(1)
                }
                .padding(.horizontal, 22).padding(.vertical, 10)
                .foregroundStyle(store.isFavorite(team) ? Color.black : Neon.cyan)
                .background(store.isFavorite(team) ? AnyShapeStyle(Neon.gradient) : AnyShapeStyle(Neon.cyan.opacity(0.15)), in: Capsule())
            }
            .buttonStyle(PressStyle())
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

    private var segments: some View {
        HStack(spacing: 0) {
            ForEach(Array(["SCHEDULE", "ROSTER"].enumerated()), id: \.offset) { i, title in
                Button { Haptic.tap(); withAnimation(.snappy) { tab = i } } label: {
                    Text(title).font(NF.label(13, .heavy)).tracking(0.8)
                        .foregroundStyle(tab == i ? Color.black : Color.white.opacity(0.8))
                        .frame(maxWidth: .infinity).padding(.vertical, 10)
                        .background {
                            if tab == i { Capsule().fill(Neon.cyan).matchedGeometryEffect(id: "seg", in: ns) }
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

    private var schedule: some View {
        VStack(spacing: 18) {
            if !upcoming.isEmpty {
                VStack(spacing: 10) {
                    SectionTitle(text: "Next up", trailing: "\(min(upcoming.count, 6)) games")
                    ForEach(upcoming.prefix(6)) { m in
                        NavigationLink(value: m) { MatchRow(match: m).neonCard(padding: 0) }.buttonStyle(PressStyle())
                    }
                }
                .padding(.horizontal, 16)
            }
            if !results.isEmpty {
                VStack(spacing: 10) {
                    SectionTitle(text: "Recent results")
                    ForEach(results.prefix(8)) { m in
                        NavigationLink(value: m) { MatchRow(match: m).neonCard(padding: 0) }.buttonStyle(PressStyle())
                    }
                }
                .padding(.horizontal, 16)
            }
            if upcoming.isEmpty && results.isEmpty {
                Text("No schedule available right now.").font(NF.body(15)).foregroundStyle(Neon.textDim).padding(.top, 30)
            }
        }
    }

    private var roster: some View {
        VStack(spacing: 18) {
            if let groups = page?.roster, !groups.isEmpty {
                ForEach(groups) { g in
                    VStack(spacing: 8) {
                        SectionTitle(text: g.title, trailing: "\(g.players.count)")
                        ForEach(g.players) { p in
                            NavigationLink(value: PlayerInfo(sport: team.sport, playerId: p.id, name: p.name, headshot: p.headshot)) {
                            HStack(spacing: 12) {
                                Headshot(url: p.headshot, name: p.name, size: 46)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(p.name).font(NF.body(15, .semibold)).lineLimit(1)
                                    if !p.detail.isEmpty { Text(p.detail).font(NF.label(12, .medium)).foregroundStyle(Neon.textFaint).lineLimit(1) }
                                }
                                Spacer()
                                VStack(alignment: .trailing, spacing: 0) {
                                    if !p.jersey.isEmpty { Text("#\(p.jersey)").font(NF.display(22, .heavy)).foregroundStyle(color) }
                                    if !p.pos.isEmpty { Text(p.pos).font(NF.label(11, .heavy)).foregroundStyle(Neon.textDim) }
                                }
                            }
                            .neonCard(padding: 10)
                            }
                            .buttonStyle(PressStyle())
                        }
                    }
                    .padding(.horizontal, 16)
                }
            } else {
                Text("No roster available right now.").font(NF.body(15)).foregroundStyle(Neon.textDim).padding(.top, 30)
            }
        }
    }
}
