import AppKit
import Foundation
import TalklessCore

@MainActor
private enum AppIconCache {
    private static var cache: [String: NSImage] = [:]

    static func icon(forBundleID bundleID: String?) -> NSImage? {
        guard let bundleID else { return nil }
        if let cached = cache[bundleID] {
            return cached
        }
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else {
            return nil
        }
        let img = NSWorkspace.shared.icon(forFile: url.path)
        cache[bundleID] = img
        return img
    }
}

struct AppUsageStat: Identifiable {
    let id: String
    let name: String
    let bundleID: String?
    let words: Int
    let percentage: Double
    let icon: NSImage?
}

struct HeatmapDay: Identifiable, Equatable {
    let id: Date
    let date: Date
    let words: Int
    let dictations: Int
    let intensity: Int // 0...4
}

struct SpeakingHabitsStats {
    let totalDictations: Int
    let activeDaysCount: Int
    let averageDictationsPerDay: Double
    let averageDurationSeconds: TimeInterval
    let averageWordsPerDictation: Double
    let longestDictationWords: Int
    let longestDictationSeconds: TimeInterval
    let hourlyCounts: [Int] // 24 horas (0...23)
    let peakHourRange: String
    let weekdayCounts: [(label: String, count: Int)] // Lun...Dom

    static func compute(from records: [TranscriptionRecord]) -> SpeakingHabitsStats {
        let cal = Calendar.current
        var activeDays = Set<Date>()
        var totalDuration: TimeInterval = 0
        var totalWords = 0
        var longestWords = 0
        var longestDuration: TimeInterval = 0
        var hours = Array(repeating: 0, count: 24)
        var weekdays = Array(repeating: 0, count: 7) // 0=Lun..6=Dom

        for rec in records {
            activeDays.insert(cal.startOfDay(for: rec.createdAt))
            totalDuration += rec.durationSeconds
            let w = rec.wordCount
            totalWords += w
            if w > longestWords { longestWords = w }
            if rec.durationSeconds > longestDuration { longestDuration = rec.durationSeconds }

            let hour = cal.component(.hour, from: rec.createdAt)
            if hour >= 0 && hour < 24 { hours[hour] += 1 }

            // Calendar weekday: 1=Dom, 2=Lun ... 7=Sáb -> mapear a 0=Lun..6=Dom
            let wd = cal.component(.weekday, from: rec.createdAt)
            let mapped = (wd + 5) % 7
            weekdays[mapped] += 1
        }

        let total = records.count
        let days = max(activeDays.count, 1)
        let avgPerDay = total > 0 ? Double(total) / Double(days) : 0
        let avgDur = total > 0 ? totalDuration / Double(total) : 0
        let avgWords = total > 0 ? Double(totalWords) / Double(total) : 0

        let maxHourCount = hours.max() ?? 0
        let peakHourRange: String
        if maxHourCount > 0, let idx = hours.firstIndex(of: maxHourCount) {
            let next = (idx + 1) % 24
            peakHourRange = String(format: "%02d:00 – %02d:00", idx, next)
        } else {
            peakHourRange = "—"
        }

        let names = ["Lun", "Mar", "Mié", "Jue", "Vie", "Sáb", "Dom"]
        let weekdayPairs = zip(names, weekdays).map { (label: $0, count: $1) }

        return SpeakingHabitsStats(
            totalDictations: total,
            activeDaysCount: activeDays.count,
            averageDictationsPerDay: avgPerDay,
            averageDurationSeconds: avgDur,
            averageWordsPerDictation: avgWords,
            longestDictationWords: longestWords,
            longestDictationSeconds: longestDuration,
            hourlyCounts: hours,
            peakHourRange: peakHourRange,
            weekdayCounts: weekdayPairs
        )
    }
}

struct DashboardStats {
    let currentStreakDays: Int
    let longestStreakDays: Int
    let heatmapWeeks: [[HeatmapDay]] // 26 columnas x 7 filas (Lun..Dom)
    let monthLabels: [(column: Int, label: String)]
    let dateRangeLabel: String

    let averageWPM: Int
    let speedMultiplier: Double
    let userPercentile: Int

    let totalWords: Int
    let weeklyTrendPercent: Int?

