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
                    let isBlur = (backgroundStyle == .blur)
                    let maxDim = max(geo.size.width, geo.size.height)
                    let shift = (isWave && animated) ? energy * 0.08 : 0.0
                    let radiusPrimary = maxDim * (isBlur ? 0.85 : 0.72)

                    ZStack {
                        RadialGradient(
                            colors: [
                                c1.opacity(scheme == .dark ? (isAurora ? 0.58 : 0.48) : 0.24),
                                .clear
                            ],
                            center: UnitPoint(x: 0.16 + shift, y: 0.14),
                            startRadius: 0,
                            endRadius: radiusPrimary
                        )

                        RadialGradient(
                            colors: [
                                (isAurora ? Color.cyan : c2).opacity(scheme == .dark ? 0.44 : 0.18),
                                .clear
                            ],
                            center: UnitPoint(x: 0.86 - shift, y: 0.46),
                            startRadius: 0,
                            endRadius: maxDim * 0.68
                        )

                        RadialGradient(
                            colors: [
                                (isAurora ? Color.purple : c3).opacity(scheme == .dark ? 0.34 : 0.16),
                                .clear
                            ],
                            center: UnitPoint(x: 0.44, y: 0.86),
                            startRadius: 0,
                            endRadius: maxDim * 0.64
                        )
                    }
                    .frame(width: geo.size.width, height: geo.size.height)
                }
                .ignoresSafeArea()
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
