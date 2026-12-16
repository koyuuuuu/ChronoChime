import SwiftUI

struct AlarmEditorView: View {
    @ObservedObject var scheduler: AlarmScheduler
    let existingAlarm: AlarmItem?
    @Environment(\.dismiss) private var dismiss

    @State private var selectedDate: Date
    @State private var label: String
    @State private var repeatDays: Set<Weekday>
    @State private var sound: SoundReference
    @State private var snoozeEnabled: Bool
    @State private var snoozeMinutes: Int
    @State private var maxSnoozeCount: Int
    @State private var fadeInSeconds: Int
    @State private var vibrationEnabled: Bool
    @State private var volume: Float
    @State private var dismissMethod: DismissMethod

    @State private var showingSoundBrowser = false

    init(scheduler: AlarmScheduler, existingAlarm: AlarmItem?) {
        self.scheduler = scheduler
        self.existingAlarm = existingAlarm

        let item = existingAlarm ?? AlarmItem()
        var comps = Calendar.current.dateComponents([.year, .month, .day], from: Date())
        comps.hour = item.hour
        comps.minute = item.minute
        let date = Calendar.current.date(from: comps) ?? Date()

        _selectedDate = State(initialValue: date)
        _label = State(initialValue: item.label)
        _repeatDays = State(initialValue: item.repeatDays)
        _sound = State(initialValue: item.sound)
        _snoozeEnabled = State(initialValue: item.snoozeEnabled)
        _snoozeMinutes = State(initialValue: max(1, min(60, item.snoozeMinutes)))
        _maxSnoozeCount = State(initialValue: item.maxSnoozeCount)
        _fadeInSeconds = State(initialValue: item.fadeInSeconds)
        _vibrationEnabled = State(initialValue: item.vibrationEnabled)
        _volume = State(initialValue: item.volume)
        _dismissMethod = State(initialValue: item.dismissMethod)
    }

    var body: some View {
        NavigationStack {
            Form {
                // Time Wheel
                Section {
                    DatePicker("時刻", selection: $selectedDate, displayedComponents: .hourAndMinute)
                        .datePickerStyle(.wheel)
                        .labelsHidden()
                        .frame(maxWidth: .infinity)
                }

                // Label & Repeat
                Section("基本設定") {
                    TextField("ラベル（例: 出勤、学校、昼寝）", text: $label)

                    VStack(alignment: .leading, spacing: 10) {
                        Text("繰り返し曜日")
                            .font(.subheadline)
                            .foregroundColor(.secondary)

                        HStack(spacing: 6) {
                            ForEach(Weekday.weekdaysOrder) { day in
                                let active = repeatDays.contains(day)
                                Button {
                                    if active { repeatDays.remove(day) }
                                    else { repeatDays.insert(day) }
                                } label: {
                                    Text(day.shortLabel)
                                        .font(.subheadline.weight(.semibold))
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 8)
                                        .background(active ? Color.accentColor : Color.secondary.opacity(0.15))
                                        .foregroundColor(active ? .white : .primary)
                                        .clipShape(Circle())
                                }
                                .buttonStyle(.plain)
                            }
                        }

                        HStack(spacing: 8) {
                            quickRepeatButton("平日", days: [.monday, .tuesday, .wednesday, .thursday, .friday])
                            quickRepeatButton("毎日", days: Set(Weekday.allCases))
                            quickRepeatButton("1回のみ", days: [])
                        }
                    }
                    .padding(.vertical, 4)
                }

                // Sound Selection
                Section("アラーム音（内蔵42種・ネット音源・ライブラリ曲）") {
                    Button {
                        showingSoundBrowser = true
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: sound.systemImage)
                                .font(.title3)
                                .foregroundColor(.accentColor)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(sound.title)
                                    .font(.headline)
                                    .foregroundColor(.primary)
                                Text("\(sound.badgeText) • \(sound.subtitle)")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                        .padding(.vertical, 4)
                    }
                }

                // Snooze Settings (Minute-by-minute 1-60 min + Snooze Limit)
                Section("スヌーズ設定（分単位）") {
                    Toggle("スヌーズを有効にする", isOn: $snoozeEnabled)

                    if snoozeEnabled {
                        Stepper(value: $snoozeMinutes, in: 1...60) {
                            HStack {
                                Text("スヌーズ間隔")
                                Spacer()
                                Text("\(snoozeMinutes) 分")
                                    .font(.headline)
                                    .foregroundColor(.accentColor)
                                    .monospacedDigit()
                            }
                        }

                        // Quick minute presets
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach([1, 3, 5, 7, 9, 10, 15, 20, 30], id: \.self) { m in
                                    Button("\(m)分") {
                                        snoozeMinutes = m
                                    }
                                    .font(.caption.weight(.semibold))
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 6)
                                    .background(snoozeMinutes == m ? Color.accentColor : Color.secondary.opacity(0.15))
                                    .foregroundColor(snoozeMinutes == m ? .white : .primary)
                                    .clipShape(Capsule())
                                    .buttonStyle(.plain)
                                }
                            }
                            .padding(.vertical, 2)
                        }

