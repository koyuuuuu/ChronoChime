import Foundation

enum Weekday: Int, Codable, CaseIterable, Identifiable, Hashable {
    case sunday = 1
    case monday = 2
    case tuesday = 3
    case wednesday = 4
    case thursday = 5
    case friday = 6
    case saturday = 7

    var id: Int { rawValue }

    var shortLabel: String {
        switch self {
        case .sunday: return "日"
        case .monday: return "月"
        case .tuesday: return "火"
        case .wednesday: return "水"
        case .thursday: return "木"
        case .friday: return "金"
        case .saturday: return "土"
        }
    }

    static let weekdaysOrder: [Weekday] = [.monday, .tuesday, .wednesday, .thursday, .friday, .saturday, .sunday]
}

enum DismissMethod: String, Codable, CaseIterable, Identifiable {
    case standard
    case longPress3s
    case longPress5s
    case mathEasy
    case mathMedium

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .standard: return "標準タップ"
        case .longPress3s: return "長押し解除（3秒）"
        case .longPress5s: return "長押し解除（5秒）"
        case .mathEasy: return "計算問題（かんたん・1問）"
        case .mathMedium: return "計算問題（しっかり・3問）"
        }
    }

    var shortBadge: String {
        switch self {
        case .standard: return "標準"
        case .longPress3s: return "3秒長押し"
        case .longPress5s: return "5秒長押し"
        case .mathEasy: return "計算1問"
        case .mathMedium: return "計算3問"
        }
    }

    var description: String {
        switch self {
        case .standard: return "停止ボタンをタップして解除"
        case .longPress3s: return "誤タップ二度寝を防ぐため3秒間長押し"
        case .longPress5s: return "確実に意識を戻すため5秒間長押し"
        case .mathEasy: return "簡単な計算を1問解いて解除"
        case .mathMedium: return "計算問題を3問連続で解いて確実に起床"
        }
    }
}

struct AlarmItem: Codable, Identifiable, Equatable {
    var id: UUID = UUID()
    var hour: Int = 7
    var minute: Int = 0
    var label: String = "起床"
    var isEnabled: Bool = true
    var repeatDays: Set<Weekday> = []
    var sound: SoundReference = .defaultAlarm

    /// Snooze settings (minute-by-minute 1...60)
    var snoozeEnabled: Bool = true
    var snoozeMinutes: Int = 5
    /// 0 means unlimited snooze
    var maxSnoozeCount: Int = 3

    /// Audio & wake-up enhancement
    var fadeInSeconds: Int = 20
    var vibrationEnabled: Bool = true
    var volume: Float = 0.95
    var dismissMethod: DismissMethod = .longPress3s

    var timeString: String {
        String(format: "%02d:%02d", hour, minute)
    }

    var repeatSummary: String {
        if repeatDays.isEmpty {
            return "1回のみ"
        }
        if repeatDays.count == 7 {
            return "毎日"
        }
        let weekdays: Set<Weekday> = [.monday, .tuesday, .wednesday, .thursday, .friday]
        let weekend: Set<Weekday> = [.saturday, .sunday]
        if repeatDays == weekdays {
            return "平日"
        }
        if repeatDays == weekend {
            return "週末"
        }
        return Weekday.weekdaysOrder
            .filter { repeatDays.contains($0) }
            .map { $0.shortLabel }
            .joined(separator: " ")
    }

    var snoozeSummary: String {
        guard snoozeEnabled else { return "スヌーズOFF" }
        let limit = maxSnoozeCount == 0 ? "無制限" : "最大\(maxSnoozeCount)回"
        return "\(snoozeMinutes)分間隔・\(limit)"
    }

    /// Computes next fire Date strictly after `referenceDate`
    func nextFireDate(after referenceDate: Date = Date(), calendar: Calendar = .current) -> Date? {
        var components = calendar.dateComponents([.year, .month, .day], from: referenceDate)
        components.hour = hour
        components.minute = minute
        components.second = 0

        guard let todayCandidate = calendar.date(from: components) else { return nil }

        if repeatDays.isEmpty {
            if todayCandidate > referenceDate {
                return todayCandidate
            }
            return calendar.date(byAdding: .day, value: 1, to: todayCandidate)
        }

        for dayOffset in 0...7 {
            guard let candidate = calendar.date(byAdding: .day, value: dayOffset, to: todayCandidate) else {
                continue
            }
            let weekdayInt = calendar.component(.weekday, from: candidate)
            if let wd = Weekday(rawValue: weekdayInt), repeatDays.contains(wd), candidate > referenceDate {
                return candidate
            }
        }
        return nil
    }
}
