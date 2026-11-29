import SwiftUI
import TalklessCore

struct StatisticsView: View {
    @Environment(\.colorScheme) private var colorScheme
    @ObservedObject var controller: AppController
    @ObservedObject var tracker: ActivityTrackerService

    private var isDark: Bool {
        switch controller.settings.theme {
        case .dark: return true
        case .light: return false
        case .system: return colorScheme == .dark
        }
    }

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

    private var habits: SpeakingHabitsStats { controller.speakingHabits }
    private var metrics: ActivityMetrics { tracker.metrics }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                headerBar

                // Fila 1: Resumen de frecuencia al hablar
                speakingSummaryRow

                // Fila 2: Horas más activas + Días de la semana
                HStack(alignment: .top, spacing: 14) {
                    hourlyActivityCard
                        .frame(maxWidth: .infinity)
                    weekdayActivityCard
                        .frame(width: 280)
                }

                // Fila 3: Acciones dentro de Talkless + Contadores de teclado
                HStack(alignment: .top, spacing: 14) {
                    appActionsCard
                        .frame(width: 310)
                    keyboardActivityCard
                        .frame(maxWidth: .infinity)
                }
            }
            .padding(24)
        }
        .background(appBackground)
    }

    // MARK: - Header
    private var headerBar: some View {
        HStack {
            VStack(alignment: .leading, spacing: 3) {
                Text("Estadísticas")
                    .font(.system(size: 26, weight: .bold))
                    .foregroundStyle(primaryText)
                Text("Frecuencia al hablar, acciones en Talkless y contadores locales de teclado")
                    .font(.system(size: 12.5))
                    .foregroundStyle(secondaryText)
            }
            Spacer()
            Button("Reiniciar actividad") {
                tracker.resetAllStats()
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        }
    }

    // MARK: - Fila 1: KPIs de hábitos al hablar
    private var speakingSummaryRow: some View {
        HStack(spacing: 12) {
            kpiCard(
                title: "Dictados totales",
                value: formatNumber(habits.totalDictations),
                subtitle: "en \(habits.activeDaysCount) \(habits.activeDaysCount == 1 ? "día activo" : "días activos")"
            )
            kpiCard(
                title: "Frecuencia",
                value: String(format: "%.1f", habits.averageDictationsPerDay),
                subtitle: "dictados por día"
            )
            kpiCard(
                title: "Duración media",
                value: formatSeconds(habits.averageDurationSeconds),
                subtitle: "récord: \(formatSeconds(habits.longestDictationSeconds))"
            )
            kpiCard(
                title: "Palabras / dictado",
                value: String(format: "%.0f", habits.averageWordsPerDictation),
                subtitle: "máximo: \(formatNumber(habits.longestDictationWords)) pal."
            )
        }
    }

    private func kpiCard(title: String, value: String, subtitle: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(secondaryText)
            Text(value)
                .font(.system(size: 26, weight: .bold))
                .foregroundStyle(primaryText)
            Text(subtitle)
                .font(.system(size: 11))
                .foregroundStyle(tertiaryText)
                .lineLimit(1)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(cardBackground)
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(cardBorder, lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: 14))
    }

    // MARK: - Actividad por hora del día (0...23)
    private var hourlyActivityCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Horas en las que más hablas")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(primaryText)
                Spacer()
                Text("Pico: \(habits.peakHourRange)")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(accentBlue)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 3)
                    .background(accentBlue.opacity(0.14))
                    .clipShape(Capsule())
            }

            let maxCount = max(habits.hourlyCounts.max() ?? 1, 1)
            HStack(alignment: .bottom, spacing: 4) {
                ForEach(0..<24, id: \.self) { hour in
                    let count = habits.hourlyCounts[hour]
                    let ratio = CGFloat(count) / CGFloat(maxCount)
                    VStack(spacing: 4) {
                        RoundedRectangle(cornerRadius: 3)
                            .fill(count > 0 ? accentBlue.opacity(0.35 + Double(ratio) * 0.65) : subtleFill)
                            .frame(height: max(4, ratio * 84))
                            .help(String(format: "%02d:00 — %d dictados", hour, count))

                        if hour % 4 == 0 {
                            Text(String(format: "%02d", hour))
                                .font(.system(size: 9.5))
                                .foregroundStyle(tertiaryText)
                        } else {
                            Text(" ")
                                .font(.system(size: 9.5))
                        }
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .frame(height: 108, alignment: .bottom)
        }
        .padding(18)
        .frame(minHeight: 185, alignment: .topLeading)
        .background(cardBackground)
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(cardBorder, lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: 14))
    }

    // MARK: - Actividad por día de la semana
    private var weekdayActivityCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Días más activos")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(primaryText)

            let maxCount = max(habits.weekdayCounts.map(\.count).max() ?? 1, 1)
            HStack(alignment: .bottom, spacing: 8) {
                ForEach(Array(habits.weekdayCounts.enumerated()), id: \.offset) { _, item in
                    let ratio = CGFloat(item.count) / CGFloat(maxCount)
                    VStack(spacing: 5) {
                        if item.count > 0 {
                            Text("\(item.count)")
                                .font(.system(size: 10, weight: .medium))
                                .foregroundStyle(secondaryText)
                        }
                        RoundedRectangle(cornerRadius: 4)
                            .fill(item.count > 0 ? accentBlue : subtleFill)
                            .frame(height: max(6, ratio * 74))
                        Text(item.label)
                            .font(.system(size: 10.5))
                            .foregroundStyle(tertiaryText)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .frame(height: 108, alignment: .bottom)
        }
        .padding(18)
        .frame(minHeight: 185, alignment: .topLeading)
        .background(cardBackground)
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(cardBorder, lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: 14))
    }

    // MARK: - Acciones dentro de Talkless
    private var appActionsCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Acciones en Talkless")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(primaryText)

            VStack(spacing: 9) {
                actionRow(icon: "keyboard", label: "Invocado por atajo global", value: metrics.hotkeyInvocations)
                actionRow(icon: "cursorarrow.click", label: "Invocado por botón", value: metrics.buttonInvocations)
                actionRow(icon: "doc.on.clipboard", label: "Pegados automáticos (⌘V)", value: metrics.autoPastesSucceeded)
                actionRow(icon: "doc.on.doc", label: "Copias desde historial", value: metrics.historyCopies)
                actionRow(icon: "waveform.badge.plus", label: "Archivos transcritos", value: metrics.filesTranscribed)
                actionRow(icon: "exclamationmark.circle", label: "Dictados vacíos o error", value: metrics.emptyOrFailedDictations)
            }

            if !metrics.tabVisits.isEmpty {
                Divider().overlay(cardBorder)
                Text("Secciones más usadas")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(secondaryText)
                let sortedTabs = metrics.tabVisits.sorted { $0.value > $1.value }.prefix(4)
                HStack(spacing: 6) {
                    ForEach(Array(sortedTabs), id: \.key) { item in
                        Text("\(item.key): \(item.value)")
                            .font(.system(size: 11))
                            .foregroundStyle(secondaryText)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(subtleFill)
                            .clipShape(Capsule())
                    }
                }
            }

            Spacer(minLength: 0)
        }
        .padding(18)
        .frame(minHeight: 280, alignment: .topLeading)
        .background(cardBackground)
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(cardBorder, lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: 14))
    }

    private func actionRow(icon: String, label: String, value: Int) -> some View {
        HStack(spacing: 8) {
            Image(systemName: icon)
                .font(.system(size: 12))
                .foregroundStyle(accentBlue)
                .frame(width: 16)
            Text(label)
                .font(.system(size: 12.5))
                .foregroundStyle(primaryText.opacity(0.88))
            Spacer()
            Text(formatNumber(value))
                .font(.system(size: 12.5, weight: .semibold, design: .monospaced))
                .foregroundStyle(primaryText)
        }
    }

    // MARK: - Contadores locales de teclado (100% agregados)
    private var keyboardActivityCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Teclas más usadas (local)")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(primaryText)
                    Text("Solo conteos agregados en tu Mac — nunca guarda texto ni contraseñas.")
                        .font(.system(size: 11))
                        .foregroundStyle(tertiaryText)
                }
                Spacer()
                Toggle("", isOn: $controller.settings.keyboardStatsEnabled)
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .controlSize(.small)
            }

            if !controller.settings.keyboardStatsEnabled && metrics.totalKeyPresses == 0 {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Activa el interruptor para empezar a contar qué teclas usas más (Borrar, Espacio, Enter, atajos ⌘, etc.).")
                        .font(.system(size: 12.5))
                        .foregroundStyle(secondaryText)
                }
                .padding(.vertical, 12)
            } else {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(formatNumber(metrics.totalKeyPresses))
                        .font(.system(size: 28, weight: .bold))
                        .foregroundStyle(primaryText)
                    Text("pulsaciones registradas")
                        .font(.system(size: 12.5))
                        .foregroundStyle(secondaryText)
                    Spacer()
                    if metrics.totalKeyPresses > 0 {
                        Button("Limpiar teclas") {
                            tracker.resetKeyboardStats()
                        }
                        .buttonStyle(.borderless)
                        .font(.system(size: 11.5))
                        .foregroundStyle(accentBlue)
                    }
                }

                // Categorías rápidas
                let sortedCats = metrics.categoryCounts.sorted { $0.value > $1.value }.prefix(5)
                if !sortedCats.isEmpty {
                    HStack(spacing: 6) {
                        ForEach(Array(sortedCats), id: \.key) { cat in
                            Text("\(cat.key): \(formatNumber(cat.value))")
                                .font(.system(size: 10.5, weight: .medium))
                                .foregroundStyle(primaryText.opacity(0.8))
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(subtleFill)
                                .clipShape(Capsule())
                        }
                    }
                }

                // Top 8 teclas individuales
                let topKeys = metrics.keyCounts.sorted { $0.value > $1.value }.prefix(8)
                let denom = max(metrics.totalKeyPresses, 1)
                VStack(spacing: 7) {
                    ForEach(Array(topKeys), id: \.key) { item in
                        let ratio = Double(item.value) / Double(denom)
                        HStack(spacing: 10) {
                            Text(item.key)
                                .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                                .foregroundStyle(primaryText)
                                .frame(width: 96, alignment: .leading)
                                .lineLimit(1)

                            GeometryReader { geo in
                                ZStack(alignment: .leading) {
                                    Capsule().fill(subtleFill)
                                    Capsule()
                                        .fill(accentBlue)
                                        .frame(width: max(4, geo.size.width * ratio))
                                }
                            }
                            .frame(height: 5)

                            Text("\(formatNumber(item.value)) · \(Int(round(ratio * 100)))%")
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundStyle(secondaryText)
                                .frame(width: 82, alignment: .trailing)
                        }
                    }
                }
            }

            Spacer(minLength: 0)
        }
        .padding(18)
        .frame(minHeight: 280, alignment: .topLeading)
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

    private func formatSeconds(_ seconds: TimeInterval) -> String {
        let total = Int(round(seconds))
        if total < 60 { return "\(total) s" }
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}
