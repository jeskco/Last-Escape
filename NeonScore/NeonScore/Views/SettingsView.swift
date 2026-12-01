import SwiftUI

struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @AppStorage("bgVideo") private var bgVideo = true
    @AppStorage("sfx") private var sfx = true
    @AppStorage("haptics") private var haptics = true
    @AppStorage("showOdds") private var showOdds = true

    var body: some View {
        NavigationStack {
            ZStack {
                NeonBackground()
                ScrollView {
                    VStack(spacing: 16) {
                        VStack(spacing: 0) {
                            toggle("Animated background", "play.rectangle.fill", $bgVideo)
                            divider
                            toggle("Sound effects", "speaker.wave.2.fill", $sfx)
                            divider
                            toggle("Haptics", "hand.tap.fill", $haptics)
                            divider
                            toggle("Show odds & TV on rows", "chart.line.uptrend.xyaxis", $showOdds)
                        }
                        .neonCard(padding: 6)

                        VStack(alignment: .leading, spacing: 12) {
                            SectionTitle(text: "Sound check")
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 8) {
                                    ForEach([SfxName.horn, .score, .whistle, .start, .buzzer, .crowd], id: \.rawValue) { n in
                                        Button { Sfx.play(n) } label: {
                                            Label(n.rawValue.capitalized, systemImage: "play.fill")
                                                .font(NF.label(13, .heavy))
                                                .padding(.horizontal, 12).padding(.vertical, 8)
                                                .background(Neon.cyan.opacity(0.16), in: Capsule())
                                                .foregroundStyle(Neon.cyan)
                                        }
                                        .buttonStyle(PressStyle())
                                    }
                                }
                            }
                        }
                        .neonCard()

                        VStack(alignment: .leading, spacing: 10) {
                            SectionTitle(text: "Content pack")
                            aboutRow("Offline team logos", "\(LocalLogo.bundledCount / 2) teams")
                            aboutRow("Typefaces", "Barlow · Condensed · Semi Condensed")
                            aboutRow("Backdrops", "6 sport scenes + ambient video")
                            aboutRow("Version", Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "2.0")
                        }
                        .neonCard()
                    }
                    .padding(16)
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }.font(NF.label(16, .heavy))
                }
            }
        }
        .preferredColorScheme(.dark)
    }

    private var divider: some View { Divider().overlay(Color.white.opacity(0.08)).padding(.leading, 52) }

    private func toggle(_ title: String, _ icon: String, _ binding: Binding<Bool>) -> some View {
        Toggle(isOn: binding) {
            HStack(spacing: 14) {
                Image(systemName: icon).foregroundStyle(Neon.cyan).frame(width: 24)
                Text(title).font(NF.body(16, .semibold))
            }
        }
        .tint(Neon.magenta)
        .padding(.horizontal, 12).padding(.vertical, 10)
    }

    private func aboutRow(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title).font(NF.body(14, .medium)).foregroundStyle(Neon.textDim)
            Spacer()
            Text(value).font(NF.label(14, .bold)).multilineTextAlignment(.trailing).lineLimit(2)
        }
    }
}
