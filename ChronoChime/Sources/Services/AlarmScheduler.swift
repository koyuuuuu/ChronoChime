import Foundation
import UserNotifications
import SwiftUI

struct ActiveSnoozeState: Equatable {
    let alarmId: UUID
    let fireDate: Date
    let usedCount: Int
}

@MainActor
final class AlarmScheduler: ObservableObject {
    static let shared = AlarmScheduler()

    @Published var alarms: [AlarmItem] = [] {
        didSet {
            saveAlarms()
            syncKeepAliveAndBackupNotifications()
        }
    }

    @Published var ringingAlarm: AlarmItem?
    @Published var currentSnoozeCount: Int = 0
    @Published var activeSnooze: ActiveSnoozeState?
    @Published var testCountdownTarget: Date?
    @Published var notificationStatusText: String = "未確認"

    @AppStorage("selectedClockTheme") var selectedThemeRaw: String = ClockTheme.obsidianDark.rawValue
    @AppStorage("selectedSecondHandStyle") var secondHandStyleRaw: String = SecondHandStyle.sweep.rawValue
    @AppStorage("keepScreenAwakeOnClock") var keepScreenAwakeOnClock: Bool = false

    var selectedTheme: ClockTheme {
        get { ClockTheme(rawValue: selectedThemeRaw) ?? .obsidianDark }
        set { selectedThemeRaw = newValue.rawValue; objectWillChange.send() }
    }

    var secondHandStyle: SecondHandStyle {
        get { SecondHandStyle(rawValue: secondHandStyleRaw) ?? .sweep }
        set { secondHandStyleRaw = newValue.rawValue; objectWillChange.send() }
    }

    private let alarmsStorageKey = "chronochime_alarms_v1"
    private var tickTimer: Timer?
    private var lastTriggeredMinuteStamp: [UUID: String] = [:]
    private let audioEngine = AlarmAudioEngine.shared

    init() {
        loadAlarms()
        startMonitoringTimer()
        syncKeepAliveAndBackupNotifications()
        refreshNotificationPermissionStatus()
    }

    // MARK: - Next Alarm Info

    var nextScheduledEvent: (alarm: AlarmItem, date: Date, isSnooze: Bool)? {
        let now = Date()
        var best: (alarm: AlarmItem, date: Date, isSnooze: Bool)?

        if let snooze = activeSnooze,
           let alarm = alarms.first(where: { $0.id == snooze.alarmId }) {
            best = (alarm, snooze.fireDate, true)
        }

        for alarm in alarms where alarm.isEnabled {
            if let fireDate = alarm.nextFireDate(after: now) {
                if let existing = best {
                    if fireDate < existing.date {
                        best = (alarm, fireDate, false)
                    }
                } else {
                    best = (alarm, fireDate, false)
                }
            }
        }
        return best
    }

    var shouldStayAliveInBackground: Bool {
        ringingAlarm != nil || activeSnooze != nil || testCountdownTarget != nil || alarms.contains(where: { $0.isEnabled })
    }

    // MARK: - CRUD Operations

    func addAlarm(_ alarm: AlarmItem) {
        alarms.append(alarm)
        sortAlarms()
    }

    func updateAlarm(_ alarm: AlarmItem) {
        if let idx = alarms.firstIndex(where: { $0.id == alarm.id }) {
            alarms[idx] = alarm
            sortAlarms()
        }
    }

    func deleteAlarm(_ alarm: AlarmItem) {
        if activeSnooze?.alarmId == alarm.id {
            activeSnooze = nil
        }
        alarms.removeAll { $0.id == alarm.id }
    }

    func toggleAlarm(_ alarm: AlarmItem) {
        guard let idx = alarms.firstIndex(where: { $0.id == alarm.id }) else { return }
        alarms[idx].isEnabled.toggle()
        if !alarms[idx].isEnabled && activeSnooze?.alarmId == alarm.id {
            activeSnooze = nil
        }
    }

    private func sortAlarms() {
        alarms.sort { ($0.hour * 60 + $0.minute) < ($1.hour * 60 + $1.minute) }
    }

    // MARK: - Ringing, Snooze & Dismiss

