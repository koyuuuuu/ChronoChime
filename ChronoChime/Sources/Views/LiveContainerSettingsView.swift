import SwiftUI
import UIKit

struct LiveContainerSettingsView: View {
    @ObservedObject var scheduler: AlarmScheduler
    @ObservedObject var audioEngine: AlarmAudioEngine

    var body: some View {
        NavigationStack {
            List {
                // LiveContainer Lock & Silent Mode Self-Test
                Section {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Image(systemName: "bell.and.waves.left.and.right.fill")
                                .font(.title2)
                                .foregroundColor(.orange)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("ロック＆消音モード鳴動テスト")
                                    .font(.headline)
                                Text("ボタンを押してからiPhoneをロック＋消音ONにして5秒待つと、実際に鳴るか確認できます")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                        }

                        if let target = scheduler.testCountdownTarget {
                            TimelineView(.periodic(from: .now, by: 0.2)) { ctx in
                                let rem = max(0, Int(ceil(target.timeIntervalSince(ctx.date))))
                                HStack {
                                    Text("あと \(rem) 秒で鳴動します！今すぐロック＆消音にしてみてください")
                                        .font(.subheadline.weight(.bold))
                                        .foregroundColor(.orange)
                                    Spacer()
                                    Button("中止") {
                                        scheduler.cancelLockScreenTest()
                                    }
                                    .buttonStyle(.bordered)
                                }
                            }
                        } else {
                            Button {
                                scheduler.scheduleLockScreenTest(delaySeconds: 5)
                            } label: {
                                HStack {
                                    Spacer()
                                    Label("5秒後にテスト鳴動を開始", systemImage: "play.fill")
                                        .font(.headline)
                                    Spacer()
                                }
                                .padding(.vertical, 6)
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(.orange)
                        }
                    }
                    .padding(.vertical, 6)
                } header: {
                    Text("動作確認テスト")
                }

                // LiveContainer Diagnostic Status
                Section("出力先・スピーカー強制設定") {
                    Toggle(isOn: $audioEngine.forceBuiltInSpeaker) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("イヤホン接続時も本体スピーカーから強制鳴動")
                                .font(.subheadline.weight(.semibold))
                            Text("Bluetoothイヤホン・AirPods・有線イヤホン接続中でもiPhone本体から鳴らします（※録音は行いませんがiOS仕様上マイク権限が必要です）")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                    }

                    statusRow(
                        title: "現在の出力先",
                        value: audioEngine.currentRouteDescription,
                        ok: audioEngine.currentRouteDescription.contains("スピーカー")
                    )

                    statusRow(
                        title: "スピーカー強制ルート",
                        value: audioEngine.isUsingSpeakerForceRoute ? "有効 (.playAndRecord)" : (audioEngine.forceBuiltInSpeaker ? "待機開始時に有効化" : "OFF (.playback)"),
                        ok: audioEngine.isUsingSpeakerForceRoute || !audioEngine.forceBuiltInSpeaker
                    )
                }

                Section("LiveContainer オーディオ診断") {
                    statusRow(
                        title: "バックグラウンド待機（無音常駐）",
                        value: audioEngine.isKeepAliveActive ? "稼働中 (ロックOK)" : "停止中 (アラームONで自動開始)",
                        ok: audioEngine.isKeepAliveActive
                    )
                    statusRow(
                        title: "消音モード貫通",
                        value: "有効（マナーモード無視）",
                        ok: true
                    )
                    statusRow(
                        title: "Apple Musicホスト権限",
                        value: SoundLibraryManager.shared.isAppleMusicSupportedInHostBundle ? "利用可能" : "未設定（ファイル取込を使用）",
                        ok: SoundLibraryManager.shared.isAppleMusicSupportedInHostBundle
                    )

                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("バックアップ通知")
                                .font(.subheadline)
                            Text(scheduler.notificationStatusText)
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                        Spacer()
                        Button("許可を要求") {
                            scheduler.requestNotificationPermission()
                        }
                        .font(.caption.weight(.semibold))
                        .buttonStyle(.bordered)
                    }

                    if let err = audioEngine.lastAudioError {
                        Text("直近メッセージ: \(err)")
                            .font(.caption)
                            .foregroundColor(.red)
                    }
                }

                // Clock Display Preferences
                Section("アナログ時計・表示設定") {
                    Picker("文字盤テーマ", selection: Binding(
                        get: { scheduler.selectedTheme },
                        set: { scheduler.selectedTheme = $0 }
                    )) {
                        ForEach(ClockTheme.allCases) { theme in
                            Text(theme.displayName).tag(theme)
                        }
                    }

                    Picker("秒針の動き", selection: Binding(
                        get: { scheduler.secondHandStyle },
                        set: { scheduler.secondHandStyle = $0 }
                    )) {
                        ForEach(SecondHandStyle.allCases) { style in
                            Text(style.displayName).tag(style)
                        }
                    }

                    Toggle("時計画面表示中は自動ロックしない", isOn: $scheduler.keepScreenAwakeOnClock)
                        .onChange(of: scheduler.keepScreenAwakeOnClock) { newVal in
                            UIApplication.shared.isIdleTimerDisabled = newVal
                        }
                }

                // LiveContainer Reliability Guide
                Section("LiveContainerで確実に鳴らすコツ") {
                    tipItem(
                        icon: "1.circle.fill",
                        title: "就寝時はタスクキル（上にスワイプ終了）しない",
                        body: "アラームONのまま画面ロックまたはホーム画面に戻るだけでOKです。LiveContainerのバックグラウンド音声機能でロック中・消音中でも鳴動します。"
                    )
                    tipItem(
                        icon: "2.circle.fill",
                        title: "メディア音量を0にしない",
                        body: "消音スイッチ（マナーモード）は完全に無視して鳴りますが、iPhone本体の「メディア音量」が0だと無音になります。音量ボタンで調整してください。"
                    )
                    tipItem(
                        icon: "3.circle.fill",
                        title: "他アプリでLiveContainerを切り替えない",
                        body: "LiveContainerの標準モードでは同時に1アプリが動きます。寝る前にChronoChimeを起動した状態（またはMultitaskモード有効）にしてロックしてください。"
                    )
                }
            }
            .navigationTitle("LiveContainer & 設定")
            .onAppear {
                audioEngine.refreshAudioRouteInfo()
                scheduler.refreshNotificationPermissionStatus()
            }
        }
    }

    private func statusRow(title: String, value: String, ok: Bool) -> some View {
        HStack {
            Text(title)
                .font(.subheadline)
            Spacer()
            HStack(spacing: 5) {
                Circle()
                    .fill(ok ? Color.green : Color.orange)
                    .frame(width: 8, height: 8)
                Text(value)
                    .font(.caption.weight(.medium))
                    .foregroundColor(.secondary)
            }
        }
    }

    private func tipItem(icon: String, title: String, body: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: icon)
                .foregroundColor(.accentColor)
                .font(.headline)
                .padding(.top, 2)
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                Text(body)
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
        }
        .padding(.vertical, 3)
    }
}
