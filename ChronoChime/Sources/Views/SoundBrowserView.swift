import SwiftUI
import UniformTypeIdentifiers

struct SoundBrowserView: View {
    @Binding var selectedSound: SoundReference
    let isPickerMode: Bool

    @ObservedObject private var library = SoundLibraryManager.shared
    @Environment(\.dismiss) private var dismiss

    enum BrowserSegment: String, CaseIterable, Identifiable {
        case builtIn = "内蔵42種"
        case online = "ネット検索"
        case userLibrary = "ライブラリ曲"
        case saved = "保存済み"

        var id: String { rawValue }
    }

    @State private var activeSegment: BrowserSegment = .builtIn
    @State private var selectedCategory: BuiltInSoundCategory? = nil
    @State private var builtInSearchText: String = ""

    @State private var showingFileImporter = false
    @State private var showingAppleMusicPicker = false
    @State private var alertMessage: String?

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Picker("音源カテゴリ", selection: $activeSegment) {
                    ForEach(BrowserSegment.allCases) { seg in
                        Text(seg.rawValue).tag(seg)
                    }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 16)
                .padding(.vertical, 10)

                switch activeSegment {
                case .builtIn:
                    builtInSoundsList
                case .online:
                    OnlineSoundSearchView(library: library) { savedRef in
                        if isPickerMode {
                            selectedSound = savedRef
                            dismiss()
                        } else {
                            activeSegment = .saved
                        }
                    }
                case .userLibrary:
                    userMusicLibraryView
                case .saved:
                    savedOnlineSoundsList
                }
            }
            .navigationTitle(isPickerMode ? "アラーム音を選択" : "サウンドライブラリ")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if isPickerMode {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("閉じる") {
                            library.stopPreview()
                            dismiss()
                        }
                    }
                }
            }
            .fileImporter(
                isPresented: $showingFileImporter,
                allowedContentTypes: [.audio, .mp3, .mpeg4Audio, .wav, .aiff],
                allowsMultipleSelection: true
            ) { result in
                handleFileImport(result)
            }
            .sheet(isPresented: $showingAppleMusicPicker) {
                AppleMusicPickerView { item in
                    let ref = library.registerAppleMusicItem(item)
                    if isPickerMode {
                        selectedSound = ref
                        dismiss()
                    }
                }
            }
            .alert("お知らせ", isPresented: Binding(
                get: { alertMessage != nil },
                set: { if !$0 { alertMessage = nil } }
            )) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(alertMessage ?? "")
            }
            .onDisappear {
                library.stopPreview()
            }
        }
    }

    // MARK: - 1. Built-in 42 Sounds

    private var filteredBuiltInSounds: [BuiltInSoundMeta] {
        library.builtInSounds.filter { item in
            let catMatch = selectedCategory == nil || item.categoryEnum == selectedCategory
            let textMatch = builtInSearchText.isEmpty
                || item.name.localizedCaseInsensitiveContains(builtInSearchText)
                || item.description.localizedCaseInsensitiveContains(builtInSearchText)
            return catMatch && textMatch
        }
    }

    private var builtInSoundsList: some View {
        VStack(spacing: 0) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    categoryChip(title: "すべて (\(library.builtInSounds.count))", isSelected: selectedCategory == nil) {
                        selectedCategory = nil
                    }
                    ForEach(BuiltInSoundCategory.allCases) { cat in
                        categoryChip(title: cat.displayName, isSelected: selectedCategory == cat) {
                            selectedCategory = cat
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 6)
            }

            List(filteredBuiltInSounds) { meta in
                let ref = meta.soundReference
                SoundRowItem(
                    title: meta.name,
                    subtitle: meta.description,
                    badge: "強さ \(String(repeating: "★", count: meta.intensity))",
                    isSelected: isPickerMode && selectedSound.id == ref.id,
                    isPreviewing: library.currentlyPreviewingID == ref.id,
                    onPreview: { library.togglePreview(for: ref) },
                    onSelect: {
                        if isPickerMode {
                            selectedSound = ref
                            library.stopPreview()
                            dismiss()
                        } else {
                            library.togglePreview(for: ref)
                        }
                    }
                )
            }
            .listStyle(.plain)
            .searchable(text: $builtInSearchText, prompt: "内蔵アラーム音を絞り込み")
        }
    }

    private func categoryChip(title: String, isSelected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.caption.weight(.semibold))
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(isSelected ? Color.accentColor : Color.secondary.opacity(0.15))
                .foregroundColor(isSelected ? .white : .primary)
                .clipShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    // MARK: - 2. User Music Library (Files App + Apple Music)

    private var userMusicLibraryView: some View {
        List {
            Section("自分の音楽を追加") {
                Button {
                    showingFileImporter = true
                } label: {
                    Label {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("「ファイル」アプリから音楽を取り込む")
                                .font(.headline)
                                .foregroundColor(.primary)
                            Text("MP3 / M4A / WAV / FLAC対応・LiveContainerで最も安定")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                    } icon: {
                        Image(systemName: "folder.badge.plus")
                            .font(.title2)
                            .foregroundColor(.accentColor)
                    }
                    .padding(.vertical, 4)
                }

                Button {
                    if library.isAppleMusicSupportedInHostBundle {
                        showingAppleMusicPicker = true
                    } else {
                        alertMessage = "現在実行中のLiveContainerホストのInfo.plistにApple Music権限(NSAppleMusicUsageDescription)が含まれていません。\n\nクラッシュ防止のためロックしています。「ファイル」アプリからMP3/M4Aを取り込む方法なら確実に利用できます。"
                    }
                } label: {
                    Label {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("ミュージックアプリ（Apple Music）から選ぶ")
                                .font(.headline)
                                .foregroundColor(.primary)
                            Text(library.isAppleMusicSupportedInHostBundle
                                 ? "端末のミュージックライブラリから曲を選択"
                                 : "※LiveContainer設定により制限される場合があります（自動ガード済）")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                    } icon: {
                        Image(systemName: "music.note.list")
                            .font(.title2)
                            .foregroundColor(.pink)
                    }
                    .padding(.vertical, 4)
                }
            }

            if !library.importedFiles.isEmpty {
                Section("取り込み済みファイル音楽 (\(library.importedFiles.count))") {
                    ForEach(library.importedFiles) { ref in
                        SoundRowItem(
                            title: ref.title,
                            subtitle: ref.subtitle,
                            badge: "ファイル",
                            isSelected: isPickerMode && selectedSound.id == ref.id,
                            isPreviewing: library.currentlyPreviewingID == ref.id,
                            onPreview: { library.togglePreview(for: ref) },
                            onSelect: { selectOrPreview(ref) }
                        )
                    }
                    .onDelete { offsets in
                        for idx in offsets {
                            library.deleteCustomSound(library.importedFiles[idx])
                        }
                    }
                }
            }

            if !library.appleMusicFavorites.isEmpty {
                Section("ミュージックライブラリ選択済み (\(library.appleMusicFavorites.count))") {
                    ForEach(library.appleMusicFavorites) { ref in
                        SoundRowItem(
                            title: ref.title,
                            subtitle: ref.subtitle,
                            badge: "Music",
                            isSelected: isPickerMode && selectedSound.id == ref.id,
                            isPreviewing: library.currentlyPreviewingID == ref.id,
                            onPreview: { library.togglePreview(for: ref) },
                            onSelect: { selectOrPreview(ref) }
                        )
                    }
                    .onDelete { offsets in
                        for idx in offsets {
                            library.deleteCustomSound(library.appleMusicFavorites[idx])
                        }
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
    }

    // MARK: - 3. Saved Online Sounds

    private var savedOnlineSoundsList: some View {
        Group {
            if library.downloadedSounds.isEmpty {
                VStack(spacing: 14) {
                    Spacer()
                    Image(systemName: "arrow.down.circle")
                        .font(.system(size: 48))
                        .foregroundColor(.secondary)
                    Text("ネットから保存した音源はまだありません")
                        .font(.headline)
                    Text("「ネット検索」タブから好きなアラーム音・自然音・音楽をダウンロード保存できます")
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 28)
                    Button("ネット音源を探しに行く") {
                        activeSegment = .online
                    }
                    .buttonStyle(.borderedProminent)
                    Spacer()
                }
            } else {
                List {
                    ForEach(library.downloadedSounds) { ref in
                        SoundRowItem(
                            title: ref.title,
                            subtitle: ref.subtitle,
                            badge: "オフライン保存済",
                            isSelected: isPickerMode && selectedSound.id == ref.id,
                            isPreviewing: library.currentlyPreviewingID == ref.id,
                            onPreview: { library.togglePreview(for: ref) },
                            onSelect: { selectOrPreview(ref) }
                        )
                    }
                    .onDelete { offsets in
                        for idx in offsets {
                            library.deleteCustomSound(library.downloadedSounds[idx])
                        }
                    }
                }
                .listStyle(.plain)
            }
        }
    }

    private func selectOrPreview(_ ref: SoundReference) {
        if isPickerMode {
            selectedSound = ref
            library.stopPreview()
            dismiss()
        } else {
            library.togglePreview(for: ref)
        }
    }

    private func handleFileImport(_ result: Result<[URL], Error>) {
        switch result {
        case .success(let urls):
            var lastAdded: SoundReference?
            for url in urls {
                if let ref = try? library.importLocalAudioFile(from: url) {
                    lastAdded = ref
                }
            }
            if let ref = lastAdded {
                if isPickerMode {
                    selectedSound = ref
                    dismiss()
                } else {
                    alertMessage = "\(urls.count)件の音楽ファイルを取り込みました！"
                }
            } else {
                alertMessage = "音声ファイルの取り込みに失敗しました。"
            }
        case .failure(let error):
            alertMessage = "読み込みエラー: \(error.localizedDescription)"
        }
    }
}

// MARK: - Reusable Sound Row

private struct SoundRowItem: View {
    let title: String
    let subtitle: String
    let badge: String
    let isSelected: Bool
    let isPreviewing: Bool
    let onPreview: () -> Void
    let onSelect: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Button(action: onPreview) {
                Image(systemName: isPreviewing ? "stop.circle.fill" : "play.circle.fill")
                    .font(.title2)
                    .foregroundColor(isPreviewing ? .red : .accentColor)
            }
            .buttonStyle(.plain)

            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(.primary)
                HStack(spacing: 6) {
                    Text(badge)
                        .font(.caption2.weight(.medium))
                        .foregroundColor(.accentColor)
                    Text(subtitle)
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .onTapGesture(perform: onSelect)

            if isSelected {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundColor(.green)
                    .font(.title3)
            }
        }
        .padding(.vertical, 4)
    }
}
