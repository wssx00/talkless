import AppKit
import SwiftUI
import TalklessCore

struct HoveredHeatmapCell: Equatable {
    let day: HeatmapDay
    let col: Int
    let row: Int
}

@MainActor
final class HomeDashboardUIState: ObservableObject {
    @Published var hoveredCell: HoveredHeatmapCell?
}

struct HomeDashboardView: View {
    @Environment(\.colorScheme) private var colorScheme
    @ObservedObject var controller: AppController
    @ObservedObject var permissions: PermissionManager
    let onOpenHistory: () -> Void
    let onOpenSettings: () -> Void

    @StateObject private var ui = HomeDashboardUIState()

    private var stats: DashboardStats {
        controller.dashboardStats
    }

    private var isDark: Bool { colorScheme == .dark }
    private var appBackground: Color { isDark ? Color.black : Color.white }
    private var cardBackground: Color {
        isDark
            ? Color(nsColor: NSColor(red: 0.055, green: 0.055, blue: 0.062, alpha: 1.0))
            : Color(nsColor: NSColor(red: 0.96, green: 0.96, blue: 0.97, alpha: 1.0))
    }
    private var cardBorder: Color { isDark ? Color.white.opacity(0.11) : Color.black.opacity(0.08) }
    private var primaryText: Color { isDark ? .white : .black }
    private var secondaryText: Color { isDark ? .white.opacity(0.62) : .black.opacity(0.58) }
    private var tertiaryText: Color { isDark ? .white.opacity(0.45) : .black.opacity(0.45) }
    private var subtleFill: Color { isDark ? .white.opacity(0.08) : .black.opacity(0.06) }
    private let accentBlue = Color(red: 0.08, green: 0.52, blue: 1.0)

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                headerBar

                if !permissions.microphoneGranted || !permissions.accessibilityGranted {
                    permissionsBanner
                }

                // Fila 1: Racha (izquierda) + Ritmo al hablar (derecha)
                HStack(alignment: .top, spacing: 14) {
                    streakCard
                        .frame(maxWidth: .infinity)
                    paceCard
                        .frame(width: 290)
                }

                // Fila 2: Palabras + Tiempo ahorrado + Apps principales
                HStack(alignment: .top, spacing: 14) {
                    wordsCard
                        .frame(maxWidth: .infinity)
                    timeSavedCard
                        .frame(maxWidth: .infinity)
                    topAppsCard
                        .frame(maxWidth: .infinity)
                }

