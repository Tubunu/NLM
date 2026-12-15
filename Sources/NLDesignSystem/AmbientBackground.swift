import SwiftUI

struct AmbientMeshBackground: View {
    let paletteHex: [String]
    let showRings: Bool
    let energy: Double
    var backgroundStyle: PlayerBackgroundStyle = .coverFluid

    @Environment(\.colorScheme) private var scheme
    @Environment(AppPreferences.self) private var prefs

    var body: some View {
        let c1 = Color(hex: paletteHex.first ?? "#1E3A5F")
        let c2 = Color(hex: paletteHex.dropFirst().first ?? "#4B3B6B")
        let c3 = Color(hex: paletteHex.last ?? "#8ECAE6")
        let animated = prefs.decorativeAnimationsEnabled

        ZStack {
            (scheme == .dark ? Color.black : Color(red: 0.96, green: 0.96, blue: 0.97))
                .ignoresSafeArea()

            if backgroundStyle != .solid {
                GeometryReader { geo in
                    let isAurora = (backgroundStyle == .aurora)
                    let isWave = (backgroundStyle == .wave)
                    let blurAmt: CGFloat = backgroundStyle == .blur ? 88 : (isAurora ? 56 : 68)

                    ZStack {
                        Circle()
                            .fill(c1.opacity(scheme == .dark ? (isAurora ? 0.65 : 0.55) : 0.25))
                            .frame(width: geo.size.width * 0.9, height: geo.size.width * 0.9)
                            .offset(
                                x: -geo.size.width * (isWave && animated ? (0.22 - energy * 0.08) : 0.22),
                                y: -geo.size.height * 0.25
                            )

                        Circle()
                            .fill((isAurora ? Color.cyan : c2).opacity(scheme == .dark ? 0.50 : 0.22))
                            .frame(width: geo.size.width * 0.85, height: geo.size.width * 0.85)
                            .offset(
                                x: geo.size.width * (isWave && animated ? (0.28 - energy * 0.08) : 0.28),
                                y: geo.size.height * 0.16
                            )

                        Circle()
                            .fill((isAurora ? Color.purple : c3).opacity(scheme == .dark ? 0.38 : 0.18))
                            .frame(width: geo.size.width * 0.75, height: geo.size.width * 0.75)
                            .offset(x: 0, y: geo.size.height * 0.35)
                    }
                    .blur(radius: blurAmt)
                    .drawingGroup()
                    .ignoresSafeArea()
                }
            }

            if (showRings || backgroundStyle == .rings) && animated {
                TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { tl in
                    let phase = tl.date.timeIntervalSinceReferenceDate
                    ZStack {
                        ForEach(0..<3, id: \.self) { idx in
                            let progress = (phase * 0.32 + Double(idx) / 3.0).truncatingRemainder(dividingBy: 1.0)
                            Circle()
                                .strokeBorder(Color.white.opacity((1.0 - progress) * (0.22 + energy * 0.25)), lineWidth: 1.2 + energy * 1.5)
                                .frame(width: 110 + progress * 340, height: 110 + progress * 340)
                        }
                    }
                    .allowsHitTesting(false)
                }
            }
        }
        .allowsHitTesting(false)
        .animation(animated ? .easeInOut(duration: 0.9) : nil, value: paletteHex)
    }
}
