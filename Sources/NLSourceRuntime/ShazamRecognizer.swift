import AVFoundation
import Foundation
import Observation
@preconcurrency import ShazamKit

@MainActor
@Observable
final class ShazamRecognizer: NSObject, SHSessionDelegate {
    var isListening = false
    var statusText = "轻触开始识别环境音乐"
    var matchedTitle: String?
    var matchedArtist: String?
    var matchedArtworkURL: URL?

    private var session: SHSession?
    private var captureEngine: AVAudioEngine?

    func startRecognition() {
        guard !isListening else {
            stopRecognition()
            return
        }
        statusText = "正在采集环境音频指纹（至少 3 秒）…"
        matchedTitle = nil
        matchedArtist = nil
        matchedArtworkURL = nil

        do {
            let audioSession = AVAudioSession.sharedInstance()
            try audioSession.setCategory(.playAndRecord, mode: .measurement, options: [.defaultToSpeaker, .allowBluetoothA2DP])
            try audioSession.setActive(true)

            let shSession = SHSession()
            shSession.delegate = self
            self.session = shSession

            let engine = AVAudioEngine()
            let inputNode = engine.inputNode
            let format = inputNode.outputFormat(forBus: 0)
            inputNode.installTap(onBus: 0, bufferSize: 2048, format: format) { [weak shSession] buffer, time in
                shSession?.matchStreamingBuffer(buffer, at: time)
            }
            try engine.start()
            self.captureEngine = engine
            self.isListening = true
            RuntimeLog.shared.info("ShazamKit 录音识曲已启动")
        } catch {
            statusText = "无法开启麦克风：\(error.localizedDescription)"
            isListening = false
        }
    }

    func recognizeAudioFile(url: URL) async {
        stopRecognition()
        matchedTitle = nil
        matchedArtist = nil
        matchedArtworkURL = nil
        statusText = "正在提取本地音频指纹..."

        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }

        do {
            let file = try AVAudioFile(forReading: url)
            let generator = SHSignatureGenerator()
            let format = file.processingFormat
            let frameCap: AVAudioFrameCount = 4096
            guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frameCap) else {
                statusText = "无法创建音频缓冲区"
                return
            }

            let maxFrames = AVAudioFramePosition(format.sampleRate * 12)
            while file.framePosition < min(file.length, maxFrames) {
                try file.read(into: buffer)
                if buffer.frameLength == 0 { break }
                try generator.append(buffer, at: nil)
            }
            let signature = generator.signature()
            let shSession = SHSession()
            shSession.delegate = self
            self.session = shSession
            isListening = true
            statusText = "正在匹配声学指纹..."
            shSession.match(signature)
            RuntimeLog.shared.info("ShazamKit 本地音频文件识曲已提交: \(url.lastPathComponent)")
        } catch {
            statusText = "音频文件识别失败：\(error.localizedDescription)"
            isListening = false
        }
    }

    func stopRecognition() {
        captureEngine?.inputNode.removeTap(onBus: 0)
        captureEngine?.stop()
        captureEngine = nil
        session = nil
        isListening = false
        if matchedTitle == nil && !statusText.contains("失败") {
            statusText = "已停止识曲"
        }
    }

    nonisolated func session(_ session: SHSession, didFind match: SHMatch) {
        let first = match.mediaItems.first
        let title = first?.title
        let artist = first?.artist
        let artURL = first?.artworkURL
        Task { @MainActor in
            self.matchedTitle = title ?? "未知曲目"
            self.matchedArtist = artist ?? "未知歌手"
            self.matchedArtworkURL = artURL
            self.statusText = "识别成功"
            self.stopRecognition()
        }
    }

    nonisolated func session(_ session: SHSession, didNotFindMatchFor signature: SHSignature, error: (any Error)?) {
        let msg = error?.localizedDescription ?? "未匹配到曲目，请靠近音源或换一段重试"
        Task { @MainActor in
            self.statusText = msg
            self.stopRecognition()
        }
    }
}
