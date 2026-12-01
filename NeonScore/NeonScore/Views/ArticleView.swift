import SwiftUI
import AVKit
import WebKit

/// In-app article reader: story text, photos and video all stay inside NeonScore.
struct ArticleView: View {
    let article: Article
    @State private var content: ArticleContent?
    @State private var loading = true
    @State private var showWeb = false

    private var videos: [ArticleVideo] {
        if let v = content?.videos, !v.isEmpty { return v }
        if let u = article.videoURL { return [ArticleVideo(url: u, title: article.headline, poster: article.image)] }
        return []
    }

    var body: some View {
        ZStack {
            NeonBackground()
            if showWeb, let link = article.link {
                ArticleWebView(url: link).ignoresSafeArea(edges: .bottom)
            } else {
                reader
            }
        }
        .navigationTitle(showWeb ? "ESPN" : "News")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                HStack(spacing: 14) {
                    if article.link != nil {
                        Button { Haptic.tap(); withAnimation(.snappy) { showWeb.toggle() } } label: {
                            Image(systemName: showWeb ? "doc.plaintext" : "globe").foregroundStyle(Neon.cyan)
                        }
                    }
                    if let link = article.link {
                        ShareLink(item: link) { Image(systemName: "square.and.arrow.up").foregroundStyle(Neon.cyan) }
                    }
                }
            }
        }
        .task {
            content = try? await ESPNService.shared.articleContent(article)
            loading = false
            // If the reader couldn't build anything, fall back to the full page, still inside the app.
            let empty = content == nil || (!(content?.hasText ?? false) && videos.isEmpty)
            if empty && article.link != nil { showWeb = true }
        }
    }

    private var reader: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                media
                VStack(alignment: .leading, spacing: 8) {
                    Text(article.headline).font(NF.title(36, .black)).tracking(0.3)
                        .fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: 8) {
                        if let by = content?.byline, !by.isEmpty { Text(by.uppercased()).font(NF.label(12, .heavy)).tracking(0.8).foregroundStyle(Neon.cyan) }
                        if let d = article.published { Text(d.formatted(.relative(presentation: .named))).font(NF.label(12, .semibold)).foregroundStyle(Neon.magenta) }
                    }
                }
                if !article.summary.isEmpty {
                    Text(article.summary).font(NF.body(17, .semibold)).foregroundStyle(.white.opacity(0.92))
                        .fixedSize(horizontal: false, vertical: true)
                }
                Rectangle().fill(Neon.gradient).frame(height: 2).clipShape(Capsule())

                if loading {
                    VStack(spacing: 10) {
                        SkeletonCard(height: 16); SkeletonCard(height: 16); SkeletonCard(height: 16)
                    }.padding(.top, 6)
                } else if let blocks = content?.blocks, !blocks.isEmpty {
                    ForEach(blocks) { b in blockView(b) }
                }

                if article.link != nil {
                    Button { Haptic.tap(); withAnimation(.snappy) { showWeb = true } } label: {
                        Label("Open full page in app", systemImage: "globe")
                            .font(NF.label(14, .heavy)).tracking(0.6)
                            .frame(maxWidth: .infinity).padding(.vertical, 13)
                            .foregroundStyle(Neon.cyan)
                            .background(Neon.cyan.opacity(0.14), in: Capsule())
                    }
                    .buttonStyle(PressStyle())
                    .padding(.top, 8)
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 40)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    @ViewBuilder private var media: some View {
        if !videos.isEmpty {
            ForEach(Array(videos.enumerated()), id: \.element.id) { i, v in InlineVideo(video: v, autoplay: i == 0) }
        } else if let img = article.image {
            RemoteImage(url: img).aspectRatio(16 / 9, contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
    }

    @ViewBuilder private func blockView(_ b: ArticleBlock) -> some View {
        switch b {
        case .text(_, let t):
            Text(t).font(NF.body(17, .regular)).lineSpacing(5).foregroundStyle(.white.opacity(0.9))
                .fixedSize(horizontal: false, vertical: true)
        case .heading(_, let t):
            Text(t).font(NF.title(28, .heavy)).tracking(0.4).padding(.top, 6)
                .fixedSize(horizontal: false, vertical: true)
        case .quote(_, let t):
            HStack(alignment: .top, spacing: 12) {
                Capsule().fill(Neon.magenta).frame(width: 4)
                Text(t).font(NF.body(17, .medium)).italic().foregroundStyle(.white.opacity(0.85))
                    .fixedSize(horizontal: false, vertical: true)
            }
        case .image(_, let url, let caption):
            VStack(alignment: .leading, spacing: 6) {
                RemoteImage(url: url).aspectRatio(16 / 9, contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                if let caption, !caption.isEmpty {
                    Text(caption).font(NF.label(12, .medium)).foregroundStyle(Neon.textFaint).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }
}

/// Silent looping preview (used on the news hero card for video stories).
struct MutedPreview: UIViewRepresentable {
    let url: URL

    final class Coordinator {
        let player = AVQueuePlayer()
        var looper: AVPlayerLooper?
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> PlayerHostView {
        let v = PlayerHostView()
        let c = context.coordinator
        c.player.isMuted = true
        c.player.allowsExternalPlayback = false
        c.looper = AVPlayerLooper(player: c.player, templateItem: AVPlayerItem(url: url))
        v.playerLayer.player = c.player
        v.playerLayer.videoGravity = .resizeAspectFill
        v.isUserInteractionEnabled = false
        c.player.play()
        return v
    }

    func updateUIView(_ uiView: PlayerHostView, context: Context) {}

    static func dismantleUIView(_ uiView: PlayerHostView, coordinator: Coordinator) {
        coordinator.player.pause()
        coordinator.looper?.disableLooping()
    }
}

/// An image that always fits the width it is given (never pushes the layout wider).
struct RemoteImage: View {
    let url: URL?
    var body: some View {
        Color.clear
            .overlay {
                AsyncImage(url: url) { phase in
                    if let image = phase.image { image.resizable().scaledToFill() }
                    else { Neon.surfaceHigh }
                }
            }
            .clipped()
    }
}

struct InlineVideo: View {
    let video: ArticleVideo
    var autoplay = false
    @State private var player: AVPlayer?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ZStack {
                Color.black
                if let player { VideoPlayer(player: player) }
                else { ProgressView().tint(Neon.cyan) }
            }
            .aspectRatio(16 / 9, contentMode: .fit)
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(Color.white.opacity(0.14)))
            if let t = video.title, !t.isEmpty {
                Label(t, systemImage: "play.rectangle.fill").font(NF.label(12, .semibold)).foregroundStyle(Neon.textDim).lineLimit(2)
            }
        }
        .onAppear {
            try? AVAudioSession.sharedInstance().setCategory(.playback)
            try? AVAudioSession.sharedInstance().setActive(true)
            if player == nil {
                let p = AVPlayer(url: video.url)
                player = p
                if autoplay { p.play() }
            }
        }
        .onDisappear {
            player?.pause()
            try? AVAudioSession.sharedInstance().setCategory(.ambient, options: [.mixWithOthers])
        }
    }
}

struct ArticleWebView: UIViewRepresentable {
    let url: URL

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []
        let web = WKWebView(frame: .zero, configuration: config)
        web.isOpaque = false
        web.backgroundColor = .black
        web.scrollView.backgroundColor = .black
        web.allowsBackForwardNavigationGestures = true
        web.load(URLRequest(url: url))
        return web
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}
}
