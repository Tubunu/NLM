import SwiftUI

struct AmbientMeshBackground: View {
    let paletteHex: [String]
    let showRings: Bool
    let energy: Double

    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let c1 = Color(hex: paletteHex.first ?? "#1E3A5F")
        let c2 = Color(hex: paletteHex.dropFirst().first ?? "#4B3B6B")
        let c3 = Color(hex: paletteHex.last ?? "#8ECAE6")

        ZStack {
            (scheme == .dark ? Color.black : Color(red: 0.96, green: 0.96, blue: 0.97))
                .ignoresSafeArea()

            GeometryReader { geo in
                ZStack {
                    Circle()
                        .fill(c1.opacity(scheme == .dark ? 0.55 : 0.25))
                        .frame(width: geo.size.width * 0.9, height: geo.size.width * 0.9)
                        .offset(x: -geo.size.width * 0.22, y: -geo.size.height * 0.25)

                    Circle()
                        .fill(c2.opacity(scheme == .dark ? 0.50 : 0.22))
                        .frame(width: geo.size.width * 0.85, height: geo.size.width * 0.85)
                        .offset(x: geo.size.width * 0.28, y: geo.size.height * 0.16)

                    Circle()
                        .fill(c3.opacity(scheme == .dark ? 0.35 : 0.18))
                        .frame(width: geo.size.width * 0.75, height: geo.size.width * 0.75)
                        .offset(x: 0, y: geo.size.height * 0.35)
                }
                .blur(radius: 68)
                .ignoresSafeArea()
            }

            if showRings {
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
        .animation(.easeInOut(duration: 0.9), value: paletteHex)
    }
}
