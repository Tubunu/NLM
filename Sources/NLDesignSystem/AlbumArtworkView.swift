import CoreImage
import SwiftUI
import UIKit

struct AlbumArtworkView: View {
    let track: Track?
    let cornerRadius: CGFloat

    init(track: Track?, cornerRadius: CGFloat = 14) {
        self.track = track
        self.cornerRadius = cornerRadius
    }

    var body: some View {
        Group {
            if let raw = track?.coverURL, let url = URL(string: raw), !raw.isEmpty {
                AsyncImage(url: url) { phase in
                    switch phase {
                    case .success(let image):
                        image.resizable().scaledToFill()
                    default:
                        EditorialCoverPlaceholder(track: track)
                    }
                }
            } else {
                EditorialCoverPlaceholder(track: track)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .strokeBorder(Color.white.opacity(0.18), lineWidth: 0.5)
        )
    }
}

struct EditorialCoverPlaceholder: View {
    let track: Track?

    private var colors: [Color] {
        let hexes = track?.paletteHex ?? ["#162447", "#3F2E56", "#8ECAE6"]
        return hexes.map { Color(hex: $0) }
    }

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .bottomLeading) {
                LinearGradient(
                    colors: [colors.first ?? .indigo, colors.dropFirst().first ?? .purple],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )

                Circle()
                    .fill((colors.last ?? .cyan).opacity(0.62))
                    .frame(width: geo.size.width * 0.54, height: geo.size.width * 0.54)
                    .offset(x: geo.size.width * 0.28, y: -geo.size.height * 0.22)
                    .blur(radius: 1)

                Circle()
                    .fill((colors.first ?? .indigo).opacity(0.88))
                    .frame(width: geo.size.width * 0.48, height: geo.size.width * 0.48)
                    .offset(x: geo.size.width * 0.40, y: -geo.size.height * 0.27)

                VStack(alignment: .leading, spacing: 2) {
                    Text((track?.platform ?? "NLMUSIC").uppercased())
                        .font(.system(size: max(8, geo.size.width * 0.055), weight: .bold))
                        .tracking(1.6)
                        .foregroundStyle(.white.opacity(0.68))
                    Text(track?.title ?? "NLmusic")
                        .font(.system(size: max(10, geo.size.width * 0.08), weight: .semibold))
                        .foregroundStyle(.white.opacity(0.88))
                        .lineLimit(1)
                }
                .padding(max(8, geo.size.width * 0.08))
            }
        }
    }
}

extension Color {
    init(hex: String) {
        let cleaned = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&int)
        let r = Double((int >> 16) & 0xFF) / 255.0
        let g = Double((int >> 8) & 0xFF) / 255.0
        let b = Double(int & 0xFF) / 255.0
        self.init(red: r, green: g, blue: b)
    }

    static func dominantColor(from image: UIImage) -> Color? {
        guard let inputImage = CIImage(image: image) else { return nil }
        let extentVector = CIVector(x: inputImage.extent.origin.x, y: inputImage.extent.origin.y, z: inputImage.extent.size.width, w: inputImage.extent.size.height)
        guard let filter = CIFilter(name: "CIAreaAverage", parameters: [kCIInputImageKey: inputImage, kCIInputExtentKey: extentVector]),
              let outputImage = filter.outputImage else { return nil }
        var bitmap = [UInt8](repeating: 0, count: 4)
        let context = CIContext(options: [.workingColorSpace: NSNull()])
        context.render(outputImage, toBitmap: &bitmap, rowBytes: 4, bounds: CGRect(x: 0, y: 0, width: 1, height: 1), format: .RGBA8, colorSpace: nil)
        return Color(red: Double(bitmap[0]) / 255, green: Double(bitmap[1]) / 255, blue: Double(bitmap[2]) / 255)
    }
}
