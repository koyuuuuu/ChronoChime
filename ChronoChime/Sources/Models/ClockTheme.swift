import SwiftUI

enum SecondHandStyle: String, Codable, CaseIterable, Identifiable {
    case sweep
    case tick

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .sweep: return "滑らか（スイープ）"
        case .tick: return "ステップ（1秒刻み）"
        }
    }
}

enum ClockTheme: String, Codable, CaseIterable, Identifiable {
    case obsidianDark
    case classicBell
    case swissMinimal
    case midnightNeon

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .obsidianDark: return "ダークモダン"
        case .classicBell: return "クラシック目覚まし"
        case .swissMinimal: return "スイス・ミニマル"
        case .midnightNeon: return "ネオン・サイバー"
        }
    }

    var subtitle: String {
        switch self {
        case .obsidianDark: return "漆黒×ゴールドの高級感"
        case .classicBell: return "アイボリー文字盤＆真鍮風"
        case .swissMinimal: return "高視認性ホワイト×赤秒針"
        case .midnightNeon: return "夜間映えするシアン発光"
        }
    }

    var isLightBackground: Bool {
        switch self {
        case .swissMinimal: return true
        default: return false
        }
    }

    var screenBackground: LinearGradient {
        switch self {
        case .obsidianDark:
            return LinearGradient(
                colors: [Color(red: 0.05, green: 0.06, blue: 0.10), Color(red: 0.09, green: 0.10, blue: 0.16)],
                startPoint: .top, endPoint: .bottom
            )
        case .classicBell:
            return LinearGradient(
                colors: [Color(red: 0.14, green: 0.10, blue: 0.08), Color(red: 0.22, green: 0.16, blue: 0.11)],
                startPoint: .top, endPoint: .bottom
            )
        case .swissMinimal:
            return LinearGradient(
                colors: [Color(red: 0.94, green: 0.95, blue: 0.97), Color(red: 0.88, green: 0.90, blue: 0.93)],
                startPoint: .top, endPoint: .bottom
            )
        case .midnightNeon:
            return LinearGradient(
                colors: [Color(red: 0.02, green: 0.02, blue: 0.07), Color(red: 0.06, green: 0.02, blue: 0.14)],
                startPoint: .top, endPoint: .bottom
            )
        }
    }

    var dialFill: Color {
        switch self {
        case .obsidianDark: return Color(red: 0.08, green: 0.09, blue: 0.14)
        case .classicBell: return Color(red: 0.97, green: 0.94, blue: 0.86)
        case .swissMinimal: return Color.white
        case .midnightNeon: return Color(red: 0.04, green: 0.05, blue: 0.11)
        }
    }

    var bezelColor: Color {
        switch self {
        case .obsidianDark: return Color(red: 0.88, green: 0.72, blue: 0.38)
        case .classicBell: return Color(red: 0.78, green: 0.58, blue: 0.26)
        case .swissMinimal: return Color(red: 0.18, green: 0.20, blue: 0.24)
        case .midnightNeon: return Color(red: 0.00, green: 0.92, blue: 0.96)
        }
    }

    var majorTickColor: Color {
        switch self {
        case .obsidianDark: return Color(red: 0.96, green: 0.85, blue: 0.58)
        case .classicBell: return Color(red: 0.16, green: 0.12, blue: 0.09)
        case .swissMinimal: return Color(red: 0.10, green: 0.11, blue: 0.13)
        case .midnightNeon: return Color(red: 0.15, green: 0.95, blue: 1.00)
        }
    }

    var minorTickColor: Color {
        switch self {
        case .obsidianDark: return Color.white.opacity(0.32)
        case .classicBell: return Color(red: 0.35, green: 0.28, blue: 0.20).opacity(0.55)
        case .swissMinimal: return Color.black.opacity(0.35)
        case .midnightNeon: return Color(red: 0.75, green: 0.25, blue: 1.00).opacity(0.55)
        }
    }

    var numeralColor: Color {
        switch self {
        case .obsidianDark: return Color.white.opacity(0.92)
        case .classicBell: return Color(red: 0.15, green: 0.11, blue: 0.08)
        case .swissMinimal: return Color(red: 0.10, green: 0.11, blue: 0.13)
        case .midnightNeon: return Color(red: 0.82, green: 0.98, blue: 1.00)
        }
    }

    var hourHandColor: Color {
        switch self {
        case .obsidianDark: return Color.white
        case .classicBell: return Color(red: 0.12, green: 0.09, blue: 0.07)
        case .swissMinimal: return Color(red: 0.10, green: 0.10, blue: 0.12)
        case .midnightNeon: return Color(red: 0.98, green: 0.25, blue: 0.78)
        }
    }

    var minuteHandColor: Color {
        switch self {
        case .obsidianDark: return Color(red: 0.92, green: 0.94, blue: 0.98)
        case .classicBell: return Color(red: 0.20, green: 0.15, blue: 0.11)
        case .swissMinimal: return Color(red: 0.12, green: 0.12, blue: 0.15)
        case .midnightNeon: return Color(red: 0.08, green: 0.95, blue: 0.98)
        }
    }

    var secondHandColor: Color {
        switch self {
        case .obsidianDark: return Color(red: 0.95, green: 0.34, blue: 0.30)
        case .classicBell: return Color(red: 0.76, green: 0.20, blue: 0.16)
        case .swissMinimal: return Color(red: 0.88, green: 0.14, blue: 0.14)
        case .midnightNeon: return Color(red: 1.00, green: 0.86, blue: 0.20)
        }
    }

    var alarmHandColor: Color {
        switch self {
        case .obsidianDark: return Color(red: 1.00, green: 0.68, blue: 0.22)
        case .classicBell: return Color(red: 0.85, green: 0.52, blue: 0.10)
        case .swissMinimal: return Color(red: 0.16, green: 0.48, blue: 0.96)
        case .midnightNeon: return Color(red: 0.32, green: 1.00, blue: 0.52)
        }
    }

    var accentColor: Color {
        switch self {
        case .obsidianDark: return Color(red: 0.94, green: 0.72, blue: 0.34)
        case .classicBell: return Color(red: 0.92, green: 0.68, blue: 0.34)
        case .swissMinimal: return Color(red: 0.88, green: 0.14, blue: 0.14)
        case .midnightNeon: return Color(red: 0.08, green: 0.95, blue: 0.98)
        }
    }

    var primaryTextColor: Color {
        isLightBackground ? Color(red: 0.10, green: 0.12, blue: 0.16) : .white
    }

    var secondaryTextColor: Color {
        isLightBackground ? Color(red: 0.36, green: 0.39, blue: 0.45) : Color.white.opacity(0.68)
    }

    var cardBackground: Color {
        isLightBackground ? Color.white.opacity(0.86) : Color.white.opacity(0.08)
    }

    var usesRomanNumerals: Bool {
        self == .classicBell
    }

    var showsGlow: Bool {
        self == .midnightNeon
    }

    var showsTwinBellEars: Bool {
        self == .classicBell
    }
}