    let speakingSeconds: TimeInterval
    let typingSecondsAt40WPM: TimeInterval
    let timeSavedSeconds: TimeInterval
    let timeSavedTodayMinutes: Int

    let topApps: [AppUsageStat]
    let otherAppsCount: Int
    let otherAppsWords: Int
    let otherAppsPercentage: Double

    @MainActor
    static func compute(
        from records: [TranscriptionRecord],
        referenceDate: Date = Date(),
        monthOffset: Int = 0
    ) -> DashboardStats {
        let cal = Calendar.current
        let today = cal.startOfDay(for: referenceDate)
        let gridAnchor = cal.date(byAdding: .month, value: monthOffset, to: today) ?? today

        // Palabras y dictados por día
        var wordsByDay: [Date: Int] = [:]
        var dictationsByDay: [Date: Int] = [:]
        var totalWords = 0
        var totalSpeakingSeconds: TimeInterval = 0
        var speakingWords = 0
        var todayWords = 0
        var todaySpeakingSeconds: TimeInterval = 0

        let weekAgo = cal.date(byAdding: .day, value: -7, to: today) ?? today
        let twoWeeksAgo = cal.date(byAdding: .day, value: -14, to: today) ?? today
        var thisWeekWords = 0
        var lastWeekWords = 0

        var appCounts: [String: (name: String, bundleID: String?, words: Int)] = [:]

        for rec in records {
            let words = rec.wordCount
            let day = cal.startOfDay(for: rec.createdAt)
            wordsByDay[day, default: 0] += words
            dictationsByDay[day, default: 0] += 1
            totalWords += words

            if rec.durationSeconds > 0.3 {
                totalSpeakingSeconds += rec.durationSeconds
                speakingWords += words
            }

            if day == today {
                todayWords += words
                todaySpeakingSeconds += rec.durationSeconds
            }

            if day >= weekAgo {
                thisWeekWords += words
            } else if day >= twoWeeksAgo {
                lastWeekWords += words
            }

            let appName = rec.targetAppName ?? "Talkless"
            let key = rec.targetAppBundleID ?? appName
            if var existing = appCounts[key] {
                existing.words += words
                appCounts[key] = existing
            } else {
                appCounts[key] = (appName, rec.targetAppBundleID, words)
            }
        }

        // Rachas
        let activeDays = wordsByDay.filter { $0.value > 0 }.keys.sorted()
        var currentStreak = 0
        var cursor = today
        if wordsByDay[cursor, default: 0] == 0 {
            cursor = cal.date(byAdding: .day, value: -1, to: today) ?? today
        }
        while wordsByDay[cursor, default: 0] > 0 {
            currentStreak += 1
            cursor = cal.date(byAdding: .day, value: -1, to: cursor) ?? cursor
        }

        var longestStreak = 0
        var run = 0
        var prevDay: Date?
        for d in activeDays {
            if let prev = prevDay, cal.dateComponents([.day], from: prev, to: d).day == 1 {
                run += 1
            } else {
                run = 1
            }
            longestStreak = max(longestStreak, run)
            prevDay = d
        }

        // Heatmap: 26 semanas terminando en la semana del gridAnchor (permite navegar meses con < >)
        let weekday = cal.component(.weekday, from: gridAnchor) // 1=Dom..7=Sáb
        let daysToEndOfWeek = (7 - weekday)
        let endOfGrid = cal.date(byAdding: .day, value: daysToEndOfWeek, to: gridAnchor) ?? gridAnchor
        let totalDays = 26 * 7
        let startOfGrid = cal.date(byAdding: .day, value: -(totalDays - 1), to: endOfGrid) ?? gridAnchor

        let maxDailyWords = max(wordsByDay.values.max() ?? 1, 1)
        var weeks: [[HeatmapDay]] = []
        var monthLabels: [(column: Int, label: String)] = []
        let monthFormatter = DateFormatter()
        monthFormatter.locale = Locale(identifier: "es_ES")
        monthFormatter.dateFormat = "MMM"

        var lastMonth = -1
        for w in 0..<26 {
            var col: [HeatmapDay] = []
            for d in 0..<7 {
                let offset = w * 7 + d
                let date = cal.date(byAdding: .day, value: offset, to: startOfGrid) ?? startOfGrid
                let dayKey = cal.startOfDay(for: date)
                let count = wordsByDay[dayKey, default: 0]
                let dictationsCount = dictationsByDay[dayKey, default: 0]
                let intensity: Int
                if count == 0 {
                    intensity = 0
                } else {
                    let ratio = Double(count) / Double(maxDailyWords)
                    if ratio < 0.25 { intensity = 1 }
                    else if ratio < 0.55 { intensity = 2 }
                    else if ratio < 0.80 { intensity = 3 }
                    else { intensity = 4 }
                }
                col.append(HeatmapDay(id: date, date: date, words: count, dictations: dictationsCount, intensity: intensity))

                if d == 0 {
                    let month = cal.component(.month, from: date)
                    if month != lastMonth {
                        let label = monthFormatter.string(from: date).replacingOccurrences(of: ".", with: "").lowercased()
                        monthLabels.append((w, label))
                        lastMonth = month
                    }
                }
            }
            weeks.append(col)
        }

        let startMonth = monthFormatter.string(from: startOfGrid).replacingOccurrences(of: ".", with: "").lowercased()
        let endMonth = monthFormatter.string(from: gridAnchor).replacingOccurrences(of: ".", with: "").lowercased()
        let year = cal.component(.year, from: gridAnchor)
        let dateRangeLabel = "\(startMonth) – \(endMonth) \(year)"

        // WPM y ritmo
        let averageWPM: Int
        if totalSpeakingSeconds > 1.0 && speakingWords > 0 {
            averageWPM = min(250, Int(round(Double(speakingWords) / (totalSpeakingSeconds / 60.0))))
        } else {
            averageWPM = 0
        }
        let speedMultiplier = averageWPM > 0 ? Double(averageWPM) / 40.0 : 0.0
        let percentile = min(99, max(0, Int(round(Double(averageWPM) / 2.2))))

        // Tendencia semanal
        let weeklyTrend: Int?
        if lastWeekWords > 0 {
            weeklyTrend = Int(round((Double(thisWeekWords - lastWeekWords) / Double(lastWeekWords)) * 100.0))
        } else if thisWeekWords > 0 {
            weeklyTrend = 100
        } else {
            weeklyTrend = nil
        }

        // Tiempo ahorrado vs escribir a 40 ppm
        let typingSeconds = (Double(totalWords) / 40.0) * 60.0
        let savedSeconds = max(0, typingSeconds - totalSpeakingSeconds)
        let todayTyping = (Double(todayWords) / 40.0) * 60.0
        let todaySavedMin = Int(round(max(0, todayTyping - todaySpeakingSeconds) / 60.0))

        // Apps principales (iconos cacheados en memoria para no golpear disco/LaunchServices)
        let sortedApps = appCounts.values.sorted { $0.words > $1.words }
        let denom = max(totalWords, 1)
        let top4 = sortedApps.prefix(4).map { item -> AppUsageStat in
            let icon = AppIconCache.icon(forBundleID: item.bundleID)
            return AppUsageStat(
                id: item.bundleID ?? item.name,
                name: item.name,
                bundleID: item.bundleID,
                words: item.words,
                percentage: Double(item.words) / Double(denom),
                icon: icon
            )
        }
        let remaining = sortedApps.dropFirst(4)
        let otherWords = remaining.reduce(0) { $0 + $1.words }

        return DashboardStats(
            currentStreakDays: currentStreak,
            longestStreakDays: longestStreak,
            heatmapWeeks: weeks,
            monthLabels: monthLabels,
            dateRangeLabel: dateRangeLabel,
            averageWPM: averageWPM,
            speedMultiplier: speedMultiplier,
            userPercentile: percentile,
            totalWords: totalWords,
            weeklyTrendPercent: weeklyTrend,
            speakingSeconds: totalSpeakingSeconds,
            typingSecondsAt40WPM: typingSeconds,
            timeSavedSeconds: savedSeconds,
            timeSavedTodayMinutes: todaySavedMin,
            topApps: top4,
            otherAppsCount: remaining.count,
            otherAppsWords: otherWords,
            otherAppsPercentage: Double(otherWords) / Double(denom)
        )
    }
}
