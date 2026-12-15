import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct NLDocumentFilePicker: UIViewControllerRepresentable {
    let contentTypes: [UTType]
    var allowsMultipleSelection: Bool = false
    let onPick: ([URL]) -> Void
    var onCancel: (() -> Void)? = nil

    func makeCoordinator() -> Coordinator {
        Coordinator(onPick: onPick, onCancel: onCancel)
    }

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: contentTypes, asCopy: true)
        picker.allowsMultipleSelection = allowsMultipleSelection
        picker.shouldShowFileExtensions = true
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: UIDocumentPickerViewController, context: Context) {}

    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        let onPick: ([URL]) -> Void
        let onCancel: (() -> Void)?

        init(onPick: @escaping ([URL]) -> Void, onCancel: (() -> Void)?) {
            self.onPick = onPick
            self.onCancel = onCancel
        }

        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            onPick(urls)
        }

        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
            onCancel?()
        }
    }
}

enum NLThemePalette {
    static func accentColor(for preset: AccentPreset, dynamicCoverColor: Color?) -> Color {
        switch preset {
        case .appleRed: return Color(red: 0.98, green: 0.18, blue: 0.28)
        case .amber: return Color(red: 0.90, green: 0.66, blue: 0.24)
        case .lilac: return Color(red: 0.61, green: 0.54, blue: 0.98)
        case .sky: return Color(red: 0.22, green: 0.74, blue: 0.97)
        case .emerald: return Color(red: 0.20, green: 0.83, blue: 0.60)
        case .coverDynamic: return dynamicCoverColor ?? Color(red: 0.98, green: 0.18, blue: 0.28)
        }
    }

    static func colorScheme(for mode: ThemeMode) -> ColorScheme? {
        switch mode {
        case .system: return nil
        case .dark: return .dark
        case .light: return .light
        }
    }
}

struct NLLiquidGlassModifier<S: InsettableShape>: ViewModifier {
    let shape: S
    let interactive: Bool
    @Environment(\.colorScheme) private var colorScheme

    func body(content: Content) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            content
                .glassEffect(interactive ? .regular.interactive() : .regular, in: shape)
                .overlay {
                    shape.strokeBorder(
                        LinearGradient(
                            colors: [
                                Color.white.opacity(colorScheme == .dark ? 0.42 : 0.85),
                                Color.cyan.opacity(colorScheme == .dark ? 0.14 : 0.10),
                                Color.white.opacity(0.08)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 0.6
                    )
                    .allowsHitTesting(false)
                }
        } else {
            fallbackGlass(content: content)
        }
        #else
        fallbackGlass(content: content)
        #endif
    }

    private func fallbackGlass(content: Content) -> some View {
        let blurFactor = max(0.5, min(1.5, AppPreferences.shared.glassBlurRadius / 32.0))
        return content
            .background(.ultraThinMaterial, in: shape)
            .overlay {
                shape.strokeBorder(
                    LinearGradient(
                        colors: [
                            Color.white.opacity(colorScheme == .dark ? 0.34 : 0.85),
                            Color.blue.opacity(0.10),
                            Color.white.opacity(0.06)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 0.6
                )
                .allowsHitTesting(false)
            }
            .shadow(color: .black.opacity(colorScheme == .dark ? 0.42 * blurFactor : 0.10 * blurFactor), radius: 18 * blurFactor, x: 0, y: 10)
    }
}

extension View {
    func nlLiquidGlass<S: InsettableShape>(in shape: S = RoundedRectangle(cornerRadius: 22, style: .continuous), interactive: Bool = false) -> some View {
        modifier(NLLiquidGlassModifier(shape: shape, interactive: interactive))
    }

    @ViewBuilder
    func nlGlassContainer(spacing: CGFloat = 10) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            GlassEffectContainer(spacing: spacing) { self }
        } else {
            self
        }
        #else
        self
        #endif
    }
}

struct NLInsetGroup<Content: View>: View {
    @ViewBuilder let content: () -> Content
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        VStack(spacing: 0) {
            content()
        }
        .background(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .fill(scheme == .dark ? Color(white: 0.12).opacity(0.84) : Color.white.opacity(0.86))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .strokeBorder(Color.white.opacity(scheme == .dark ? 0.12 : 0.65), lineWidth: 0.5)
                .allowsHitTesting(false)
        )
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
    }
}

struct NLSFBadge: View {
    let systemName: String
    let color: Color

    var body: some View {
        Image(systemName: systemName)
            .font(.system(size: 13.5, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: 28, height: 28)
            .background(color, in: RoundedRectangle(cornerRadius: 7.5, style: .continuous))
    }
}
