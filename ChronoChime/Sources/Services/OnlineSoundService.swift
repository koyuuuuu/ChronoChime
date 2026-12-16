import Foundation

@MainActor
final class OnlineSoundService: ObservableObject {
    @Published private(set) var results: [OnlineSoundResult] = []
    @Published private(set) var isSearching: Bool = false
    @Published private(set) var downloadingIDs: Set<String> = []
    @Published var errorMessage: String?

    private let session: URLSession
    private static let supportedExtensions: Set<String> = ["mp3", "m4a", "wav", "flac", "aac", "aiff", "aif", "caf"]
    private static let supportedMimes: Set<String> = [
        "audio/mpeg", "audio/mp3", "audio/wav", "audio/x-wav", "audio/vnd.wave",
        "audio/flac", "audio/x-flac", "audio/mp4", "audio/x-m4a", "audio/aac", "audio/aiff"
    ]

    init() {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 18
        config.timeoutIntervalForResource = 60
        config.httpAdditionalHeaders = [
            "User-Agent": "ChronoChime-iOS/1.0 (Alarm Clock App)"
        ]
        self.session = URLSession(configuration: config)
    }

    // MARK: - Search Wikimedia Commons + Internet Archive in parallel (Zero API Key)

    func search(query: String, providerFilter: OnlineSoundProvider? = nil) async {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        isSearching = true
        errorMessage = nil
        results = []

        async let archiveTask: [OnlineSoundResult] = (providerFilter == nil || providerFilter == .internetArchive)
            ? searchInternetArchive(query: trimmed) : []
        async let wikiTask: [OnlineSoundResult] = (providerFilter == nil || providerFilter == .wikimediaCommons)
            ? searchWikimediaCommons(query: trimmed) : []

        let (archiveItems, wikiItems) = await (archiveTask, wikiTask)

        var merged: [OnlineSoundResult] = []
        let maxCount = max(archiveItems.count, wikiItems.count)
        for i in 0..<maxCount {
            if i < archiveItems.count { merged.append(archiveItems[i]) }
            if i < wikiItems.count { merged.append(wikiItems[i]) }
        }

        results = merged
        isSearching = false

        if merged.isEmpty {
            errorMessage = "該当するiOS再生可能な音源が見つかりませんでした。英語キーワード（例: bell, alarm, piano, bird）もお試しください。"
        }
    }

    // MARK: - Internet Archive API (Rich MP3/WAV catalog, no API key)

    private func searchInternetArchive(query: String) async -> [OnlineSoundResult] {
        var comps = URLComponents(string: "https://archive.org/advancedsearch.php")
        let q = "(\(query)) AND mediatype:(audio)"
        comps?.queryItems = [
            URLQueryItem(name: "q", value: q),
            URLQueryItem(name: "fl[]", value: "identifier"),
            URLQueryItem(name: "fl[]", value: "title"),
            URLQueryItem(name: "fl[]", value: "creator"),
            URLQueryItem(name: "sort[]", value: "downloads desc"),
            URLQueryItem(name: "rows", value: "12"),
            URLQueryItem(name: "page", value: "1"),
            URLQueryItem(name: "output", value: "json")
        ]
        guard let url = comps?.url else { return [] }

        do {
            let (data, _) = try await session.data(from: url)
            let decoded = try JSONDecoder().decode(ArchiveSearchResponse.self, from: data)
            let docs = Array(decoded.response.docs.prefix(10))

            return await withTaskGroup(of: [OnlineSoundResult].self) { group in
                for doc in docs {
                    group.addTask {
                        await self.fetchArchivePlayableFiles(doc: doc)
                    }
                }
                var collected: [OnlineSoundResult] = []
                for await batch in group {
                    collected.append(contentsOf: batch)
                }
                return Array(collected.prefix(24))
            }
        } catch {
            return []
        }
    }