                // Fila 3: Recientes
                recentCard
            }
            .padding(24)
        }
        .background(appBackground)
    }

    // MARK: - Header
    private var headerBar: some View {
        HStack(spacing: 12) {
            Text("Inicio")
                .font(.system(size: 26, weight: .bold))
                .foregroundStyle(primaryText)

            Spacer()

            Button(action: onOpenSettings) {
                Label("Atajo: \(controller.settings.hotkey.displayLabel)", systemImage: "keyboard")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(primaryText.opacity(0.85))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(subtleFill)
                    .overlay(Capsule().strokeBorder(cardBorder, lineWidth: 1))
                    .clipShape(Capsule())
            }
            .buttonStyle(.plain)
            .help("Cambiar la tecla para invocar Talkless")

            Button(action: { controller.toggleDictation() }) {
                Label(
                    controller.state == .recording
                        ? "Detener (\(controller.settings.hotkey.displayLabel))"
                        : "Dictar (\(controller.settings.hotkey.displayLabel))",
                    systemImage: controller.state == .recording ? "stop.circle.fill" : "mic.fill"
                )
                .font(.system(size: 13, weight: .semibold))
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
            }
            .buttonStyle(.borderedProminent)
            .tint(controller.state == .recording ? .red : accentBlue)
            .clipShape(Capsule())
        }
    }

    private var permissionsBanner: some View {
        HStack(spacing: 12) {
            Image(systemName: "hand.raised.fill")
                .foregroundStyle(.orange)
            VStack(alignment: .leading, spacing: 2) {
                Text("Permisos pendientes para dictar fuera de Talkless")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(primaryText)
                Text("Activa Micrófono y Accesibilidad para que \(controller.settings.hotkey.displayLabel) pegue automáticamente en cualquier app.")
                    .font(.system(size: 12))
                    .foregroundStyle(secondaryText)
            }
            Spacer()
            if !permissions.microphoneGranted {
                Button("Micrófono") {
                    Task { await permissions.requestMicrophone() }
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
            if !permissions.accessibilityGranted {
                Button("Accesibilidad") {
                    permissions.promptAccessibility()
                }
                .buttonStyle(.borderedProminent)
                .tint(accentBlue)
                .controlSize(.small)
            }
        }
        .padding(12)
        .background(Color.orange.opacity(isDark ? 0.14 : 0.10))
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .strokeBorder(Color.orange.opacity(0.35), lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }

    // MARK: - Card 1: Racha
    private var streakCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Racha")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(primaryText.opacity(0.9))
                Spacer()
                HStack(spacing: 10) {
                    Button {
                        controller.shiftRachaMonths(by: -6)
                    } label: {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(secondaryText)
                            .frame(width: 22, height: 22)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help("Ver 6 meses anteriores")

                    Text(stats.dateRangeLabel)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(secondaryText)

                    Button {
                        controller.shiftRachaMonths(by: 6)
                    } label: {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(controller.rachaMonthOffset < 0 ? secondaryText : tertiaryText.opacity(0.4))
                            .frame(width: 22, height: 22)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(controller.rachaMonthOffset >= 0)
                    .help("Ver 6 meses siguientes")
                }
            }

            HStack(alignment: .center, spacing: 10) {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text("\(stats.currentStreakDays)")
                        .font(.system(size: 32, weight: .bold))
                        .foregroundStyle(primaryText)
                    Text(stats.currentStreakDays == 1 ? "día" : "días")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(secondaryText)
                }

                HStack(spacing: 4) {
                    Image(systemName: "trophy")
                        .font(.system(size: 11))
                    Text("Récord \(stats.longestStreakDays) \(stats.longestStreakDays == 1 ? "día" : "días")")
                        .font(.system(size: 12, weight: .medium))
                }
                .foregroundStyle(primaryText.opacity(0.8))
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background(subtleFill)
                .clipShape(Capsule())
            }

            // Etiquetas de meses + cuadrícula 26x7 con tarjeta flotante animada sobre el día
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 0) {
                    ForEach(Array(stats.monthLabels.prefix(6).enumerated()), id: \.offset) { _, item in
                        Text(item.label)
                            .font(.system(size: 11))
                            .foregroundStyle(tertiaryText)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }

                // Cuadrícula 26x7 dibujada en un único Canvas GPU (120 fps al hacer scroll)
                // + un único onContinuousHover en O(1) en lugar de 182 vistas/trackers individuales.
                GeometryReader { geo in
                    let totalCols = max(stats.heatmapWeeks.count, 1)
                    let gap: CGFloat = 4
                    let cellSize = max(4, (geo.size.width - gap * CGFloat(totalCols - 1)) / CGFloat(totalCols))
                    let colStep = cellSize + gap
                    let rowStep = cellSize + gap

                    ZStack(alignment: .topLeading) {
                        Canvas { context, _ in
                            for colIndex in 0..<stats.heatmapWeeks.count {
                                let week = stats.heatmapWeeks[colIndex]
                                for rowIndex in 0..<week.count {
                                    let day = week[rowIndex]
                                    let isHovered = ui.hoveredCell?.day.id == day.id
                                    let x = CGFloat(colIndex) * colStep
                                    let y = CGFloat(rowIndex) * rowStep
                                    let grow: CGFloat = isHovered ? 1.5 : 0
                                    let rect = CGRect(
                                        x: x - grow,
                                        y: y - grow,
                                        width: cellSize + grow * 2,
                                        height: cellSize + grow * 2
                                    )
                                    let path = Path(roundedRect: rect, cornerRadius: 3.5)
                                    context.fill(path, with: .color(heatmapColor(for: day.intensity)))
                                }
                            }
                        }
                        .contentShape(Rectangle())
                        .onContinuousHover { phase in
                            switch phase {
                            case .active(let loc):
                                let col = Int(loc.x / colStep)
                                let row = Int(loc.y / rowStep)
                                if col >= 0, col < stats.heatmapWeeks.count,
                                   row >= 0, row < stats.heatmapWeeks[col].count {
                                    let day = stats.heatmapWeeks[col][row]
                                    if ui.hoveredCell?.day.id != day.id {
                                        withAnimation(.spring(response: 0.20, dampingFraction: 0.84)) {
                                            ui.hoveredCell = HoveredHeatmapCell(day: day, col: col, row: row)
                                        }
                                    }
                                } else if ui.hoveredCell != nil {
                                    withAnimation(.easeOut(duration: 0.12)) {
                                        ui.hoveredCell = nil
                                    }
                                }
                            case .ended:
                                if ui.hoveredCell != nil {
                                    withAnimation(.easeOut(duration: 0.12)) {
                                        ui.hoveredCell = nil
                                    }
                                }
                            }
                        }

                        if let hovered = ui.hoveredCell {
                            let cellCenterX = CGFloat(hovered.col) * colStep + cellSize / 2
                            let cellTopY = CGFloat(hovered.row) * rowStep

                            let tooltipWidth: CGFloat = 196
                            let tooltipHeight: CGFloat = 54
                            let clampedX = min(
                                max(cellCenterX, tooltipWidth / 2),
                                max(tooltipWidth / 2, geo.size.width - tooltipWidth / 2)
                            )
                            let targetY = cellTopY - (tooltipHeight / 2) - 10

                            VStack(alignment: .leading, spacing: 3) {
                                Text(formatSpokenlyDate(hovered.day.date))
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(primaryText)
                                    .lineLimit(1)

                                if hovered.day.dictations > 0 {
                                    Text("Palabras: \(formatNumber(hovered.day.words)) · Dictados: \(hovered.day.dictations)")
                                        .font(.system(size: 12))
                                        .foregroundStyle(secondaryText)
                                        .lineLimit(1)
                                } else {
                                    Text("Sin dictados")
                                        .font(.system(size: 12))
                                        .foregroundStyle(secondaryText)
                                        .lineLimit(1)
                                }
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 9)
                            .frame(minWidth: tooltipWidth, alignment: .leading)
                            .background(
                                RoundedRectangle(cornerRadius: 10)
                                    .fill(isDark
                                          ? Color(nsColor: NSColor(red: 0.12, green: 0.12, blue: 0.13, alpha: 0.98))
                                          : Color.white)
                                    .shadow(
                                        color: Color.black.opacity(isDark ? 0.55 : 0.16),
                                        radius: 12,
                                        x: 0,
                                        y: 4
                                    )
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 10)
                                    .strokeBorder(cardBorder, lineWidth: 1)
                            )
                            .position(x: clampedX, y: targetY)
                            .transition(.opacity.combined(with: .scale(scale: 0.96)))
                            .allowsHitTesting(false)
                        }
                    }
                }
                .frame(height: 156)
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, minHeight: 270, alignment: .topLeading)
        .background(cardBackground)
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(cardBorder, lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: 14))
    }

    private func heatmapColor(for intensity: Int) -> Color {
        switch intensity {
        case 0: return isDark ? Color.white.opacity(0.07) : Color.black.opacity(0.07)
        case 1: return accentBlue.opacity(0.35)
        case 2: return accentBlue.opacity(0.58)
        case 3: return accentBlue.opacity(0.80)
        default: return accentBlue
        }
    }

    // MARK: - Card 2: Ritmo al hablar
    private var paceCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Ritmo al hablar")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(primaryText.opacity(0.9))

            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text("\(stats.averageWPM)")
                        .font(.system(size: 32, weight: .bold))
                        .foregroundStyle(primaryText)
                    Text("palabras por minuto")
                        .font(.system(size: 13))
                        .foregroundStyle(secondaryText)
                }
                Text(
                    stats.averageWPM > 0
                        ? String(format: "%.1f× más rápido que escribir", stats.speedMultiplier)
                        : "Empieza a dictar para medir tu ritmo"
                )
                .font(.system(size: 12))
                .foregroundStyle(tertiaryText)
            }

            WPMGaugeView(wpm: stats.averageWPM, accentBlue: accentBlue, isDark: isDark)
                .frame(height: 124)
                .drawingGroup()
                .padding(.top, 8)

            Spacer(minLength: 0)
        }
        .padding(18)
        .frame(minHeight: 270, alignment: .topLeading)
        .background(cardBackground)
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(cardBorder, lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: 14))
    }

    // MARK: - Card 3: Palabras
    private var wordsCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Palabras")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(primaryText.opacity(0.9))
                Spacer()
                if let trend = stats.weeklyTrendPercent {
                    let prefix = trend >= 0 ? "↑" : "↓"
                    Text("\(prefix) \(abs(trend))% esta semana")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(isDark ? Color(red: 0.35, green: 0.85, blue: 0.45) : Color(red: 0.10, green: 0.55, blue: 0.22))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Color.green.opacity(0.16))
                        .clipShape(Capsule())
                }
            }

            Text(formatNumber(stats.totalWords))
                .font(.system(size: 32, weight: .bold))
                .foregroundStyle(primaryText)

            VStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 5) {
                    HStack {
                        Label("Mac", systemImage: "laptopcomputer")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(primaryText.opacity(0.85))
                        Spacer()
                        Text("\(formatNumber(stats.totalWords)) · \(stats.totalWords > 0 ? "100%" : "0%")")
                            .font(.system(size: 12))
                            .foregroundStyle(secondaryText)
                    }
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule().fill(subtleFill)
                            Capsule()
                                .fill(accentBlue)
                                .frame(width: stats.totalWords > 0 ? geo.size.width : 0)
                        }
                    }
                    .frame(height: 4)
                }

                HStack {
                    Label("iPhone", systemImage: "iphone")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(tertiaryText)
                    Spacer()
                    Text("—")
                        .font(.system(size: 12))
                        .foregroundStyle(tertiaryText)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(18)
        .frame(minHeight: 195, alignment: .topLeading)
        .background(cardBackground)
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(cardBorder, lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: 14))
    }

    // MARK: - Card 4: Tiempo ahorrado
    private var timeSavedCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Tiempo ahorrado")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(primaryText.opacity(0.9))
                Spacer()
                Text("+\(stats.timeSavedTodayMinutes) min")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(isDark ? Color(red: 0.35, green: 0.85, blue: 0.45) : Color(red: 0.10, green: 0.55, blue: 0.22))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Color.green.opacity(0.16))
                    .clipShape(Capsule())
            }

            formattedBigDuration(stats.timeSavedSeconds)

            VStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 5) {
                    HStack {
                        Text("Escribiendo a 40 ppm")
                            .font(.system(size: 12))
                            .foregroundStyle(primaryText.opacity(0.8))
                        Spacer()
                        Text(formatDurationCompact(stats.typingSecondsAt40WPM))
                            .font(.system(size: 12))
                            .foregroundStyle(secondaryText)
                    }
                    Capsule()
                        .fill(isDark ? Color.white.opacity(0.18) : Color.black.opacity(0.16))
                        .frame(height: 4)
                }

                VStack(alignment: .leading, spacing: 5) {
                    HStack {
                        Text("Hablando")
                            .font(.system(size: 12))
                            .foregroundStyle(primaryText.opacity(0.8))
                        Spacer()
                        Text(formatDurationCompact(stats.speakingSeconds))
                            .font(.system(size: 12))
                            .foregroundStyle(secondaryText)
                    }
                    GeometryReader { geo in
                        let ratio = stats.typingSecondsAt40WPM > 0
                            ? min(1.0, stats.speakingSeconds / stats.typingSecondsAt40WPM)
                            : 0
                        ZStack(alignment: .leading) {
                            Capsule().fill(subtleFill)
                            Capsule()
                                .fill(accentBlue)
                                .frame(width: geo.size.width * ratio)
                        }
                    }
                    .frame(height: 4)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(18)
        .frame(minHeight: 195, alignment: .topLeading)
        .background(cardBackground)
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(cardBorder, lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: 14))
    }

    // MARK: - Card 5: Apps principales
    private var topAppsCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Apps principales")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(primaryText.opacity(0.9))

            if stats.topApps.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Sin actividad aún")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(secondaryText)
                    Text("Usa \(controller.settings.hotkey.displayLabel) en Claude, Cursor, Safari o cualquier app para ver tus estadísticas aquí.")
                        .font(.system(size: 12))
                        .foregroundStyle(tertiaryText)
                }
                .padding(.top, 8)
            } else {
                VStack(spacing: 10) {
                    ForEach(stats.topApps) { app in
                        VStack(alignment: .leading, spacing: 4) {
                            HStack(spacing: 8) {
                                if let icon = app.icon {
                                    Image(nsImage: icon)
                                        .resizable()
                                        .frame(width: 16, height: 16)
                                        .clipShape(RoundedRectangle(cornerRadius: 4))
                                } else {
                                    Image(systemName: "app.fill")
                                        .font(.system(size: 13))
                                        .foregroundStyle(secondaryText)
                                }
                                Text(app.name)
                                    .font(.system(size: 12, weight: .medium))
                                    .foregroundStyle(primaryText.opacity(0.9))
                                    .lineLimit(1)
                                Spacer()
                                Text("\(formatNumber(app.words)) · \(Int(round(app.percentage * 100)))%")
                                    .font(.system(size: 11))
                                    .foregroundStyle(secondaryText)
                            }
                            GeometryReader { geo in
                                ZStack(alignment: .leading) {
                                    Capsule().fill(subtleFill)
                                    Capsule()
                                        .fill(accentBlue)
                                        .frame(width: max(4, geo.size.width * app.percentage))
                                }
                            }
                            .frame(height: 3)
                        }
                    }

                    if stats.otherAppsCount > 0 {
                        HStack(spacing: 8) {
                            Image(systemName: "square.grid.2x2")
                                .font(.system(size: 12))
                                .foregroundStyle(tertiaryText)
                            Text("\(stats.otherAppsCount) apps más")
                                .font(.system(size: 12))
                                .foregroundStyle(secondaryText)
                            Spacer()
                            Text("\(formatNumber(stats.otherAppsWords)) · \(Int(round(stats.otherAppsPercentage * 100)))%")
                                .font(.system(size: 11))
                                .foregroundStyle(tertiaryText)
                        }
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .padding(18)
        .frame(minHeight: 195, alignment: .topLeading)
        .background(cardBackground)
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(cardBorder, lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: 14))
    }

    // MARK: - Card 6: Recientes
    private var recentCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Recientes")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(primaryText.opacity(0.9))
                Spacer()
                Button(action: onOpenHistory) {
                    HStack(spacing: 3) {
                        Text("Ver todo")
                        Image(systemName: "chevron.right")
                            .font(.system(size: 10, weight: .semibold))
                    }
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(accentBlue)
                }
                .buttonStyle(.plain)
            }

            if controller.history.isEmpty {
                Text("Pulsa \(controller.settings.hotkey.displayLabel) en cualquier aplicación para dictar con Parakeet Ultra.")
                    .font(.system(size: 13))
                    .foregroundStyle(tertiaryText)
                    .padding(.vertical, 6)
            } else {
                VStack(spacing: 10) {
                    ForEach(controller.history.prefix(4)) { record in
                        HStack(alignment: .top, spacing: 10) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(record.finalText)
                                    .font(.system(size: 13))
                                    .foregroundStyle(primaryText.opacity(0.9))
                                    .lineLimit(2)
                                HStack(spacing: 8) {
                                    Text(record.targetAppName ?? record.sourceName)
                                    Text("·")
                                    Text("\(record.wordCount) palabras")
                                    Text("·")
                                    Text(formatSpokenDuration(record.durationSeconds))
                                    Text("·")
                                    Text(record.createdAt.formatted(date: .omitted, time: .shortened))
                                }
                                .font(.system(size: 11))
                                .foregroundStyle(tertiaryText)
                            }
                            Spacer()
                            Button {
                                controller.copyRecord(record)
                            } label: {
                                Image(systemName: "doc.on.doc")
                                    .font(.system(size: 12))
                                    .foregroundStyle(secondaryText)
                            }
                            .buttonStyle(.plain)
                            .help("Copiar")
                        }
                        if record.id != controller.history.prefix(4).last?.id {
                            Divider().overlay(cardBorder)
                        }
                    }
                }
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .background(cardBackground)
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(cardBorder, lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: 14))
    }

    // MARK: - Helpers
    private func formatNumber(_ value: Int) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        return formatter.string(from: NSNumber(value: value)) ?? "\(value)"
    }

    private func formatSpokenlyDate(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "es_ES")
        formatter.dateFormat = "EEEE, d 'de' MMMM"
        return formatter.string(from: date).lowercased()
    }

    @ViewBuilder
    private func formattedBigDuration(_ seconds: TimeInterval) -> some View {
        let totalMinutes = Int(seconds / 60)
        let hours = totalMinutes / 60
        let mins = totalMinutes % 60
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            if hours > 0 {
                Text("\(hours)")
                    .font(.system(size: 32, weight: .bold))
                    .foregroundStyle(primaryText)
                Text("h")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(secondaryText)
            }
            Text("\(mins)")
                .font(.system(size: 32, weight: .bold))
                .foregroundStyle(primaryText)
            Text("min")
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(secondaryText)
        }
    }

    private func formatSpokenDuration(_ seconds: TimeInterval) -> String {
        let total = max(1, Int(round(seconds)))
        if total < 60 {
            return "\(total) s"
        }
        return String(format: "%d:%02d", total / 60, total % 60)
    }

    private func formatDurationCompact(_ seconds: TimeInterval) -> String {
        let totalMinutes = Int(round(seconds / 60))
        if totalMinutes < 60 {
            return "\(totalMinutes) min"
        }
        return "\(totalMinutes / 60) h \(totalMinutes % 60) min"
    }
}

