import Darwin
import Observation
import QuartzCore
import SwiftUI

@MainActor
@Observable
final class FPSMonitor: NSObject {
    var currentFPS: Double = 120.0
    var memoryMiB: Double = 46.0
    private var link: CADisplayLink?
    private var lastTimestamp: CFTimeInterval = 0
    private var frameCount: Int = 0

    override init() {
        super.init()
    }

    func start() {
        guard link == nil else { return }
        let displayLink = CADisplayLink(target: self, selector: #selector(step(_:)))
        displayLink.add(to: .main, forMode: .common)
        link = displayLink
    }

    func stop() {
        link?.invalidate()
        link = nil
    }

    @objc private func step(_ displayLink: CADisplayLink) {
        if lastTimestamp == 0 {
            lastTimestamp = displayLink.timestamp
            return
        }
        frameCount += 1
        let elapsed = displayLink.timestamp - lastTimestamp
        if elapsed >= 0.5 {
            currentFPS = Double(frameCount) / elapsed
            memoryMiB = Self.residentMemoryMiB()
            frameCount = 0
            lastTimestamp = displayLink.timestamp
        }
    }

    private static func residentMemoryMiB() -> Double {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size) / 4
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return 0 }
        return Double(info.phys_footprint) / (1024 * 1024)
    }
}

struct FPSDebugOverlay: View {
    @State private var monitor = FPSMonitor()
    @State private var dragOffset: CGSize = .zero

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("NLmusic · iOS Metal")
                .font(.system(size: 10, weight: .bold, design: .monospaced))
            Text(String(format: "%.1f fps · %.1f MiB", monitor.currentFPS, monitor.memoryMiB))
                .font(.system(size: 10, weight: .medium, design: .monospaced))
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(.black.opacity(0.76), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(.white.opacity(0.22), lineWidth: 0.5))
        .offset(dragOffset)
        .gesture(
            DragGesture()
                .onChanged { dragOffset = $0.translation }
        )
        .onAppear { monitor.start() }
        .onDisappear { monitor.stop() }
    }
}
