import SwiftUI

struct RootView: View {
    @State private var tab = 0
    private let items: [(String, String)] = [
        ("Scores", "bolt.fill"), ("Favorites", "star.fill"), ("Standings", "list.number"),
        ("News", "newspaper.fill"), ("Parlay", "ticket.fill"), ("Search", "magnifyingglass")
    ]

    var body: some View {
        ZStack {
            Neon.black.ignoresSafeArea()
            // Only the visible tab is alive: hidden tabs no longer burn CPU, memory or animations.
            page(tab)
                .id(tab)
                .environment(\.tabActive, true)
                .transition(.opacity)
        }
        .animation(.easeOut(duration: 0.24), value: tab)
        .scrollIndicators(.hidden)
        .overlay(alignment: .bottom) {
            FloatingTabBar(tab: tab, items: items) { i in
                tab = i
            }
        }
    }

    @ViewBuilder private func page(_ i: Int) -> some View {
        switch i {
        case 0: ScoresView()
        case 1: FavoritesView()
        case 2: StandingsView()
        case 3: NewsView()
        case 4: ParlayView(active: tab == 4)
        default: SearchView()
        }
    }
}

struct FloatingTabBar: View {
    let tab: Int
    let items: [(String, String)]
    var onSelect: (Int) -> Void
    @Namespace private var ns

    var body: some View {
        HStack(spacing: 2) {
            ForEach(0..<items.count, id: \.self) { i in
                let on = tab == i
                Button {
                    if tab != i { Sfx.play(.app); Haptic.tap(); onSelect(i) }
                } label: {
                    VStack(spacing: 3) {
                        Image(systemName: items[i].1).font(.system(size: 17, weight: .bold))
                            .symbolEffect(.bounce, value: on)
                        Text(items[i].0.uppercased()).font(NF.label(9.5, .heavy)).tracking(0.5).lineLimit(1).minimumScaleFactor(0.8)
                    }
                    .foregroundStyle(on ? Neon.cyan : Color.white.opacity(0.55))
                    .frame(maxWidth: .infinity).padding(.vertical, 8)
                    .background {
                        if on {
                            RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color.white.opacity(0.10))
                                .matchedGeometryEffect(id: "tabPill", in: ns)
                        }
                    }
                }
                .buttonStyle(.plain)
            }
        }
        .padding(6)
        .background {
            ZStack {
                RoundedRectangle(cornerRadius: 26, style: .continuous).fill(.ultraThinMaterial)
                RoundedRectangle(cornerRadius: 26, style: .continuous).fill(Neon.black.opacity(0.55))
            }
        }
        .overlay(RoundedRectangle(cornerRadius: 26, style: .continuous).strokeBorder(Color.white.opacity(0.12)))
        .shadow(color: .black.opacity(0.5), radius: 14, y: 6)
        .padding(.horizontal, 12).padding(.bottom, 4)
    }
}

struct SportPicker: View {
    @Binding var selection: Sport
    var onChange: (Sport) -> Void
    @Namespace private var ns

    var body: some View {
        HStack(spacing: 8) {
            ForEach(Sport.allCases) { sport in
                let on = selection == sport
                Button {
                    selection = sport
                    onChange(sport)
                } label: {
                    LeagueLogo(sport: sport, tint: on ? Neon.cyan : .white)
                        .padding(.horizontal, 8).padding(.vertical, 7)
                        .frame(maxWidth: .infinity).frame(height: 58)
                        .background { glass(on: on) }
                        .opacity(on ? 1 : 0.9)
                }
                .buttonStyle(PressStyle())
                .accessibilityLabel(sport.fullName)
            }
        }
        .animation(.spring(response: 0.38, dampingFraction: 0.82), value: selection)
        .padding(.horizontal, 16)
    }

    /// Frosted "liquid glass" tile: blur, soft inner light, hairline edge; cyan glow when selected.
    private func glass(on: Bool) -> some View {
        let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)
        return ZStack {
            shape.fill(.ultraThinMaterial)
            shape.fill(LinearGradient(colors: [Color.white.opacity(on ? 0.16 : 0.10), Color.white.opacity(0.02)], startPoint: .top, endPoint: .bottom))
            if on {
                shape.fill(Neon.cyan.opacity(0.14))
                    .matchedGeometryEffect(id: "sportGlass", in: ns)
            }
            shape.strokeBorder(LinearGradient(colors: [Color.white.opacity(on ? 0.7 : 0.38), Color.white.opacity(0.04)],
                                              startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1)
            if on { shape.strokeBorder(Neon.cyan.opacity(0.75), lineWidth: 1.3).matchedGeometryEffect(id: "sportEdge", in: ns) }
        }
        .shadow(color: on ? Neon.cyan.opacity(0.35) : .clear, radius: 10)
    }
}