    private func fetchArchivePlayableFiles(doc: ArchiveDoc) async -> [OnlineSoundResult] {
        guard let metaURL = URL(string: "https://archive.org/metadata/\(doc.identifier)/files") else { return [] }
        do {
            let (data, _) = try await session.data(from: metaURL)
            let resp = try JSONDecoder().decode(ArchiveFilesResponse.self, from: data)
            guard let files = resp.result else { return [] }

            var out: [OnlineSoundResult] = []
            for file in files {
                let ext = (file.name as NSString).pathExtension.lowercased()
                guard Self.supportedExtensions.contains(ext) else { continue }
                // Skip huge files (> 22MB) so alarms download fast
                let sizeBytes = file.size.flatMap { Int64($0) }
                if let s = sizeBytes, s > 22 * 1024 * 1024 { continue }

                guard let encodedFile = file.name.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed),
                      let dlURL = URL(string: "https://archive.org/download/\(doc.identifier)/\(encodedFile)") else {
                    continue
                }

                let baseTitle = (file.title?.isEmpty == false ? file.title! : nil)
                    ?? (file.name as NSString).deletingPathExtension.replacingOccurrences(of: "_", with: " ")
                let docTitle = doc.title ?? doc.identifier
                let displayTitle = baseTitle.count > 4 ? baseTitle : docTitle
                let durationSec = parseDuration(file.length)

                out.append(OnlineSoundResult(
                    id: "ia_\(doc.identifier)_\(file.name)",
                    title: displayTitle,
                    subtitle: doc.creatorDisplay ?? docTitle,
                    provider: .internetArchive,
                    downloadURL: dlURL,
                    fileExtension: ext,
                    durationSeconds: durationSec,
                    fileSizeBytes: sizeBytes
                ))

                if out.count >= 2 { break } // Max 2 tracks per archive collection for variety
            }
            return out
        } catch {
            return []
        }
    }

    // MARK: - Wikimedia Commons API (WAV/MP3/FLAC, no API key)

    private func searchWikimediaCommons(query: String) async -> [OnlineSoundResult] {
        var comps = URLComponents(string: "https://commons.wikimedia.org/w/api.php")
        comps?.queryItems = [
            URLQueryItem(name: "action", value: "query"),
            URLQueryItem(name: "generator", value: "search"),
            URLQueryItem(name: "gsrsearch", value: "filetype:audio \(query)"),
            URLQueryItem(name: "gsrnamespace", value: "6"),
            URLQueryItem(name: "gsrlimit", value: "25"),
            URLQueryItem(name: "prop", value: "imageinfo"),
            URLQueryItem(name: "iiprop", value: "url|size|mime"),
            URLQueryItem(name: "format", value: "json")
        ]
        guard let url = comps?.url else { return [] }

        do {
            let (data, _) = try await session.data(from: url)
            let decoded = try JSONDecoder().decode(WikiSearchResponse.self, from: data)
            guard let pages = decoded.query?.pages.values else { return [] }

            var results: [OnlineSoundResult] = []
            for page in pages {
                guard let info = page.imageinfo?.first,
                      let urlString = info.url,
                      let fileURL = URL(string: urlString) else { continue }

                let ext = fileURL.pathExtension.lowercased()
                let mime = (info.mime ?? "").lowercased()
                // Only keep iOS AVAudioPlayer-compatible formats (exclude .ogg/.oga)
                guard Self.supportedExtensions.contains(ext) || Self.supportedMimes.contains(mime) else {
                    continue
                }
                if let size = info.size, size > 20 * 1024 * 1024 { continue }

                let cleanTitle = page.title
                    .replacingOccurrences(of: "File:", with: "")
                    .replacingOccurrences(of: ".\(ext)", with: "", options: .caseInsensitive)
                    .replacingOccurrences(of: "_", with: " ")

                results.append(OnlineSoundResult(
                    id: "wiki_\(page.pageid)",
                    title: cleanTitle,
                    subtitle: "Wikimedia Commons (\(ext.uppercased()))",
                    provider: .wikimediaCommons,
                    downloadURL: fileURL,
                    fileExtension: ext.isEmpty ? "wav" : ext,
                    durationSeconds: nil,
                    fileSizeBytes: info.size
                ))
            }
            return results
        } catch {
            return []
        }
    }

    // MARK: - Download & Save Offline

    func downloadAndSave(item: OnlineSoundResult) async throws -> SoundReference {
        downloadingIDs.insert(item.id)
        defer { downloadingIDs.remove(item.id) }

        let (tempURL, response) = try await session.download(from: item.downloadURL)
        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            throw NSError(domain: "OnlineSoundService", code: http.statusCode, userInfo: [
                NSLocalizedDescriptionKey: "ダウンロードに失敗しました (HTTP \(http.statusCode))"
            ])
        }

        let ext = Self.supportedExtensions.contains(item.fileExtension.lowercased()) ? item.fileExtension.lowercased() : "mp3"
        let filename = "\(UUID().uuidString).\(ext)"
        let destination = SoundLibraryManager.shared.downloadedSoundsDirectory.appendingPathComponent(filename)

        if FileManager.default.fileExists(atPath: destination.path) {
            try FileManager.default.removeItem(at: destination)
        }
        try FileManager.default.moveItem(at: tempURL, to: destination)

        return SoundLibraryManager.shared.registerDownloadedSound(
            title: item.title,
            subtitle: "\(item.provider.shortBadge) (\(ext.uppercased()))",
            localFilename: filename
        )
    }

    func downloadFromDirectURL(urlString: String, customTitle: String) async throws -> SoundReference {
        guard let url = URL(string: urlString.trimmingCharacters(in: .whitespacesAndNewlines)),
              ["http", "https"].contains(url.scheme?.lowercased()) else {
            throw NSError(domain: "OnlineSoundService", code: -1, userInfo: [
                NSLocalizedDescriptionKey: "有効な http:// または https:// の音声URLを入力してください"
            ])
        }

        let (tempURL, response) = try await session.download(from: url)
        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            throw NSError(domain: "OnlineSoundService", code: http.statusCode, userInfo: [
                NSLocalizedDescriptionKey: "ダウンロード失敗 (HTTP \(http.statusCode))"
            ])
        }

        let rawExt = url.pathExtension.lowercased()
        let ext = Self.supportedExtensions.contains(rawExt) ? rawExt : "mp3"
        let filename = "\(UUID().uuidString).\(ext)"
        let destination = SoundLibraryManager.shared.downloadedSoundsDirectory.appendingPathComponent(filename)

        if FileManager.default.fileExists(atPath: destination.path) {
            try FileManager.default.removeItem(at: destination)
        }
        try FileManager.default.moveItem(at: tempURL, to: destination)

        let title = customTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? (url.deletingPathExtension().lastPathComponent.isEmpty ? "Web音源" : url.deletingPathExtension().lastPathComponent)
            : customTitle.trimmingCharacters(in: .whitespacesAndNewlines)

        return SoundLibraryManager.shared.registerDownloadedSound(
            title: title,
            subtitle: "URL保存 (\(ext.uppercased()))",
            localFilename: filename
        )
    }

    private func parseDuration(_ str: String?) -> Double? {
        guard let str else { return nil }
        if let secs = Double(str) { return secs }
        let parts = str.split(separator: ":").compactMap { Double($0) }
        if parts.count == 2 { return parts[0] * 60 + parts[1] }
        if parts.count == 3 { return parts[0] * 3600 + parts[1] * 60 + parts[2] }
        return nil
    }
}

