import Foundation

enum SoundSourceType: String, Codable, Hashable, CaseIterable {
    case builtIn
    case downloadedOnline
    case importedFile
    case appleMusic
}

enum BuiltInSoundCategory: String, Codable, CaseIterable, Identifiable {
    case classic
    case gentle
    case nature
    case melody
    case modern
    case intense

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .classic: return "定番・ベル"
        case .gentle: return "優しい朝"
        case .nature: return "自然・癒やし"
        case .melody: return "メロディ"
        case .modern: return "モダン・電子"
        case .intense: return "強力・緊急"
        }
    }

    var systemImage: String {
        switch self {
        case .classic: return "bell.fill"
        case .gentle: return "sunrise.fill"
        case .nature: return "leaf.fill"
        case .melody: return "music.note"
        case .modern: return "waveform.path.ecg"
        case .intense: return "exclamationmark.triangle.fill"
        }
    }
}

struct BuiltInSoundMeta: Codable, Identifiable, Hashable {
    let id: String
    let name: String
    let category: String
    let intensity: Int
    let description: String
    let duration: Double
    let filename: String

    var categoryEnum: BuiltInSoundCategory {
        BuiltInSoundCategory(rawValue: category) ?? .classic
    }

    var soundReference: SoundReference {
        SoundReference(
            id: id,
            title: name,
            subtitle: categoryEnum.displayName,
            sourceType: .builtIn,
            resourceKey: filename
        )
    }
}

/// Unified reference to any alarm sound (built-in, downloaded online, imported file, or Apple Music track)
struct SoundReference: Codable, Hashable, Identifiable {
    var id: String
    var title: String
    var subtitle: String
    var sourceType: SoundSourceType
    /// - builtIn: filename in bundle (e.g. "builtin_twin_bell.m4a")
    /// - downloadedOnline: filename in Documents/DownloadedSounds/
    /// - importedFile: filename in Documents/ImportedMusic/
    /// - appleMusic: MPMediaItem persistentID string
    var resourceKey: String

    static let defaultAlarm = SoundReference(
        id: "builtin_twin_bell",
        title: "クラシック・ツインベル",
        subtitle: "定番・ベル",
        sourceType: .builtIn,
        resourceKey: "builtin_twin_bell.m4a"
    )

    var badgeText: String {
        switch sourceType {
        case .builtIn: return "内蔵"
        case .downloadedOnline: return "ネット保存"
        case .importedFile: return "ファイル"
        case .appleMusic: return "ミュージック"
        }
    }

    var systemImage: String {
        switch sourceType {
        case .builtIn: return "bell.badge.fill"
        case .downloadedOnline: return "icloud.and.arrow.down.fill"
        case .importedFile: return "doc.badge.gearshape.fill"
        case .appleMusic: return "music.note.list"
        }
    }
}
