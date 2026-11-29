import AppKit
import SwiftUI
import TalklessCore

/// Panel flotante estilo pill (cápsula) de vidrio esmerilado con icono de la app activa,
/// 30 barras reactivas a la voz y sombreado neutro limpio (sin aura roja).
@MainActor
final class FloatingHUDController {
    private var panel: NSPanel?
    private let controller: AppController

    init(controller: AppController) {
        self.controller = controller
    }

    func show() {
        if panel == nil {
            createPanel()
        }
        positionPanelBottomCenter()
        panel?.orderFrontRegardless()
    }

    func hide(after delay: TimeInterval = 0) {
        if delay <= 0 {
            panel?.orderOut(nil)
            return
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            guard let self, self.controller.state != .recording else { return }
            self.panel?.orderOut(nil)
        }
    }

    private func createPanel() {
        let size = NSSize(width: 248, height: 68)
        let panel = NSPanel(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.nonactivatingPanel, .borderless],
            backing: .buffered,
            defer: false
        )
        panel.isFloatingPanel = true
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = false
        panel.hidesOnDeactivate = false

        let hostingView = NSHostingView(rootView: FloatingHUDView(controller: controller))
        hostingView.frame = NSRect(origin: .zero, size: size)
        panel.contentView = hostingView
        self.panel = panel
    }

    private func positionPanelBottomCenter() {
        guard let panel, let screen = NSScreen.main ?? NSScreen.screens.first else { return }
        let visible = screen.visibleFrame
        let x = visible.midX - (panel.frame.width / 2)
        let y = visible.minY + 30
        panel.setFrameOrigin(NSPoint(x: x, y: y))
    }
}

/// Vidrio esmerilado nativo en forma de cápsula adaptado a Claro/Oscuro.
private struct HUDPillGlassBackground: NSViewRepresentable {
    let theme: AppTheme
    let cornerRadius: CGFloat

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .popover
        view.blendingMode = .behindWindow
        view.state = .active
        view.wantsLayer = true
        view.layer?.cornerRadius = cornerRadius
        view.layer?.masksToBounds = true
        applyTheme(to: view)
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        nsView.layer?.cornerRadius = cornerRadius
        applyTheme(to: nsView)
    }

    private func applyTheme(to view: NSVisualEffectView) {
        switch theme {
        case .system: view.appearance = nil
        case .dark: view.appearance = NSAppearance(named: .darkAqua)
        case .light: view.appearance = NSAppearance(named: .aqua)
        }
    }
}

struct FloatingHUDView: View {
    @Environment(\.colorScheme) private var systemColorScheme
    @ObservedObject var controller: AppController

    private var preferredScheme: ColorScheme? {
        switch controller.settings.theme {
        case .system: return nil
        case .dark: return .dark
        case .light: return .light
        }
    }

    private var isDark: Bool {
        switch controller.settings.theme {
        case .dark: return true
        case .light: return false
        case .system: return systemColorScheme == .dark
        }
    }

    private var primaryColor: Color { isDark ? .white : Color(white: 0.14) }
    private var secondaryColor: Color { isDark ? .white.opacity(0.58) : Color(white: 0.44) }
    private var barColor: Color { isDark ? .white.opacity(0.92) : Color(white: 0.22) }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { timeline in
            let t = timeline.date.timeIntervalSinceReferenceDate

            HStack(spacing: 10) {
                // Icono real de la app donde estás escribiendo
                if let icon = controller.targetAppIcon {
                    Image(nsImage: icon)
                        .resizable()
                        .frame(width: 18, height: 18)
                        .clipShape(RoundedRectangle(cornerRadius: 4.5))
                } else {
                    Image(systemName: "waveform")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(primaryColor)
                }

                // 22 barras verticales compactas desplazándose en vivo con tu voz
                Group {
                    switch controller.state {
                    case .recording:
                        let samples = Array(controller.waveformSamples.suffix(22))
                        HStack(alignment: .center, spacing: 2.8) {
                            ForEach(Array(samples.enumerated()), id: \.offset) { _, sample in
                                let normalized = CGFloat(min(max(sample, 0), 1))
                                let height = max(3.0, min(14.0, 3.0 + normalized * 12.5))
                                Capsule()
                                    .fill(barColor)
                                    .frame(width: 2.8, height: height)
                                    .animation(.easeOut(duration: 0.08), value: height)
                            }
                        }
                    case .transcribing, .postProcessing:
                        HStack(alignment: .center, spacing: 2.8) {
                            ForEach(0..<22, id: \.self) { idx in
                                let wave = 0.5 + 0.5 * sin(t * 7.0 - Double(idx) * 0.4)
                                Capsule()
                                    .fill(barColor.opacity(0.45 + wave * 0.5))
                                    .frame(width: 2.8, height: 3.0 + CGFloat(wave) * 6.0)
                            }
                        }
                    case .error(let msg):
                        HStack(spacing: 5) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .foregroundStyle(.orange)
                                .font(.system(size: 11))
                            Text(msg)
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(primaryColor)
                                .lineLimit(1)
                        }
                    case .idle:
                        Image(systemName: "checkmark")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(primaryColor)
                    }
                }
                .frame(maxWidth: .infinity, minHeight: 16, maxHeight: 16, alignment: .center)
            }
            .padding(.horizontal, 14)
            .frame(width: 214, height: 36)
            .background(
                ZStack {
                    HUDPillGlassBackground(theme: controller.settings.theme, cornerRadius: 18)
                    Capsule()
                        .fill(isDark ? Color.black.opacity(0.28) : Color.white.opacity(0.48))
                }
            )
            .overlay(
                Capsule()
                    .strokeBorder(
                        isDark ? Color.white.opacity(0.16) : Color.black.opacity(0.10),
                        lineWidth: 0.9
                    )
            )
            .shadow(
                color: Color.black.opacity(isDark ? 0.42 : 0.16),
                radius: 12,
                x: 0,
                y: 4
            )
            .padding(14)
        }
        .preferredColorScheme(preferredScheme)
    }
}
