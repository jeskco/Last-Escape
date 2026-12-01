import SwiftUI

// MARK: - Shared "home screen" building blocks: cardless top band, fit-to-screen jumbo grid, cards that expand in place.

struct FramesKey: PreferenceKey {
    static var defaultValue: [String: CGRect] = [:]
    static func reduce(value: inout [String: CGRect], nextValue: () -> [String: CGRect]) { value.merge(nextValue()) { $1 } }
}

extension View {
    /// Reports this view's frame (in the expand area) so a panel can grow out of it.
    func reportFrame(_ id: String) -> some View {
        background(GeometryReader { g in Color.clear.preference(key: FramesKey.self, value: [id: g.frame(in: .named("expandArea"))]) })
    }

    /// While a panel is open, tapping this view closes it (used on the header band and controls outside the panel).
    func closesPanel(_ isOpen: Bool, _ close: @escaping () -> Void) -> some View {
        overlay {
            if isOpen { Color.clear.contentShape(Rectangle()).onTapGesture { close() } }
        }
    }

    /// Frosted glass tile used by the jumbo cards.
    func glassTile(radius: CGFloat = 22) -> some View {
        background {
            let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
            ZStack {
                shape.fill(Neon.surface.opacity(0.72))
                shape.fill(LinearGradient(colors: [Color.white.opacity(0.09), .clear], startPoint: .top, endPoint: .bottom))
            }
        }
        .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous)
            .strokeBorder(LinearGradient(colors: [Color.white.opacity(0.22), Color.white.opacity(0.05)], startPoint: .top, endPoint: .bottom), lineWidth: 1))
    }
}

/// Owns the open / close animation of one expanding panel.
final class ExpandController<Item: Equatable>: ObservableObject {
    @Published var item: Item?
    @Published var expanded = false
    @Published var showContent = false
    var from: CGRect = .zero
    var frames: [String: CGRect] = [:]
    var isOpen: Bool { item != nil }

    func open(_ i: Item, frameID: String) {
        Haptic.tap(); Sfx.play(.app)
        from = frames[frameID] ?? CGRect(x: 16, y: 0, width: 160, height: 96)
        item = i
        expanded = false; showContent = false
        AmbientPlayer.shared.setActive(false)
        DispatchQueue.main.async {
            withAnimation(.spring(response: 0.36, dampingFraction: 0.86)) { self.expanded = true }
        }
        // heavy content only appears once the card has finished growing
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.24) {
            if self.item != nil && self.expanded { withAnimation(.easeOut(duration: 0.16)) { self.showContent = true } }
        }
    }

    func swap(_ i: Item) { withAnimation(.easeInOut(duration: 0.25)) { item = i } }

    func close(animated: Bool = true) {
        guard item != nil else { return }
        if !animated { item = nil; expanded = false; showContent = false; resume(); return }
        Haptic.tap()
        withAnimation(.easeIn(duration: 0.08)) { showContent = false }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.06) {
            withAnimation(.spring(response: 0.32, dampingFraction: 0.9)) { self.expanded = false }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.38) {
            if !self.expanded { self.item = nil; self.resume() }
        }
    }

    private func resume() {
        if UserDefaults.standard.object(forKey: "bgVideo2") as? Bool ?? false { AmbientPlayer.shared.setActive(true) }
    }
}

/// The area under the top band. Content sits in it; a tapped card grows into a full panel in the same spot.
struct ExpandHost<Item: Equatable, Content: View, Detail: View>: View {
    @ObservedObject var ex: ExpandController<Item>
    var title: (Item) -> String
    var trailing: (Item) -> AnyView = { _ in AnyView(Color.clear.frame(width: 38, height: 38)) }
    @ViewBuilder var content: () -> Content
    @ViewBuilder var detail: (Item) -> Detail

    var body: some View {
        ZStack {
            content()
                .opacity(ex.isOpen ? (ex.expanded ? 0 : 1) : 1)
                .animation(.easeInOut(duration: 0.16), value: ex.expanded)
                .allowsHitTesting(!ex.isOpen)
            if ex.item != nil {
                Color.black.opacity(0.001).contentShape(Rectangle()).onTapGesture { ex.close() }
                panel
            }
        }
        .coordinateSpace(name: "expandArea")
        .onPreferenceChange(FramesKey.self) { ex.frames = $0 }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var panel: some View {
        GeometryReader { geo in
            let target = CGRect(x: 12, y: 0, width: geo.size.width - 24, height: geo.size.height)
            let r = ex.expanded ? target : ex.from
            let shape = RoundedRectangle(cornerRadius: ex.expanded ? 30 : 22, style: .continuous)
            ZStack(alignment: .top) {
                shape.fill(Neon.surface.opacity(0.97))
                shape.fill(LinearGradient(colors: [Color.white.opacity(0.07), .clear], startPoint: .top, endPoint: .bottom))
                VStack(spacing: 0) {
                    HStack {
                        Button { ex.close() } label: {
                            Image(systemName: "chevron.down").font(.system(size: 15, weight: .heavy))
                                .frame(width: 38, height: 38).background(Color.white.opacity(0.10), in: Circle())
                        }
                        .buttonStyle(PressStyle())
                        Spacer()
                        if let it = ex.item {
                            Text(title(it).uppercased()).font(NF.label(12, .heavy)).tracking(1.6).foregroundStyle(Neon.textDim).lineLimit(1)
                        }
                        Spacer()
                        if let it = ex.item { trailing(it) }
                    }
                    .padding(.horizontal, 20).padding(.top, 18).padding(.bottom, 4)
                    .contentShape(Rectangle())
                    .gesture(DragGesture().onEnded { if $0.translation.height > 50 { ex.close() } })
                    if ex.showContent, let it = ex.item { detail(it).transition(.opacity) }
                    else { Spacer(minLength: 0) }
                }
                .opacity(ex.expanded ? 1 : 0)
                .animation(.easeOut(duration: 0.14), value: ex.expanded)
            }
            .frame(width: r.width, height: r.height)
            .clipShape(shape)
            .overlay(shape.strokeBorder(Color.white.opacity(0.16), lineWidth: 1))
            .position(x: r.midX, y: r.midY)
        }
    }
}

/// Cardless header: big title, optional accessory, optional extra row. Fades into the screen instead of sitting in a card.
struct TopBand<Accessory: View, Extra: View>: View {
    let title: String
    var subtitle: String? = nil
    @ViewBuilder var accessory: () -> Accessory
    @ViewBuilder var extra: () -> Extra

