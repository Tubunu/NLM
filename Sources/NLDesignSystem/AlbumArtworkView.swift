import CoreImage
import SwiftUI
import UIKit

@MainActor
private final class CoverImageCache {
    static let shared = CoverImageCache()
    private let cache = NSCache<NSString, UIImage>()

    private init() {
        cache.countLimit = 180
        cache.totalCostLimit = 48 * 1024 * 1024
    }

    func image(forKey key: String) -> UIImage? {
        cache.object(forKey: key as NSString)
    }

    func setImage(_ img: UIImage, forKey key: String) {
        let bytes = Int(img.size.width * img.size.height * 4)
        cache.setObject(img, forKey: key as NSString, cost: max(1, bytes))
    }
}

struct AlbumArtworkView: View {
    let track: Track?
    let cornerRadius: CGFloat

    @State private var loadedImage: UIImage?
    @State private var loadedURLString: String?

    init(track: Track?, cornerRadius: CGFloat = 14) {
        self.track = track
        self.cornerRadius = cornerRadius
    }

    var body: some View {
        let rawURL = track?.coverURL?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let cached = !rawURL.isEmpty ? (loadedURLString == rawURL ? loadedImage : CoverImageCache.shared.image(forKey: rawURL)) : nil

        Group {
            if let cached {
                Image(uiImage: cached)
                    .resizable()
                    .scaledToFill()
            } else {
                EditorialCoverPlaceholder(track: track)
            }
        }
        .task(id: rawURL) {
            guard !rawURL.isEmpty, let url = URL(string: rawURL) else {
                loadedImage = nil
                loadedURLString = nil
                return
            }
            if let mem = CoverImageCache.shared.image(forKey: rawURL) {
                loadedImage = mem
                loadedURLString = rawURL
                return
            }
            let decoded: UIImage? = await Task.detached(priority: .utility) {
                guard let (data, _) = try? await URLSession.shared.data(from: url),
                      let rawImg = UIImage(data: data) else { return nil }
                return await rawImg.byPreparingThumbnail(ofSize: CGSize(width: 320, height: 320)) ?? rawImg
            }.value
            if !Task.isCancelled, let decoded {
                CoverImageCache.shared.setImage(decoded, forKey: rawURL)
                loadedImage = decoded
                loadedURLString = rawURL
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .strokeBorder(Color.white.opacity(0.18), lineWidth: 0.5)
                .allowsHitTesting(false)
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
