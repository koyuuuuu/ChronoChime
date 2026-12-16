import SwiftUI

struct AnalogClockView: View {
    @ObservedObject var scheduler: AlarmScheduler
    @ObservedObject var audioEngine: AlarmAudioEngine

    @State private var showingNewAlarmSheet = false
    @State private var showingThemePicker = false

    private var theme: ClockTheme { scheduler.selectedTheme }

    var body: some View {
        ZStack {
            theme.screenBackground
                .ignoresSafeArea()

            VStack(spacing: 18) {
                topBar
                    .padding(.horizontal, 20)
                    .padding(.top, 8)

                Spacer(minLength: 4)

                // Live 60fps Analog Clock Dial
                TimelineView(.animation(minimumInterval: scheduler.secondHandStyle == .sweep ? 1.0 / 30.0 : 0.2)) { context in
                    let now = context.date
                    VStack(spacing: 18) {
                        AnalogClockDial(
                            date: now,
                            theme: theme,
                            secondHandStyle: scheduler.secondHandStyle,
                            nextAlarmDate: scheduler.nextScheduledEvent?.date
                        )
                        .frame(width: 292, height: 292)

                        // Subtle Digital Sub-Readout & Date
                        VStack(spacing: 4) {
                            Text(formattedDigitalTime(now))
                                .font(.system(size: 30, weight: .light, design: .rounded))
                                .monospacedDigit()
                                .foregroundColor(theme.primaryTextColor)

                            Text(formattedJapaneseDate(now))
                                .font(.subheadline)
                                .foregroundColor(theme.secondaryTextColor)
                        }
                    }
                }

                Spacer(minLength: 4)

                // Next Alarm Card
                nextAlarmCard
                    .padding(.horizontal, 20)

                // LiveContainer Background Status Pill + Quick Add
                HStack(spacing: 12) {
                    liveContainerStatusPill

                    Spacer()

                    Button {
                        showingNewAlarmSheet = true
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "plus")
                                .font(.headline.weight(.bold))
                            Text("アラーム追加")
                                .font(.subheadline.weight(.semibold))
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 11)
                        .background(theme.accentColor)
                        .foregroundColor(theme == .midnightNeon ? .black : .white)
                        .clipShape(Capsule())
                        .shadow(color: theme.accentColor.opacity(0.35), radius: 8, y: 3)
                    }
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 12)
            }
        }
        .sheet(isPresented: $showingNewAlarmSheet) {
            AlarmEditorView(scheduler: scheduler, existingAlarm: nil)
        }
        .sheet(isPresented: $showingThemePicker) {
            ThemePickerSheet(scheduler: scheduler)
                .presentationDetents([.medium])
        }
    }

    // MARK: - Top Bar

    private var topBar: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text("ChronoChime")
                    .font(.system(.title3, design: .rounded).weight(.bold))
                    .foregroundColor(theme.primaryTextColor)
                Text(theme.displayName)
                    .font(.caption)
                    .foregroundColor(theme.secondaryTextColor)
            }

            Spacer()

            // Quick Theme Switch Button
            Button {
                showingThemePicker = true
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "paintpalette.fill")
                    Text("文字盤")
                        .font(.caption.weight(.semibold))
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(theme.cardBackground)
                .foregroundColor(theme.primaryTextColor)
                .clipShape(Capsule())
            }
        }
    }

    // MARK: - Next Alarm Card

    private var nextAlarmCard: some View {
        Group {
            if let next = scheduler.nextScheduledEvent {
                HStack(spacing: 14) {
                    ZStack {
                        Circle()
                            .fill(theme.alarmHandColor.opacity(0.2))
                            .frame(width: 44, height: 44)
                        Image(systemName: next.isSnooze ? "zzz" : "alarm.fill")
                            .font(.title3)
                            .foregroundColor(theme.alarmHandColor)
                    }

                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            Text(next.isSnooze ? "スヌーズ待機中" : "次のアラーム")
                                .font(.caption.weight(.semibold))
                                .foregroundColor(theme.alarmHandColor)
                            if !next.alarm.label.isEmpty {
                                Text("・\(next.alarm.label)")
                                    .font(.caption)
                                    .foregroundColor(theme.secondaryTextColor)
                                    .lineLimit(1)
                            }
                        }

                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Text(formattedHourMinute(next.date))
                                .font(.system(.title2, design: .rounded).weight(.bold))
                                .monospacedDigit()
                                .foregroundColor(theme.primaryTextColor)

                            Text(countdownString(to: next.date))
                                .font(.caption.weight(.medium))
                                .foregroundColor(theme.secondaryTextColor)
                        }

                        Text("♪ \(next.alarm.sound.title)  •  スヌーズ \(next.alarm.snoozeMinutes)分")
                            .font(.caption2)
                            .foregroundColor(theme.secondaryTextColor)
                            .lineLimit(1)
                    }

                    Spacer()
                }
                .padding(14)
                .background(theme.cardBackground)
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            } else {
                HStack(spacing: 12) {
                    Image(systemName: "moon.zzz.fill")
                        .font(.title3)
                        .foregroundColor(theme.secondaryTextColor)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("セット中のアラームはありません")
                            .font(.subheadline.weight(.semibold))
                            .foregroundColor(theme.primaryTextColor)
                        Text("アラームをONにすると消音・ロック待機が自動開始されます")
                            .font(.caption2)
                            .foregroundColor(theme.secondaryTextColor)
                    }
                    Spacer()
                }
                .padding(14)
                .background(theme.cardBackground)
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            }
        }
    }

    private var liveContainerStatusPill: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(audioEngine.isKeepAliveActive ? Color.green : Color.gray.opacity(0.6))
                .frame(width: 8, height: 8)
            Text(audioEngine.isKeepAliveActive ? "ロック・消音待機中" : "待機停止")
                .font(.caption.weight(.medium))
                .foregroundColor(theme.primaryTextColor)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(theme.cardBackground)
        .clipShape(Capsule())
    }

    // MARK: - Formatting Helpers

    private func formattedDigitalTime(_ date: Date) -> String {
        let df = DateFormatter()
        df.dateFormat = "HH:mm:ss"
        return df.string(from: date)
    }

    private func formattedHourMinute(_ date: Date) -> String {
        let df = DateFormatter()
        df.dateFormat = "HH:mm"
        return df.string(from: date)
    }

    private func formattedJapaneseDate(_ date: Date) -> String {
        let df = DateFormatter()
        df.locale = Locale(identifier: "ja_JP")
        df.dateFormat = "M月d日 (E)"
        return df.string(from: date)
    }

    private func countdownString(to target: Date) -> String {
        let diff = max(0, Int(target.timeIntervalSinceNow))
        let hours = diff / 3600
        let mins = (diff % 3600) / 60
        if hours > 0 {
            return "あと \(hours)時間\(mins)分"
        }
        if mins > 0 {
            return "あと \(mins)分"
        }
        return "まもなく鳴動"
    }
}

