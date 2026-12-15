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

    func stopRecognition() {
        captureEngine?.inputNode.removeTap(onBus: 0)
        captureEngine?.stop()
        captureEngine = nil
        session = nil
        isListening = false
        if matchedTitle == nil {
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
        let msg = error?.localizedDescription ?? "未匹配到曲目，请靠近音源重试"
        Task { @MainActor in
            self.statusText = msg
            self.stopRecognition()
        }
    }
}