                        Picker("スヌーズ回数制限", selection: $maxSnoozeCount) {
                            Text("無制限").tag(0)
                            Text("1回まで").tag(1)
                            Text("2回まで").tag(2)
                            Text("3回まで").tag(3)
                            Text("5回まで").tag(5)
                        }
                    }
                }

                // Wake-up Reliability & Audio Options
                Section("確実に起きるオプション・音量") {
                    Picker("解除方法", selection: $dismissMethod) {
                        ForEach(DismissMethod.allCases) { method in
                            Text(method.displayName).tag(method)
                        }
                    }

                    Text(dismissMethod.description)
                        .font(.caption)
                        .foregroundColor(.secondary)

                    Picker("音量フェードイン", selection: $fadeInSeconds) {
                        Text("なし（最初から最大）").tag(0)
                        Text("10秒かけて徐々に大きく").tag(10)
                        Text("20秒かけて徐々に大きく").tag(20)
                        Text("30秒かけて徐々に大きく").tag(30)
                        Text("60秒かけて徐々に大きく").tag(60)
                    }

                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("アラーム音量")
                            Spacer()
                            Text("\(Int(volume * 100))%")
                                .font(.caption.weight(.semibold))
                                .foregroundColor(.secondary)
                        }
                        Slider(value: $volume, in: 0.2...1.0, step: 0.05)
                    }

                    Toggle("バイブレーション連動", isOn: $vibrationEnabled)
                }

                if let existing = existingAlarm {
                    Section {
                        Button(role: .destructive) {
                            scheduler.deleteAlarm(existing)
                            dismiss()
                        } label: {
                            HStack {
                                Spacer()
                                Text("このアラームを削除")
                                Spacer()
                            }
                        }
                    }
                }
            }
            .navigationTitle(existingAlarm == nil ? "新しいアラーム" : "アラーム編集")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("キャンセル") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") { saveAndClose() }
                        .fontWeight(.bold)
                }
            }
            .sheet(isPresented: $showingSoundBrowser) {
                SoundBrowserView(selectedSound: $sound, isPickerMode: true)
            }
        }
    }

    private func quickRepeatButton(_ title: String, days: Set<Weekday>) -> some View {
        Button(title) {
            repeatDays = days
        }
        .font(.caption)
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(repeatDays == days ? Color.accentColor.opacity(0.2) : Color.secondary.opacity(0.12))
        .foregroundColor(repeatDays == days ? .accentColor : .primary)
        .clipShape(Capsule())
        .buttonStyle(.plain)
    }

    private func saveAndClose() {
        let comps = Calendar.current.dateComponents([.hour, .minute], from: selectedDate)
        let hour = comps.hour ?? 7
        let minute = comps.minute ?? 0

        if var updated = existingAlarm {
            updated.hour = hour
            updated.minute = minute
            updated.label = label
            updated.repeatDays = repeatDays
            updated.sound = sound
            updated.snoozeEnabled = snoozeEnabled
            updated.snoozeMinutes = snoozeMinutes
            updated.maxSnoozeCount = maxSnoozeCount
            updated.fadeInSeconds = fadeInSeconds
            updated.vibrationEnabled = vibrationEnabled
            updated.volume = volume
            updated.dismissMethod = dismissMethod
            updated.isEnabled = true
            scheduler.updateAlarm(updated)
        } else {
            let newAlarm = AlarmItem(
                hour: hour,
                minute: minute,
                label: label,
                isEnabled: true,
                repeatDays: repeatDays,
                sound: sound,
                snoozeEnabled: snoozeEnabled,
                snoozeMinutes: snoozeMinutes,
                maxSnoozeCount: maxSnoozeCount,
                fadeInSeconds: fadeInSeconds,
                vibrationEnabled: vibrationEnabled,
                volume: volume,
                dismissMethod: dismissMethod
            )
            scheduler.addAlarm(newAlarm)
        }
        dismiss()
    }
}