/// Official league mark, turned into a translucent single-tone "glass" logo so it blends into the background.
struct LeagueLogo: View {
    let sport: Sport
    var tint: Color = .white
    @State private var image: UIImage?

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image).resizable().scaledToFit()
                    .colorMultiply(tint).opacity(0.88)
            } else {
                Image(systemName: sport.symbol).font(.system(size: 22, weight: .bold)).foregroundStyle(tint.opacity(0.85))
            }
        }
        .task(id: sport) { image = await LeagueLogoStore.shared.image(for: sport) }
    }
}

actor LeagueLogoStore {
    static let shared = LeagueLogoStore()
    private var memory: [Sport: UIImage] = [:]

    private func candidates(_ s: Sport) -> [String] {
        switch s {
        case .nba: return ["https://a.espncdn.com/i/teamlogos/leagues/500/nba.png"]
        case .nfl: return ["https://a.espncdn.com/i/teamlogos/leagues/500/nfl.png"]
        case .mlb: return ["https://a.espncdn.com/i/teamlogos/leagues/500/mlb.png"]
        case .nhl: return ["https://a.espncdn.com/i/teamlogos/leagues/500/nhl.png"]
        case .atp: return ["https://upload.wikimedia.org/wikipedia/en/thumb/3/3f/ATP_Tour_logo.svg/640px-ATP_Tour_logo.svg.png",
                           "https://en.wikipedia.org/wiki/Special:FilePath/ATP_Tour_logo.svg?width=640",
                           "https://a.espncdn.com/i/teamlogos/leagues/500/atp.png"]
        case .wta: return ["https://en.wikipedia.org/wiki/Special:FilePath/WTA_Tour_logo.svg?width=640",
                           "https://en.wikipedia.org/wiki/Special:FilePath/WTA_logo.svg?width=640",
                           "https://commons.wikimedia.org/wiki/Special:FilePath/WTA_Tour_logo.svg?width=640",
                           "https://a.espncdn.com/i/teamlogos/leagues/500/wta.png"]
        }
    }

    private func file(_ s: Sport) -> URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("league-\(s.rawValue).png")
    }

    func image(for s: Sport) async -> UIImage? {
        if let m = memory[s] { return m }
        if let d = try? Data(contentsOf: file(s)), let img = UIImage(data: d) { memory[s] = img; return img }
        for c in candidates(s) {
            guard let url = URL(string: c) else { continue }
            var req = URLRequest(url: url); req.timeoutInterval = 12
            req.setValue("NeonScore/2.0", forHTTPHeaderField: "User-Agent")
            guard let (data, resp) = try? await URLSession.shared.data(for: req),
                  (resp as? HTTPURLResponse)?.statusCode == 200,
                  let raw = UIImage(data: data), let glass = Self.glassify(raw) else { continue }
            if let png = glass.pngData() { try? png.write(to: file(s)) }
            memory[s] = glass
            return glass
        }
        return nil
    }

    /// Flatten the logo to a soft light monochrome while keeping its shape and transparency.
    private static func glassify(_ img: UIImage) -> UIImage? {
        guard let cg = img.cgImage else { return nil }
        let maxSide: CGFloat = 220
        let scale = min(1, maxSide / CGFloat(max(cg.width, cg.height)))
        let w = max(1, Int(CGFloat(cg.width) * scale)), h = max(1, Int(CGFloat(cg.height) * scale))
        var px = [UInt8](repeating: 0, count: w * h * 4)
        guard let ctx = CGContext(data: &px, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
        for i in stride(from: 0, to: px.count, by: 4) {
            let a = Double(px[i + 3]) / 255
            if a == 0 { continue }
            let r = Double(px[i]) / 255 / a, g = Double(px[i + 1]) / 255 / a, b = Double(px[i + 2]) / 255 / a
            let luma = 0.299 * r + 0.587 * g + 0.114 * b
            let v = min(1, 0.55 + luma * 0.45)          // lift dark logos so they read on dark glass
            let out = UInt8(min(255, v * a * 255))
            px[i] = out; px[i + 1] = out; px[i + 2] = out
        }
        guard let outCG = ctx.makeImage() else { return nil }
        return UIImage(cgImage: outCG)
    }
}
