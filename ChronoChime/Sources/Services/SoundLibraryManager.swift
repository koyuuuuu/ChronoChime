import Foundation
import AVFoundation
import MediaPlayer
import UniformTypeIdentifiers

@MainActor
final class SoundLibraryManager: NSObject, ObservableObject {
    static let shared = SoundLibraryManager()

    @Published private(set) var builtInSounds: [BuiltInSoundMeta] = []
    @Published private(set) var downloadedSounds: [SoundReference] = []
    @Published private(set) var importedFiles: [SoundReference] = []
    @Published private(set) var appleMusicFavorites: [SoundReference] = []

    @Published private(set) var currentlyPreviewingID: String?
    @Published var lastMessage: String?

    private var previewAudioPlayer: AVAudioPlayer?
    private var streamingPreviewPlayer: AVPlayer?

    private let fileManager = FileManager.default
    private let customMetadataFilename = "custom_sounds_metadata.json"

    struct CustomLibraryStore: Codable {
        var downloadedSounds: [SoundReference]
        var importedFiles: [SoundReference]
        var appleMusicFavorites: [SoundReference]
    }

    override init() {
        super.init()
        ensureDirectoriesExist()
        loadBuiltInCatalog()
        loadCustomLibrary()
    }

    // MARK: - Directories

    var documentsDirectory: URL {
        fileManager.urls(for: .documentDirectory, in: .userDomainMask)[0]
    }

    var downloadedSoundsDirectory: URL {
        documentsDirectory.appendingPathComponent("DownloadedSounds", isDirectory: true)
    }

    var importedMusicDirectory: URL {
        documentsDirectory.appendingPathComponent("ImportedMusic", isDirectory: true)
    }

    private var metadataURL: URL {
        documentsDirectory.appendingPathComponent(customMetadataFilename)
    }

    private func ensureDirectoriesExist() {
        try? fileManager.createDirectory(at: downloadedSoundsDirectory, withIntermediateDirectories: true)
        try? fileManager.createDirectory(at: importedMusicDirectory, withIntermediateDirectories: true)
    }

    // MARK: - LiveContainer Safe Apple Music Check

    /// In LiveContainer, iOS reads Info.plist privacy keys from the HOST app (LiveContainer),
    /// NOT the guest IPA. Checking Bundle.main prevents a crash if an older LiveContainer build omits the key.
    var isAppleMusicSupportedInHostBundle: Bool {
        Bundle.main.object(forInfoDictionaryKey: "NSAppleMusicUsageDescription") != nil
    }

    // MARK: - Catalog Loading & Persistence

    private func loadBuiltInCatalog() {
        let url = AlarmAudioEngine.resolveBundledFile(named: "catalog.json")
        guard let url, let data = try? Data(contentsOf: url) else {
            builtInSounds = []
            return
        }
        if let decoded = try? JSONDecoder().decode([BuiltInSoundMeta].self, from: data) {
            builtInSounds = decoded
        }
    }

    private func loadCustomLibrary() {
        guard let data = try? Data(contentsOf: metadataURL),
              let store = try? JSONDecoder().decode(CustomLibraryStore.self, from: data) else {
            return
        }
        // Only keep items whose local files still exist
        downloadedSounds = store.downloadedSounds.filter {
            fileManager.fileExists(atPath: downloadedSoundsDirectory.appendingPathComponent($0.resourceKey).path)
        }
        importedFiles = store.importedFiles.filter {
            fileManager.fileExists(atPath: importedMusicDirectory.appendingPathComponent($0.resourceKey).path)
        }
        appleMusicFavorites = store.appleMusicFavorites
    }

    private func saveCustomLibrary() {
        let store = CustomLibraryStore(
            downloadedSounds: downloadedSounds,
            importedFiles: importedFiles,
            appleMusicFavorites: appleMusicFavorites
        )
        if let data = try? JSONEncoder().encode(store) {
            try? data.write(to: metadataURL, options: .atomic)
        }
    }

    // MARK: - URL Resolution

    func resolveURL(for sound: SoundReference) -> URL? {
        switch sound.sourceType {
        case .builtIn:
            return AlarmAudioEngine.resolveBundledFile(named: sound.resourceKey)
        case .downloadedOnline:
            let url = downloadedSoundsDirectory.appendingPathComponent(sound.resourceKey)
            return fileManager.fileExists(atPath: url.path) ? url : nil
        case .importedFile:
            let url = importedMusicDirectory.appendingPathComponent(sound.resourceKey)
            return fileManager.fileExists(atPath: url.path) ? url : nil
        case .appleMusic:
            return nil
        }
    }

    // MARK: - Register Downloaded / Imported / Apple Music

    func registerDownloadedSound(title: String, subtitle: String, localFilename: String) -> SoundReference {
        let ref = SoundReference(
            id: "online_\(UUID().uuidString)",
            title: title,
            subtitle: subtitle,
            sourceType: .downloadedOnline,
            resourceKey: localFilename
        )
        downloadedSounds.insert(ref, at: 0)
        saveCustomLibrary()
        return ref
    }

