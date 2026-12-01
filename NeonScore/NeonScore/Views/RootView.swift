import SwiftUI

struct RootView: View {
    @State private var tab = 0

    var body: some View {
        TabView(selection: $tab) {
            ScoresView().tabItem { Label("Scores", systemImage: "bolt.fill") }.tag(0)
            FavoritesView().tabItem { Label("Favorites", systemImage: "star.fill") }.tag(1)
            StandingsView().tabItem { Label("Standings", systemImage: "list.number") }.tag(2)
            NewsView().tabItem { Label("News", systemImage: "newspaper.fill") }.tag(3)
            SearchView().tabItem { Label("Search", systemImage: "magnifyingglass") }.tag(4)
        }
        .onChange(of: tab) { _, _ in Sfx.play(.tick); Haptic.tap() }
    }
}

struct SportPicker: View {
    @Binding var selection: Sport
    var onChange: (Sport) -> Void

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                ForEach(Sport.allCases) { sport in
                    let on = selection == sport
                    Button {
                        selection = sport
                        onChange(sport)
                    } label: {
                        HStack(spacing: 7) {
                            Image(systemName: sport.symbol).font(.system(size: 14, weight: .bold))
                            Text(sport.title).font(NF.label(15, .heavy)).tracking(0.5)
                        }
                        .padding(.horizontal, 16).padding(.vertical, 10)
                        .foregroundStyle(on ? Color.black : Color.white)
                        .background(on ? AnyShapeStyle(Neon.gradient) : AnyShapeStyle(Color.white.opacity(0.08)), in: Capsule())
                        .overlay(Capsule().strokeBorder(Color.white.opacity(on ? 0 : 0.12), lineWidth: 1))
                        .shadow(color: on ? Neon.cyan.opacity(0.35) : .clear, radius: 10)
                    }
                    .buttonStyle(PressStyle())
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 4)
        }
    }
}