    func triggerAlarm(_ alarm: AlarmItem, snoozeUsed: Int = 0) {
        SoundLibraryManager.shared.stopPreview()
        ringingAlarm = alarm
        currentSnoozeCount = snoozeUsed
        activeSnooze = nil

        audioEngine.startRinging(
            sound: alarm.sound,
            targetVolume: alarm.volume,
            fadeInSeconds: alarm.fadeInSeconds,
            vibrationEnabled: alarm.vibrationEnabled
        )

        // Disable one-shot alarms after firing (unless user hits snooze)
        if alarm.repeatDays.isEmpty, let idx = alarms.firstIndex(where: { $0.id == alarm.id }) {
            alarms[idx].isEnabled = false
        }
    }

    var canSnoozeCurrentAlarm: Bool {
        guard let alarm = ringingAlarm, alarm.snoozeEnabled else { return false }
        if alarm.maxSnoozeCount == 0 { return true }
        return currentSnoozeCount < alarm.maxSnoozeCount
    }

    func snoozeCurrentAlarm() {
        guard let alarm = ringingAlarm, canSnoozeCurrentAlarm else { return }
        let nextUsed = currentSnoozeCount + 1
        let nextDate = Date().addingTimeInterval(TimeInterval(alarm.snoozeMinutes * 60))

        ringingAlarm = nil
        activeSnooze = ActiveSnoozeState(alarmId: alarm.id, fireDate: nextDate, usedCount: nextUsed)
        audioEngine.stopRinging(resumeKeepAlive: true)
        syncKeepAliveAndBackupNotifications()
    }

    func dismissCurrentAlarm() {
        ringingAlarm = nil
        currentSnoozeCount = 0
        activeSnooze = nil
        audioEngine.stopRinging(resumeKeepAlive: shouldStayAliveInBackground)
        syncKeepAliveAndBackupNotifications()
    }

    // MARK: - 5-Second Lock & Silent Mode Test

    func scheduleLockScreenTest(delaySeconds: Int = 5) {
        let target = Date().addingTimeInterval(TimeInterval(delaySeconds))
        testCountdownTarget = target
        audioEngine.updateKeepAlive(shouldStayAlive: true)
    }

    func cancelLockScreenTest() {
        testCountdownTarget = nil
        audioEngine.updateKeepAlive(shouldStayAlive: shouldStayAliveInBackground)
    }

    // MARK: - High-Precision Wall-Clock Monitoring Loop

    private func startMonitoringTimer() {
        tickTimer?.invalidate()
        let timer = Timer(timeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.evaluateScheduleTick()
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        tickTimer = timer
    }

    func evaluateScheduleTick() {
        let now = Date()

        // 1. Check 5-second lock/silent test trigger
        if let testTarget = testCountdownTarget, now >= testTarget {
            testCountdownTarget = nil
            let sampleSound = alarms.first?.sound ?? .defaultAlarm
            let testAlarm = AlarmItem(
                hour: Calendar.current.component(.hour, from: now),
                minute: Calendar.current.component(.minute, from: now),
                label: "ロック・消音テスト鳴動",
                isEnabled: false,
                sound: sampleSound,
                snoozeEnabled: true,
                snoozeMinutes: 1,
                maxSnoozeCount: 1,
                fadeInSeconds: 0,
                vibrationEnabled: true,
                volume: 1.0,
                dismissMethod: .standard
            )
            triggerAlarm(testAlarm, snoozeUsed: 0)
            return
        }

        // Skip new triggers if already ringing
        if ringingAlarm != nil { return }

        // 2. Check active snooze
        if let snooze = activeSnooze, now >= snooze.fireDate {
            if let alarm = alarms.first(where: { $0.id == snooze.alarmId }) {
                triggerAlarm(alarm, snoozeUsed: snooze.usedCount)
                return
            } else {
                activeSnooze = nil
            }
        }

        // 3. Check enabled alarms against current wall-clock hour:minute
        let cal = Calendar.current
        let comps = cal.dateComponents([.year, .month, .day, .hour, .minute, .weekday], from: now)
        guard let hour = comps.hour, let minute = comps.minute, let weekdayInt = comps.weekday else { return }
        let stamp = "\(comps.year ?? 0)-\(comps.month ?? 0)-\(comps.day ?? 0)-\(hour)-\(minute)"

        for alarm in alarms where alarm.isEnabled {
            guard alarm.hour == hour && alarm.minute == minute else { continue }
            if !alarm.repeatDays.isEmpty {
                guard let wd = Weekday(rawValue: weekdayInt), alarm.repeatDays.contains(wd) else { continue }
            }
            if lastTriggeredMinuteStamp[alarm.id] == stamp { continue }

            lastTriggeredMinuteStamp[alarm.id] = stamp
            triggerAlarm(alarm, snoozeUsed: 0)
            return
        }
    }

    // MARK: - Persistence & Backup Local Notifications

    private func loadAlarms() {
        if let data = UserDefaults.standard.data(forKey: alarmsStorageKey),
           let decoded = try? JSONDecoder().decode([AlarmItem].self, from: data) {
            alarms = decoded
            return
        }
        // Provide a friendly starter alarm (OFF by default so it doesn't surprise the user)
        alarms = [
            AlarmItem(
                hour: 7,
                minute: 0,
                label: "おはよう",
                isEnabled: false,
                repeatDays: [.monday, .tuesday, .wednesday, .thursday, .friday],
                sound: .defaultAlarm,
                snoozeEnabled: true,
                snoozeMinutes: 5,
                maxSnoozeCount: 3,
                fadeInSeconds: 20,
                vibrationEnabled: true,
                volume: 0.95,
                dismissMethod: .longPress3s
            )
        ]
    }

    private func saveAlarms() {
        if let data = try? JSONEncoder().encode(alarms) {
            UserDefaults.standard.set(data, forKey: alarmsStorageKey)
        }
    }

    func syncKeepAliveAndBackupNotifications() {
        audioEngine.updateKeepAlive(shouldStayAlive: shouldStayAliveInBackground)
        scheduleBackupLocalNotifications()
    }

    func requestNotificationPermission() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { granted, _ in
            Task { @MainActor in
                self.notificationStatusText = granted ? "許可済み（バックアップ有効）" : "未許可（オーディオ常駐のみ）"
                if granted {
                    self.scheduleBackupLocalNotifications()
                }
            }
        }
    }