// MARK: - API Response Models

private struct ArchiveSearchResponse: Decodable {
    let response: ArchiveSearchBody
}

private struct ArchiveSearchBody: Decodable {
    let docs: [ArchiveDoc]
}

private struct ArchiveDoc: Decodable {
    let identifier: String
    let title: String?
    let creator: ArchiveCreator?

    var creatorDisplay: String? {
        switch creator {
        case .single(let s): return s
        case .multiple(let arr): return arr.first
        case .none: return nil
        }
    }
}

private enum ArchiveCreator: Decodable {
    case single(String)
    case multiple([String])

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let s = try? container.decode(String.self) {
            self = .single(s)
        } else if let arr = try? container.decode([String].self) {
            self = .multiple(arr)
        } else {
            self = .single("")
        }
    }
}

private struct ArchiveFilesResponse: Decodable {
    let result: [ArchiveFileEntry]?
}

private struct ArchiveFileEntry: Decodable {
    let name: String
    let title: String?
    let size: String?
    let length: String?
}

private struct WikiSearchResponse: Decodable {
    let query: WikiQueryBody?
}

private struct WikiQueryBody: Decodable {
    let pages: [String: WikiPage]
}

private struct WikiPage: Decodable {
    let pageid: Int
    let title: String
    let imageinfo: [WikiImageInfo]?
}

private struct WikiImageInfo: Decodable {
    let url: String?
    let size: Int64?
    let mime: String?
}
