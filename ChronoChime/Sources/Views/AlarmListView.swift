import SwiftUI

struct AlarmListView: View {
    @ObservedObject var scheduler: AlarmScheduler
    @State private var editingAlarm: AlarmItem?
    @State private var showingNewAlarm = false

    var body: some View {
        NavigationStack {
            Group {
                if scheduler.alarms.isEmpty {
                    VStack(spacing: 16) {
                        Image(systemName: "alarm")
                            .font(.system(size: 56))
                            .foregroundColor(.secondary)
                        Text("アラームがありません")
                            .font(.headline)
                        Text("右上の「＋」から新しいアラームを作成できます")
                            .font(.subheadline)
                            .foregroundColor(.secondary)
                        Button {
                            showingNewAlarm = true
                        } label: {
                            Label("最初のアラームを作成", systemImage: "plus")
                                .padding(.horizontal, 18)
                                .padding(.vertical, 10)
                        }
                        .buttonStyle(.borderedProminent)
                    }
                    .padding()
                } else {
                    List {
                        ForEach(scheduler.alarms) { alarm in
                            AlarmRowCard(
                                alarm: alarm,
                                onToggle: { scheduler.toggleAlarm(alarm) },
                                onTap: { editingAlarm = alarm }
                            )
                            .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
                        }
                        .onDelete { offsets in
                            for idx in offsets {
                                scheduler.deleteAlarm(scheduler.alarms[idx])
                            }
                        }
                    }
                    .listStyle(.insetGrouped)
                }
            }
            .navigationTitle("アラーム")
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        showingNewAlarm = true
                    } label: {
                        Image(systemName: "plus.circle.fill")
                            .font(.title3)
                    }
                }
            }
            .sheet(isPresented: $showingNewAlarm) {
                AlarmEditorView(scheduler: scheduler, existingAlarm: nil)
            }
            .sheet(item: $editingAlarm) { alarm in
                AlarmEditorView(scheduler: scheduler, existingAlarm: alarm)
            }
        }
    }
}

private struct AlarmRowCard: View {
    let alarm: AlarmItem
    let onToggle: () -> Void
    let onTap: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(alarm.timeString)
                        .font(.system(size: 38, weight: .light, design: .rounded))
                        .monospacedDigit()
                        .foregroundColor(alarm.isEnabled ? .primary : .secondary)

                    if !alarm.label.isEmpty {
                        Text(alarm.label)
                            .font(.subheadline.weight(.medium))
                            .foregroundColor(alarm.isEnabled ? .primary : .secondary)
                            .lineLimit(1)
                    }
                }

                HStack(spacing: 6) {
                    BadgeTag(text: alarm.repeatSummary, icon: "repeat")
                    BadgeTag(text: alarm.snoozeSummary, icon: "zzz")
                    if alarm.dismissMethod != .standard {
                        BadgeTag(text: alarm.dismissMethod.shortBadge, icon: "lock.open.fill")
                    }
                }

                HStack(spacing: 5) {
                    Image(systemName: alarm.sound.systemImage)
                        .font(.caption2)
                        .foregroundColor(.accentColor)
                    Text(alarm.sound.title)
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                    if alarm.fadeInSeconds > 0 {
                        Text("• フェードイン\(alarm.fadeInSeconds)秒")
                            .font(.caption2)
                            .foregroundColor(.secondary)
                    }
                }
            }
            .contentShape(Rectangle())
            .onTapGesture(perform: onTap)

            Spacer()

            Toggle("", isOn: Binding(
                get: { alarm.isEnabled },
                set: { _ in onToggle() }
            ))
            .labelsHidden()
        }
        .padding(.vertical, 4)
    }
}

private struct BadgeTag: View {
    let text: String
    let icon: String

    var body: some View {
        HStack(spacing: 3) {
            Image(systemName: icon)
                .font(.system(size: 9))
            Text(text)
                .font(.caption2.weight(.medium))
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 3)
        .background(Color.secondary.opacity(0.14))
        .clipShape(Capsule())
    }
}
