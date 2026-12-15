import AVFoundation
import AVKit
import CoreGraphics
import CoreMedia
import Foundation
import Observation
import UIKit

@MainActor
@Observable
final class PiPLyricsController: NSObject, AVPictureInPictureControllerDelegate {
    static let shared = PiPLyricsController()

    var isActive = false
    private let displayLayer = AVSampleBufferDisplayLayer()
    private var pipController: AVPictureInPictureController?

    private override init() {
        super.init()
        displayLayer.videoGravity = .resizeAspect
    }

    func toggle() {
        if isActive {
            pipController?.stopPictureInPicture()
            isActive = false
            AppPreferences.shared.pipLyricsEnabled = false
        } else {
            start()
        }
    }

    func start() {
        guard AVPictureInPictureController.isPictureInPictureSupported() else {
            RuntimeLog.shared.info("当前设备或模拟器环境不支持系统 PiP")
            return
        }
        let source = AVPictureInPictureController.ContentSource(
            sampleBufferDisplayLayer: displayLayer,
            playbackDelegate: DummyPiPPlaybackDelegate.shared
        )
        let ctrl = AVPictureInPictureController(contentSource: source)
        ctrl.delegate = self
        pipController = ctrl
        renderLyricFrame(main: AudioPlaybackCoordinator.shared.currentTrack.title, sub: "NLmusic PiP 悬浮歌词")
        ctrl.startPictureInPicture()
        isActive = true
        AppPreferences.shared.pipLyricsEnabled = true
    }

    func renderLyricFrame(main: String, sub: String) {
        guard isActive else { return }
        let size = CGSize(width: 640, height: 180)
        let renderer = UIGraphicsImageRenderer(size: size)
        let image = renderer.image { ctx in
            UIColor(red: 0.08, green: 0.08, blue: 0.11, alpha: 1.0).setFill()
            ctx.fill(CGRect(origin: .zero, size: size))

            let mainAttr: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 34, weight: .bold),
                .foregroundColor: UIColor.white
            ]
            let subAttr: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 22, weight: .medium),
                .foregroundColor: UIColor(white: 1.0, alpha: 0.65)
            ]
            (main as NSString).draw(in: CGRect(x: 28, y: 36, width: size.width - 56, height: 54), withAttributes: mainAttr)
            (sub as NSString).draw(in: CGRect(x: 28, y: 102, width: size.width - 56, height: 40), withAttributes: subAttr)
        }
        guard let cgImage = image.cgImage, let sampleBuffer = makeSampleBuffer(from: cgImage) else { return }
        displayLayer.sampleBufferRenderer.enqueue(sampleBuffer)
    }

    private func makeSampleBuffer(from cgImage: CGImage) -> CMSampleBuffer? {
        var pixelBuffer: CVPixelBuffer?
        let attrs = [kCVPixelBufferCGImageCompatibilityKey: true, kCVPixelBufferCGBitmapContextCompatibilityKey: true] as CFDictionary
        let status = CVPixelBufferCreate(kCFAllocatorDefault, cgImage.width, cgImage.height, kCVPixelFormatType_32BGRA, attrs, &pixelBuffer)
        guard status == kCVReturnSuccess, let pb = pixelBuffer else { return nil }
        CVPixelBufferLockBaseAddress(pb, [])
        if let ctx = CGContext(
            data: CVPixelBufferGetBaseAddress(pb),
            width: cgImage.width,
            height: cgImage.height,
            bitsPerComponent: 8,
            bytesPerRow: CVPixelBufferGetBytesPerRow(pb),
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue
        ) {
            ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: cgImage.width, height: cgImage.height))
        }
        CVPixelBufferUnlockBaseAddress(pb, [])

        var formatDesc: CMVideoFormatDescription?
        CMVideoFormatDescriptionCreateForImageBuffer(allocator: kCFAllocatorDefault, imageBuffer: pb, formatDescriptionOut: &formatDesc)
        guard let formatDesc else { return nil }
        var timing = CMSampleTimingInfo(duration: .invalid, presentationTimeStamp: CMClockGetTime(CMClockGetHostTimeClock()), decodeTimeStamp: .invalid)
        var sample: CMSampleBuffer?
        CMSampleBufferCreateReadyWithImageBuffer(allocator: kCFAllocatorDefault, imageBuffer: pb, formatDescription: formatDesc, sampleTiming: &timing, sampleBufferOut: &sample)
        return sample
    }
}

private final class DummyPiPPlaybackDelegate: NSObject, AVPictureInPictureSampleBufferPlaybackDelegate, @unchecked Sendable {
    static let shared = DummyPiPPlaybackDelegate()
    func pictureInPictureController(_ pictureInPictureController: AVPictureInPictureController, setPlaying playing: Bool) {
        Task { @MainActor in playing ? AudioPlaybackCoordinator.shared.play() : AudioPlaybackCoordinator.shared.pause() }
    }
    func pictureInPictureControllerTimeRangeForPlayback(_ pictureInPictureController: AVPictureInPictureController) -> CMTimeRange {
        CMTimeRange(start: .zero, duration: .positiveInfinity)
    }
    func pictureInPictureControllerIsPlaybackPaused(_ pictureInPictureController: AVPictureInPictureController) -> Bool {
        false
    }
    func pictureInPictureController(_ pictureInPictureController: AVPictureInPictureController, didTransitionToRenderSize newRenderSize: CMVideoDimensions) {}
    func pictureInPictureController(_ pictureInPictureController: AVPictureInPictureController, skipByInterval skipInterval: CMTime, completion completionHandler: @escaping () -> Void) {
        completionHandler()
    }
}