    var body: some View {
        VStack(spacing: 2) {
            HStack(alignment: .center, spacing: 8) {
                ScreenTitle(eyebrow: "", title: title, subtitle: subtitle)
                Spacer(minLength: 0)
                accessory()
            }
            extra()
        }
        .padding(.horizontal, 20)
        .background(alignment: .top) {
            LinearGradient(colors: [Neon.black.opacity(0.78), Neon.black.opacity(0.45), .clear], startPoint: .top, endPoint: .bottom)
                .padding(.horizontal, -20).padding(.bottom, -14).ignoresSafeArea(edges: .top)
        }
    }
}

/// Small round glass button for band accessories.
struct BandButton: View {
    let icon: String
    var tint: Color = .white
    var filled = false
    let action: () -> Void
    var body: some View {
        Button { Haptic.tap(); action() } label: {
            Image(systemName: icon).font(.system(size: 15, weight: .bold))
                .foregroundStyle(filled ? Neon.black : tint.opacity(0.95))
                .frame(width: 40, height: 40)
                .background { if filled { Circle().fill(Neon.gradient) } else { Circle().fill(.ultraThinMaterial) } }
                .overlay(Circle().strokeBorder(Color.white.opacity(0.2), lineWidth: 1))
        }
        .buttonStyle(PressStyle())
    }
}

/// "+N more" tile that opens the full list.
struct MoreTile: View {
    let count: Int
    var body: some View {
        VStack(spacing: 4) {
            Image(systemName: "square.grid.2x2.fill").font(.system(size: 24, weight: .semibold)).foregroundStyle(Neon.cyan)
            Text("+\(count) MORE").font(NF.title(17, .heavy)).tracking(1)
            Text("tap to open all").font(NF.label(10.5, .medium)).foregroundStyle(Neon.textFaint)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .glassTile()
    }
}

/// Lays jumbo tiles out so they always fit the space they are given: no scrolling. What does not fit becomes a "+N more" tile.
struct FitGrid<T: Identifiable, Tile: View>: View {
    let items: [T]
    var columns = 2
    var cardH: CGFloat = 96
    var gap: CGFloat = 10
    var moreID = "more"
    let tile: (T, Int) -> Tile
    let onMore: () -> Void

    private enum Cell: Identifiable {
        case item(T, Int), more(Int)
        var id: String { switch self { case .item(let t, _): return "\(t.id)"; case .more: return "more" } }
    }

    var body: some View {
        GeometryReader { geo in
            let rows = max(1, Int((geo.size.height + gap) / (cardH + gap)))
            let cap = rows * columns
            let shown = items.count > cap ? Array(items.prefix(cap - 1)) : items
            let hidden = items.count - shown.count
            let cells: [Cell] = shown.enumerated().map { .item($1, $0) } + (hidden > 0 ? [.more(hidden)] : [])
            let usedRows = max(1, Int((Double(cells.count) / Double(columns)).rounded(.up)))
            let stretch = (geo.size.height - gap * CGFloat(usedRows - 1)) / CGFloat(usedRows)
            let h = hidden > 0 || items.count >= cap - 1 ? min(cardH * 1.3, max(cardH, stretch)) : cardH
            VStack(spacing: gap) {
                ForEach(0..<usedRows, id: \.self) { r in
                    HStack(spacing: gap) {
                        ForEach(0..<columns, id: \.self) { c in
                            let idx = r * columns + c
                            if idx < cells.count {
                                cellView(cells[idx], idx).frame(maxWidth: .infinity)
                            } else { Color.clear.frame(maxWidth: .infinity) }
                        }
                    }
                    .frame(height: h)
                }
                Spacer(minLength: 0)
            }
        }
    }

    @ViewBuilder private func cellView(_ cell: Cell, _ idx: Int) -> some View {
        switch cell {
        case .item(let t, let i): tile(t, i).riseIn(idx)
        case .more(let n):
            Button { Haptic.tap(); onMore() } label: { MoreTile(count: n) }
                .buttonStyle(PressStyle())
                .reportFrame(moreID)
                .riseIn(idx)
        }
    }
}

extension TopBand where Extra == EmptyView {
    init(title: String, subtitle: String? = nil, @ViewBuilder accessory: @escaping () -> Accessory) {
        self.init(title: title, subtitle: subtitle, accessory: accessory, extra: { EmptyView() })
    }
}

/// Centered friendly message for empty / loading states.
struct EmptyNote: View {
    let icon: String
    let text: String
    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: icon).font(.system(size: 46)).foregroundStyle(Neon.gradientDiag)
            Text(text).font(NF.body(15, .medium)).foregroundStyle(Neon.textDim).multilineTextAlignment(.center)
        }
        .padding(.horizontal, 30)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