    func refreshNotificationPermissionStatus() {
        UNUserNotificationCenter.current().getNotificationSettings { settings in
            Task { @MainActor in
                switch settings.authorizationStatus {
                case .authorized, .provisional, .ephemeral:
                    self.notificationStatusText = "許可済み（バックアップ有効）"
                case .denied:
                    self.notificationStatusText = "拒否（オーディオ常駐で動作）"
                case .notDetermined:
                    self.notificationStatusText = "未設定（タップして許可可）"
                @unknown default:
                    self.notificationStatusText = "不明"
                }
            }
        }
    }

    /// Secondary backup local notifications (in case iOS Jetsam terminates LiveContainer)
    private func scheduleBackupLocalNotifications() {
        let center = UNUserNotificationCenter.current()
        center.removeAllPendingNotificationRequests()

        let sound = UNNotificationSound(named: UNNotificationSoundName("alarm_backup_notif.caf"))

        if let snooze = activeSnooze,
           let alarm = alarms.first(where: { $0.id == snooze.alarmId }) {
            let interval = max(1, snooze.fireDate.timeIntervalSinceNow)
            let content = UNMutableNotificationContent()
            content.title = "ChronoChime スヌーズ"
            content.body = "\(alarm.label.isEmpty ? "アラーム" : alarm.label) (\(alarm.timeString))"
            content.sound = sound
            if #available(iOS 15.0, *) {
                content.interruptionLevel = .timeSensitive
            }
            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: interval, repeats: false)
            let req = UNNotificationRequest(identifier: "snooze_\(alarm.id.uuidString)", content: content, trigger: trigger)
            center.add(req)
        }

        for alarm in alarms where alarm.isEnabled {
            guard let fireDate = alarm.nextFireDate() else { continue }
            let comps = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: fireDate)
            let content = UNMutableNotificationContent()
            content.title = "ChronoChime アラーム"
            content.body = "\(alarm.label.isEmpty ? "起床時間です" : alarm.label) (\(alarm.timeString))"
            content.sound = sound
            if #available(iOS 15.0, *) {
                content.interruptionLevel = .timeSensitive
            }
            let trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)
            let req = UNNotificationRequest(identifier: "alarm_\(alarm.id.uuidString)", content: content, trigger: trigger)
            center.add(req)
        }
    }
}