    func importLocalAudioFile(from securityScopedURL: URL) throws -> SoundReference {
        let didAccess = securityScopedURL.startAccessingSecurityScopedResource()
        defer {
            if didAccess { securityScopedURL.stopAccessingSecurityScopedResource() }
        }

        let ext = securityScopedURL.pathExtension.isEmpty ? "m4a" : securityScopedURL.pathExtension.lowercased()
        let baseName = securityScopedURL.deletingPathExtension().lastPathComponent
        let safeFilename = "\(UUID().uuidString).\(ext)"
        let destination = importedMusicDirectory.appendingPathComponent(safeFilename)

        if fileManager.fileExists(atPath: destination.path) {
            try fileManager.removeItem(at: destination)
        }
        try fileManager.copyItem(at: securityScopedURL, to: destination)

        let ref = SoundReference(
            id: "file_\(UUID().uuidString)",
            title: baseName,
            subtitle: "ファイル (\(ext.uppercased()))",
            sourceType: .importedFile,
            resourceKey: safeFilename
        )
        importedFiles.insert(ref, at: 0)
        saveCustomLibrary()
        return ref
    }

    func registerAppleMusicItem(_ item: MPMediaItem) -> SoundReference {
        let pid = String(item.persistentID)
        let title = item.title ?? "名称未設定の曲"
        let artist = item.artist ?? "ミュージックライブラリ"

        if let existing = appleMusicFavorites.first(where: { $0.resourceKey == pid }) {
            return existing
        }

        let ref = SoundReference(
            id: "am_\(pid)",
            title: title,
            subtitle: artist,
            sourceType: .appleMusic,
            resourceKey: pid
        )
        appleMusicFavorites.insert(ref, at: 0)
        saveCustomLibrary()
        return ref
    }

    func deleteCustomSound(_ sound: SoundReference) {
        if currentlyPreviewingID == sound.id {
            stopPreview()
        }
        switch sound.sourceType {
        case .downloadedOnline:
            let url = downloadedSoundsDirectory.appendingPathComponent(sound.resourceKey)
            try? fileManager.removeItem(at: url)
            downloadedSounds.removeAll { $0.id == sound.id }
        case .importedFile:
            let url = importedMusicDirectory.appendingPathComponent(sound.resourceKey)
            try? fileManager.removeItem(at: url)
            importedFiles.removeAll { $0.id == sound.id }
        case .appleMusic:
            appleMusicFavorites.removeAll { $0.id == sound.id }
        case .builtIn:
            break
        }
        saveCustomLibrary()
    }

    // MARK: - Preview Playback (Local & Online Streaming)

    func togglePreview(for sound: SoundReference) {
        if currentlyPreviewingID == sound.id {
            stopPreview()
            return
        }
        stopPreview()

        do {
            // Use .playback so user can preview even when phone is on Silent Mode
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .default, options: [.mixWithOthers])
            try session.setActive(true)
        } catch {
            lastMessage = "試聴セッションエラー: \(error.localizedDescription)"
        }

        if sound.sourceType == .appleMusic {
            previewAppleMusic(sound)
            return
        }

        guard let url = resolveURL(for: sound) else {
            lastMessage = "音源ファイルが見つかりません"
            return
        }

        do {
            let player = try AVAudioPlayer(contentsOf: url)
            player.delegate = self
            player.volume = 0.85
            player.prepareToPlay()
            player.play()
            previewAudioPlayer = player
            currentlyPreviewingID = sound.id
        } catch {
            lastMessage = "試聴エラー: \(error.localizedDescription)"
        }
    }

    func toggleStreamPreview(id: String, url: URL) {
        if currentlyPreviewingID == id {
            stopPreview()
            return
        }
        stopPreview()

        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .default, options: [.mixWithOthers])
            try session.setActive(true)
        } catch {}

        let item = AVPlayerItem(url: url)
        let player = AVPlayer(playerItem: item)
        player.volume = 0.85
        player.play()
        streamingPreviewPlayer = player
        currentlyPreviewingID = id
    }

    private func previewAppleMusic(_ sound: SoundReference) {
        guard isAppleMusicSupportedInHostBundle, let pid = UInt64(sound.resourceKey) else {
            lastMessage = "このLiveContainer環境ではApple Music権限が未設定です。ファイル取り込みをご利用ください。"
            return
        }
        let predicate = MPMediaPropertyPredicate(
            value: NSNumber(value: pid),
            forProperty: MPMediaItemPropertyPersistentID
        )
        let query = MPMediaQuery(filterPredicates: [predicate])
        guard let item = query.items?.first else {
            lastMessage = "曲が見つかりませんでした"
            return
        }
        if let assetURL = item.assetURL, let player = try? AVAudioPlayer(contentsOf: assetURL) {
            player.delegate = self
            player.volume = 0.85
            player.play()
            previewAudioPlayer = player
            currentlyPreviewingID = sound.id
        } else {
            let mp = MPMusicPlayerController.applicationMusicPlayer
            mp.setQueue(with: MPMediaItemCollection(items: [item]))
            mp.play()
            currentlyPreviewingID = sound.id
        }
    }

    func stopPreview() {
        previewAudioPlayer?.stop()
        previewAudioPlayer = nil
        streamingPreviewPlayer?.pause()
        streamingPreviewPlayer = nil
        if currentlyPreviewingID?.hasPrefix("am_") == true {
            MPMusicPlayerController.applicationMusicPlayer.stop()
        }
        currentlyPreviewingID = nil
        AlarmAudioEngine.shared.restoreSessionAfterPreview()
    }
}

extension SoundLibraryManager: AVAudioPlayerDelegate {
    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor in
            if self.previewAudioPlayer === player {
                self.currentlyPreviewingID = nil
                self.previewAudioPlayer = nil
            }
        }
    }
}