/// Medidor semicircular (0..200 ppm con marca en 40 ppm "Escribir"), adaptado a Claro/Oscuro.
struct WPMGaugeView: View {
    let wpm: Int
    let accentBlue: Color
    let isDark: Bool

    var body: some View {
        GeometryReader { geo in
            let width = min(geo.size.width, 220)
            let radius = width * 0.42
            let center = CGPoint(x: geo.size.width / 2, y: radius + 16)
            let progress = min(max(Double(wpm) / 200.0, 0.0), 1.0)
            let typingMarkAngle = Angle.degrees(180 + (40.0 / 200.0) * 180.0)
            let thumbAngle = Angle.degrees(180 + progress * 180.0)

            ZStack {
                ArcShape(startAngle: .degrees(180), endAngle: .degrees(360))
                    .stroke(isDark ? Color.white.opacity(0.14) : Color.black.opacity(0.12), style: StrokeStyle(lineWidth: 12, lineCap: .round))
                    .frame(width: radius * 2, height: radius * 2)
                    .position(center)

                if progress > 0 {
                    ArcShape(startAngle: .degrees(180), endAngle: thumbAngle)
                        .stroke(accentBlue, style: StrokeStyle(lineWidth: 12, lineCap: .round))
                        .frame(width: radius * 2, height: radius * 2)
                        .position(center)
                }

                let markRad = typingMarkAngle.radians
                let innerR = radius - 9
                let outerR = radius + 9
                Path { path in
                    path.move(to: CGPoint(x: center.x + cos(markRad) * innerR, y: center.y + sin(markRad) * innerR))
                    path.addLine(to: CGPoint(x: center.x + cos(markRad) * outerR, y: center.y + sin(markRad) * outerR))
                }
                .stroke(isDark ? Color.white.opacity(0.9) : Color.black.opacity(0.75), lineWidth: 2)

                Text("Escribir")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(isDark ? Color.white.opacity(0.6) : Color.black.opacity(0.55))
                    .position(x: center.x - radius * 0.25, y: center.y - radius * 0.42)

                if progress > 0 {
                    let tRad = thumbAngle.radians
                    Circle()
                        .fill(isDark ? Color.black : Color.white)
                        .overlay(Circle().strokeBorder(accentBlue, lineWidth: 3))
                        .frame(width: 12, height: 12)
                        .position(
                            x: center.x + cos(tRad) * radius,
                            y: center.y + sin(tRad) * radius
                        )
                }

                Text("0")
                    .font(.system(size: 11))
                    .foregroundStyle(isDark ? Color.white.opacity(0.5) : Color.black.opacity(0.5))
                    .position(x: center.x - radius, y: center.y + 16)

                Text("200")
                    .font(.system(size: 11))
                    .foregroundStyle(isDark ? Color.white.opacity(0.5) : Color.black.opacity(0.5))
                    .position(x: center.x + radius, y: center.y + 16)
            }
        }
    }
}

struct ArcShape: Shape {
    let startAngle: Angle
    let endAngle: Angle

    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.addArc(
            center: CGPoint(x: rect.midX, y: rect.midY),
            radius: rect.width / 2,
            startAngle: startAngle,
            endAngle: endAngle,
            clockwise: false
        )
        return path
    }
}
