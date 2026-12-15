import SwiftUI

struct EqualizerSheetView: View {
    @Environment(AudioPlaybackCoordinator.self) private var audio
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    // Live 24-band FFT spectrum
                    HStack(alignment: .bottom, spacing: 5) {
                        ForEach(Array(audio.spectrumBands.enumerated()), id: \.offset) { _, val in
                            RoundedRectangle(cornerRadius: 3)
                                .fill(Color.accentColor)
                                .frame(maxWidth: .infinity)
                                .frame(height: max(4, val * 54))
                                .animation(.linear(duration: 0.1), value: val)
                        }
                    }
                    .frame(height: 60)
                    .padding(12)
                    .background(.secondary.opacity(0.12), in: RoundedRectangle(cornerRadius: 16))

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(EQPresets.presets, id: \.name) { preset in
                                Button(preset.name) {
                                    audio.applyEQPreset(name: preset.name, gains: preset.gains)
                                }
                                .buttonStyle(.bordered)
                                .tint(audio.eqPresetName == preset.name ? .accentColor : .secondary)
                            }
                        }
                    }

                    // 10-Band EQ Sliders
                    VStack(spacing: 10) {
                        ForEach(0..<10, id: \.self) { idx in
                            HStack(spacing: 12) {
                                Text(EQPresets.labels[idx])
                                    .font(.system(size: 12, weight: .semibold, design: .monospaced))
                                    .frame(width: 36, alignment: .leading)
                                Slider(
                                    value: Binding(
                                        get: { Double(audio.eqGains[idx]) },
                                        set: { audio.applyEQBand(idx, gainDB: Float($0)) }
                                    ),
                                    in: -12...12,
                                    step: 0.5
                                )
                                Text(String(format: "%+.0f dB", audio.eqGains[idx]))
                                    .font(.system(size: 11, design: .monospaced))
                                    .frame(width: 48, alignment: .trailing)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                    .padding(14)
                    .nlLiquidGlass(in: RoundedRectangle(cornerRadius: 20, style: .continuous))

                    NLInsetGroup {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("卷积混响 / 空间混响：\(Int(audio.reverbWetDry))%")
                                .font(.subheadline.weight(.medium))
                            Slider(
                                value: Binding(
                                    get: { Double(audio.reverbWetDry) },
                                    set: { audio.setReverb(Float($0)) }
                                ),
                                in: 0...100
                            )
                        }
                        .padding(14)
                    }

                    if audio.isRemoteStreaming {
                        Text("提示：当前为云端直链流媒体播放，由系统 AVPlayer 硬件解码直出；本地扫描或离线下载无损文件可即时生效 10 段 EQ 与空间混响。")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .padding()
            }
            .navigationTitle("AudioUnit · DSP 音效台")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("重置") { audio.applyEQPreset(name: "原声", gains: EQPresets.presets[0].gains) }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }
                }
            }
            .onAppear { audio.beginVisualizerObservation() }
            .onDisappear { audio.endVisualizerObservation() }
        }
    }
}