// MARK: - High-Precision Analog Clock Dial Canvas

struct AnalogClockDial: View {
    let date: Date
    let theme: ClockTheme
    let secondHandStyle: SecondHandStyle
    let nextAlarmDate: Date?

    private let romanNumerals = ["XII", "I", "II", "III", "IV", "V", "VI", "VII", "VIII", "IX", "X", "XI"]

    var body: some View {
        GeometryReader { geo in
            let size = min(geo.size.width, geo.size.height)
            let radius = size / 2
            let center = CGPoint(x: geo.size.width / 2, y: geo.size.height / 2)

            let cal = Calendar.current
            let comps = cal.dateComponents([.hour, .minute, .second, .nanosecond], from: date)
            let rawSeconds = Double(comps.second ?? 0) + (secondHandStyle == .sweep ? Double(comps.nanosecond ?? 0) / 1_000_000_000.0 : 0)
            let minutes = Double(comps.minute ?? 0) + rawSeconds / 60.0
            let hours = Double((comps.hour ?? 0) % 12) + minutes / 60.0

            ZStack {
                // Classic Twin-Bell Decorative Ears for Classic Theme
                if theme.showsTwinBellEars {
                    twinBellDecor(radius: radius)
                }

                // Outer Shadow & Bezel
                Circle()
                    .fill(theme.dialFill)
                    .overlay(
                        Circle()
                            .strokeBorder(
                                LinearGradient(
                                    colors: [theme.bezelColor, theme.bezelColor.opacity(0.55), theme.bezelColor],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                ),
                                lineWidth: theme == .swissMinimal ? 5 : 8
                            )
                    )
                    .shadow(
                        color: theme.showsGlow ? theme.bezelColor.opacity(0.55) : Color.black.opacity(0.38),
                        radius: theme.showsGlow ? 20 : 14,
                        y: theme.showsGlow ? 0 : 8
                    )

                // 60 Minute/Hour Tick Marks
                ForEach(0..<60, id: \.self) { tick in
                    let isHour = tick % 5 == 0
                    Capsule()
                        .fill(isHour ? theme.majorTickColor : theme.minorTickColor)
                        .frame(
                            width: isHour ? (theme == .swissMinimal ? 4 : 3.2) : 1.4,
                            height: isHour ? (theme == .swissMinimal ? 18 : 14) : 6.5
                        )
                        .offset(y: -(radius - 20))
                        .rotationEffect(.degrees(Double(tick) * 6))
                }

                // Hour Numerals (12 / 3 / 6 / 9 or all 12)
                ForEach(0..<12, id: \.self) { idx in
                    let angle = Double(idx) * 30.0 * .pi / 180.0 - .pi / 2
                    let numRadius = radius - 42
                    let label: String = {
                        if theme.usesRomanNumerals { return romanNumerals[idx] }
                        return idx == 0 ? "12" : "\(idx)"
                    }()

                    if theme != .swissMinimal || idx % 3 == 0 {
                        Text(label)
                            .font(.system(
                                size: theme.usesRomanNumerals ? 14 : (idx % 3 == 0 ? 18 : 14),
                                weight: idx % 3 == 0 ? .bold : .medium,
                                design: theme.usesRomanNumerals ? .serif : .rounded
                            ))
                            .foregroundColor(theme.numeralColor)
                            .position(
                                x: center.x + CGFloat(cos(angle)) * numRadius,
                                y: center.y + CGFloat(sin(angle)) * numRadius
                            )
                    }
                }

                // Next Alarm Indicator Hand (Amber/Accent Arrow Hand)
                if let alarmDate = nextAlarmDate {
                    let ac = cal.dateComponents([.hour, .minute], from: alarmDate)
                    let alarmHours = Double((ac.hour ?? 0) % 12) + Double(ac.minute ?? 0) / 60.0
                    VStack(spacing: 0) {
                        Image(systemName: "arrowtriangle.up.fill")
                            .font(.system(size: 9))
                            .foregroundColor(theme.alarmHandColor)
                        Rectangle()
                            .fill(theme.alarmHandColor.opacity(0.88))
                            .frame(width: 2.2, height: radius * 0.50)
                    }
                    .offset(y: -(radius * 0.27))
                    .rotationEffect(.degrees(alarmHours * 30))
                }

                // Hour Hand
                Capsule()
                    .fill(theme.hourHandColor)
                    .frame(width: 7.5, height: radius * 0.56)
                    .offset(y: -(radius * 0.21))
                    .rotationEffect(.degrees(hours * 30))
                    .shadow(color: theme.showsGlow ? theme.hourHandColor.opacity(0.75) : Color.black.opacity(0.3), radius: theme.showsGlow ? 8 : 3, y: 2)

                // Minute Hand
                Capsule()
                    .fill(theme.minuteHandColor)
                    .frame(width: 5, height: radius * 0.78)
                    .offset(y: -(radius * 0.31))
                    .rotationEffect(.degrees(minutes * 6))
                    .shadow(color: theme.showsGlow ? theme.minuteHandColor.opacity(0.75) : Color.black.opacity(0.28), radius: theme.showsGlow ? 8 : 3, y: 2)

                // Second Hand (with classic counterweight tail)
                ZStack {
                    Capsule()
                        .fill(theme.secondHandColor)
                        .frame(width: 2.2, height: radius * 0.90)
                        .offset(y: -(radius * 0.29))
                    if theme == .swissMinimal {
                        Circle()
                            .fill(theme.secondHandColor)
                            .frame(width: 11, height: 11)
                            .offset(y: -(radius * 0.62))
                    }
                }
                .rotationEffect(.degrees(rawSeconds * 6))

                // Center Pivot Cap
                Circle()
                    .fill(theme.bezelColor)
                    .frame(width: 15, height: 15)
                Circle()
                    .fill(theme.dialFill)
                    .frame(width: 6, height: 6)
            }
        }
    }

