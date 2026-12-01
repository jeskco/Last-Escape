import SwiftUI

/// Choose the favorite team whose two colors theme the whole app.
struct TeamThemePicker: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var app = AppStore.shared
    @State private var chosen = ThemeStore.chosenID

    private func teams(_ s: Sport) -> [TeamInfo] {
        app.teamDirectory.values.filter { $0.sport == s }.sorted { $0.name < $1.name }
    }

    var body: some View {
        ZStack {
            NeonBackground()
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    HStack {
                        ScreenTitle(eyebrow: "", title: "Team theme", subtitle: "Pick your team. Two colors, whole app.")
                        Spacer()
                        Button { dismiss() } label: {
                            Image(systemName: "xmark").font(.system(size: 14, weight: .heavy))
                                .frame(width: 38, height: 38).background(Color.white.opacity(0.1), in: Circle())
                        }.buttonStyle(PressStyle())
                    }
                    Button { pick(nil) } label: {
                        HStack(spacing: 10) {
                            Image(systemName: "circle.lefthalf.filled").font(.system(size: 20))
                            Text("SOFT BLACK · NO TEAM").font(NF.title(18, .heavy)).tracking(1)
                            Spacer()
                            if chosen.isEmpty { Image(systemName: "checkmark.circle.fill") }
                        }
                        .padding(14).frame(maxWidth: .infinity)
                        .background(Color.white.opacity(chosen.isEmpty ? 0.14 : 0.06), in: Capsule())
                        .overlay(Capsule().strokeBorder(Color.white.opacity(chosen.isEmpty ? 0.5 : 0.1)))
                    }
                    .buttonStyle(PressStyle())
                    if app.teamDirectory.isEmpty { ProgressView().tint(.white).frame(maxWidth: .infinity).padding(.top, 30) }
                    ForEach(Sport.allCases.filter { $0.hasTeams }) { sport in
                        let list = teams(sport)
                        if !list.isEmpty {
                            Text(sport.title.uppercased()).font(NF.label(12, .heavy)).tracking(1.6).foregroundStyle(Neon.textDim)
                            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 3), spacing: 10) {
                                ForEach(list) { t in tile(t) }
                            }
                        }
                    }
                }
                .padding(16).padding(.bottom, 20)
            }
        }
        .preferredColorScheme(.dark)
        .scrollIndicators(.hidden)
        .task { await app.loadTeamDirectory() }
    }

    private func tile(_ t: TeamInfo) -> some View {
        let on = chosen == t.id
        let p = ThemeStore.bright(t.color) ?? .white
        let q = ThemeStore.bright(t.alt) ?? .white
        return Button { pick(t) } label: {
            VStack(spacing: 6) {
                LogoView(url: t.logo, fallback: t.short, size: 44, sport: t.sport, teamId: t.teamId)
                Text(t.name).font(NF.label(12, .heavy)).lineLimit(2).multilineTextAlignment(.center).minimumScaleFactor(0.75).frame(height: 30)
                HStack(spacing: 4) {
                    Capsule().fill(p).frame(width: 22, height: 6)
                    Capsule().fill(q).frame(width: 22, height: 6)
                }
            }
            .padding(.vertical, 10).padding(.horizontal, 4).frame(maxWidth: .infinity)
            .background(Color.white.opacity(on ? 0.14 : 0.06), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(on ? p : Color.white.opacity(0.1), lineWidth: on ? 1.8 : 1))
        }
        .buttonStyle(PressStyle())
    }

    private func pick(_ t: TeamInfo?) {
        Haptic.success(); Sfx.play(.app)
        ThemeStore.shared.choose(t)
        chosen = t?.id ?? ""
        dismiss()
    }
}
