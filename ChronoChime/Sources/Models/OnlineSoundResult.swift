import Foundation

enum OnlineSoundProvider: String, Codable, CaseIterable, Identifiable {
    case internetArchive
    case wikimediaCommons

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .internetArchive: return "Internet Archive"
        case .wikimediaCommons: return "Wikimedia Commons"
        }
    }

    var shortBadge: String {
        switch self {
        case .internetArchive: return "Archive"
        case .wikimediaCommons: return "Wikimedia"
        }
    }
}

struct OnlineSoundResult: Identifiable, Hashable {
    let id: String
    let title: String
    let subtitle: String
    let provider: OnlineSoundProvider
    let downloadURL: URL
    let fileExtension: String
    let durationSeconds: Double?
    let fileSizeBytes: Int64?

    var formattedDuration: String? {
        guard let d = durationSeconds, d > 0 else { return nil }
        let mins = Int(d) / 60
        let secs = Int(d) % 60
        if mins > 0 {
            return String(format: "%d:%02d", mins, secs)
        }
        return String(format: "%d秒", secs)
    }

    var formattedSize: String? {
        guard let b = fileSizeBytes, b > 0 else { return nil }
        let mb = Double(b) / (1024 * 1024)
        if mb >= 1.0 {
            return String(format: "%.1f MB", mb)
        }
        return String(format: "%.0f KB", Double(b) / 1024)
    }
}

struct OnlineSoundPreset: Identifiable, Hashable {
    let id: String
    let label: String
    let icon: String
    let query: String
}

extension OnlineSoundPreset {
    static let curatedPresets: [OnlineSoundPreset] = [
        .init(id: "alarm_clock", label: "目覚まし時計", icon: "alarm.fill", query: "alarm clock bell ring"),
        .init(id: "bells", label: "ベル・鐘", icon: "bell.fill", query: "bell chime"),
        .init(id: "birds", label: "鳥のさえずり", icon: "bird.fill", query: "morning bird song chirp"),
        .init(id: "musicbox", label: "オルゴール", icon: "sparkles", query: "music box"),
        .init(id: "piano", label: "ピアノ", icon: "pianokeys", query: "piano morning melody"),
        .init(id: "nature", label: "海・川・自然", icon: "water.waves", query: "ocean waves stream nature"),
        .init(id: "classical", label: "クラシック", icon: "music.quarternote.3", query: "classical morning bach mozart"),
        .init(id: "siren", label: "サイレン・警報", icon: "light.beacon.max.fill", query: "siren alert horn"),
        .init(id: "retro", label: "レトロ・8bit", icon: "gamecontroller.fill", query: "8bit chiptune arcade"),
        .init(id: "rooster", label: "ニワトリ・牧場", icon: "sun.max.fill", query: "rooster crow morning"),
        .init(id: "chime", label: "風鈴・チャイム", icon: "wind", query: "wind chimes temple bell"),
        .init(id: "jazz", label: "ジャズ・ラウンジ", icon: "music.mic", query: "jazz morning coffee")
    ]
}