    private func twinBellDecor(radius: CGFloat) -> some View {
        ZStack {
            // Left bell ear
            Capsule()
                .fill(theme.bezelColor)
                .frame(width: 58, height: 26)
                .offset(y: -(radius + 10))
                .rotationEffect(.degrees(-34))
            // Right bell ear
            Capsule()
                .fill(theme.bezelColor)
                .frame(width: 58, height: 26)
                .offset(y: -(radius + 10))
                .rotationEffect(.degrees(34))
            // Top hammer knob
            Circle()
                .fill(theme.bezelColor)
                .frame(width: 16, height: 16)
                .offset(y: -(radius + 14))
        }
    }
}

// MARK: - Theme Picker Sheet

struct ThemePickerSheet: View {
    @ObservedObject var scheduler: AlarmScheduler
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section("アナログ時計の文字盤テーマ") {
                    ForEach(ClockTheme.allCases) { theme in
                        Button {
                            scheduler.selectedTheme = theme
                        } label: {
                            HStack(spacing: 14) {
                                Circle()
                                    .fill(theme.dialFill)
                                    .overlay(Circle().strokeBorder(theme.bezelColor, lineWidth: 3))
                                    .frame(width: 34, height: 34)

                                VStack(alignment: .leading, spacing: 2) {
                                    Text(theme.displayName)
                                        .font(.headline)
                                        .foregroundColor(.primary)
                                    Text(theme.subtitle)
                                        .font(.caption)
                                        .foregroundColor(.secondary)
                                }
                                Spacer()
                                if scheduler.selectedTheme == theme {
                                    Image(systemName: "checkmark.circle.fill")
                                        .foregroundColor(.accentColor)
                                        .font(.title3)
                                }
                            }
                            .padding(.vertical, 4)
                        }
                    }
                }

                Section("秒針の動き") {
                    Picker("秒針スタイル", selection: Binding(
                        get: { scheduler.secondHandStyle },
                        set: { scheduler.secondHandStyle = $0 }
                    )) {
                        ForEach(SecondHandStyle.allCases) { style in
                            Text(style.displayName).tag(style)
                        }
                    }
                    .pickerStyle(.segmented)
                }
            }
            .navigationTitle("時計デザイン設定")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完了") { dismiss() }
                }
            }
        }
    }
}
