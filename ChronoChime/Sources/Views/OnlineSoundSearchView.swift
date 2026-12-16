import SwiftUI

struct OnlineSoundSearchView: View {
    @StateObject private var onlineService = OnlineSoundService()
    @ObservedObject var library: SoundLibraryManager

    let onDownloadedAndSelected: ((SoundReference) -> Void)?

    @State private var searchText: String = ""
    @State private var selectedProvider: OnlineSoundProvider? = nil
    @State private var showingDirectURLSheet = false
    @State private var directURLText = ""
    @State private var directTitleText = ""
    @State private var isDownloadingDirect = false
    @State private var statusAlertMessage: String?

    var body: some View {
        VStack(spacing: 0) {
            // Search Bar + Direct URL Button
            VStack(spacing: 10) {
                HStack(spacing: 8) {
                    HStack {
                        Image(systemName: "magnifyingglass")
                            .foregroundColor(.secondary)
                        TextField("英語/日本語で音源検索（例: bell, bird, piano）", text: $searchText)
                            .submitLabel(.search)
                            .onSubmit { triggerSearch() }
                        if !searchText.isEmpty {
                            Button {
                                searchText = ""
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .foregroundColor(.secondary)
                            }
                        }
                    }
                    .padding(10)
                    .background(Color(.secondarySystemBackground))
                    .clipShape(RoundedRectangle(cornerRadius: 12))

                    Button("検索") {
                        triggerSearch()
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(searchText.trimmingCharacters(in: .whitespaces).isEmpty || onlineService.isSearching)
                }

                // Provider Filter + Direct URL Import
                HStack {
                    Picker("検索元", selection: $selectedProvider) {
                        Text("すべて").tag(OnlineSoundProvider?.none)
                        Text("Archive.org").tag(OnlineSoundProvider?.some(.internetArchive))
                        Text("Wikimedia").tag(OnlineSoundProvider?.some(.wikimediaCommons))
                    }
                    .pickerStyle(.segmented)

                    Button {
                        showingDirectURLSheet = true
                    } label: {
                        Label("URL", systemImage: "link.badge.plus")
                            .font(.caption.weight(.semibold))
                    }
                    .buttonStyle(.bordered)
                }

                // Curated Alarm-Friendly Preset Chips
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(OnlineSoundPreset.curatedPresets) { preset in
                            Button {
                                searchText = preset.query
                                triggerSearch()
                            } label: {
                                HStack(spacing: 5) {
                                    Image(systemName: preset.icon)
                                        .font(.caption2)
                                    Text(preset.label)
                                        .font(.caption.weight(.semibold))
                                }
                                .padding(.horizontal, 11)
                                .padding(.vertical, 7)
                                .background(Color.accentColor.opacity(0.14))
                                .foregroundColor(.accentColor)
                                .clipShape(Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(Color(.systemBackground))

            Divider()

            // Search Results List
            if onlineService.isSearching {
                Spacer()
                VStack(spacing: 12) {
                    ProgressView()
                        .scaleEffect(1.2)
                    Text("ネット上のフリー音源を検索中...")
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                }
                Spacer()
            } else if onlineService.results.isEmpty {
                Spacer()
                VStack(spacing: 12) {
                    Image(systemName: "globe.asia.australia.fill")
                        .font(.system(size: 46))
                        .foregroundColor(.accentColor.opacity(0.75))
                    Text(onlineService.errorMessage ?? "上のジャンルボタンをタップするか、キーワード検索して大量の音源を探せます")
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 28)
                    Text("保存した音源は端末内にダウンロードされるため、就寝中にオフラインでも確実に鳴ります。")
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 32)
                }
                Spacer()
            } else {
                List(onlineService.results) { item in
                    HStack(spacing: 12) {
                        // Streaming Preview Button
                        Button {
                            library.toggleStreamPreview(id: item.id, url: item.downloadURL)
                        } label: {
                            Image(systemName: library.currentlyPreviewingID == item.id ? "stop.circle.fill" : "play.circle.fill")
                                .font(.title2)
                                .foregroundColor(.accentColor)
                        }
                        .buttonStyle(.plain)

                        VStack(alignment: .leading, spacing: 3) {
                            Text(item.title)
                                .font(.subheadline.weight(.semibold))
                                .lineLimit(2)

                            HStack(spacing: 6) {
                                Text(item.provider.shortBadge)
                                    .font(.caption2.weight(.bold))
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(Color.accentColor.opacity(0.15))
                                    .clipShape(Capsule())

                                Text(item.fileExtension.uppercased())
                                    .font(.caption2)
                                    .foregroundColor(.secondary)

                                if let dur = item.formattedDuration {
                                    Text("• \(dur)")
                                        .font(.caption2)
                                        .foregroundColor(.secondary)
                                }
                                if let size = item.formattedSize {
                                    Text("• \(size)")
                                        .font(.caption2)
                                        .foregroundColor(.secondary)
                                }
                            }
                        }

                        Spacer()

                        // Download & Save Offline Button
                        if onlineService.downloadingIDs.contains(item.id) {
                            ProgressView()
                        } else {
                            Button {
                                downloadItem(item)
                            } label: {
                                Image(systemName: "arrow.down.circle.fill")
                                    .font(.title2)
                                    .foregroundColor(.green)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.vertical, 4)
                }
                .listStyle(.plain)
            }
        }
        .sheet(isPresented: $showingDirectURLSheet) {
            directURLImportSheet
        }
        .alert("お知らせ", isPresented: Binding(
            get: { statusAlertMessage != nil },
            set: { if !$0 { statusAlertMessage = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(statusAlertMessage ?? "")
        }
        .onDisappear {
            library.stopPreview()
        }
    }

    private var directURLImportSheet: some View {
        NavigationStack {
            Form {
                Section("ネット上の音声URLを直接取り込み") {
                    TextField("https://example.com/alarm.mp3", text: $directURLText)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    TextField("表示名（任意）", text: $directTitleText)
                }
                Section {
                    Text("対応形式: MP3 / M4A / WAV / FLAC / AAC / AIFF\n端末内にダウンロード保存されるため、オフラインでも鳴動します。")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
            }
            .navigationTitle("URLから取り込み")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("閉じる") { showingDirectURLSheet = false }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if isDownloadingDirect {
                        ProgressView()
                    } else {
                        Button("保存") {
                            downloadDirectURL()
                        }
                        .disabled(directURLText.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                }
            }
        }
    }

    private func triggerSearch() {
        library.stopPreview()
        Task {
            await onlineService.search(query: searchText, providerFilter: selectedProvider)
        }
    }

    private func downloadItem(_ item: OnlineSoundResult) {
        library.stopPreview()
        Task {
            do {
                let saved = try await onlineService.downloadAndSave(item: item)
                if let callback = onDownloadedAndSelected {
                    callback(saved)
                } else {
                    statusAlertMessage = "「\(saved.title)」を端末に保存しました！「保存済み」タブやアラーム編集から選択できます。"
                }
            } catch {
                statusAlertMessage = "保存エラー: \(error.localizedDescription)"
            }
        }
    }

    private func downloadDirectURL() {
        isDownloadingDirect = true
        Task {
            defer { isDownloadingDirect = false }
            do {
                let saved = try await onlineService.downloadFromDirectURL(
                    urlString: directURLText,
                    customTitle: directTitleText
                )
                showingDirectURLSheet = false
                directURLText = ""
                directTitleText = ""
                if let callback = onDownloadedAndSelected {
                    callback(saved)
                } else {
                    statusAlertMessage = "「\(saved.title)」を保存しました！"
                }
            } catch {
                statusAlertMessage = error.localizedDescription
            }
        }
    }
}
