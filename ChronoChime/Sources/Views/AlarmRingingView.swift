import SwiftUI

struct AlarmRingingView: View {
    @ObservedObject var scheduler: AlarmScheduler
    let alarm: AlarmItem

    @State private var pulse = false
    @State private var holdProgress: CGFloat = 0.0
    @State private var isHolding = false
    @State private var holdTimer: Timer?

    // Math challenge state
    @State private var mathA: Int = 0
    @State private var mathB: Int = 0
    @State private var mathIsMultiply: Bool = false
    @State private var mathAnswerInput: String = ""
    @State private var mathSolvedCount: Int = 0
    @State private var mathWrongShake: Bool = false

    private var requiredMathCount: Int {
        switch alarm.dismissMethod {
        case .mathEasy: return 1
        case .mathMedium: return 3
        default: return 0
        }
    }

    private var requiredHoldSeconds: Double {
        switch alarm.dismissMethod {
        case .longPress3s: return 3.0
        case .longPress5s: return 5.0
        default: return 0
        }
    }

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [
                    Color(red: 0.08, green: 0.05, blue: 0.14),
                    Color(red: 0.22, green: 0.07, blue: 0.12),
                    Color(red: 0.05, green: 0.06, blue: 0.11)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            .ignoresSafeArea()

            VStack(spacing: 22) {
                Spacer(minLength: 12)

                // Pulsing Bell Badge & Live Time
                ZStack {
                    Circle()
                        .fill(Color.orange.opacity(pulse ? 0.28 : 0.08))
                        .frame(width: pulse ? 140 : 100, height: pulse ? 140 : 100)
                        .animation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true), value: pulse)

                    Image(systemName: "bell.and.waves.left.and.right.fill")
                        .font(.system(size: 46))
                        .foregroundColor(.orange)
                }

                TimelineView(.periodic(from: .now, by: 1)) { ctx in
                    Text(formattedCurrentTime(ctx.date))
                        .font(.system(size: 62, weight: .thin, design: .rounded))
                        .monospacedDigit()
                        .foregroundColor(.white)
                }

                VStack(spacing: 6) {
                    Text(alarm.label.isEmpty ? "アラーム" : alarm.label)
                        .font(.title2.weight(.bold))
                        .foregroundColor(.white)
                    Text("♪ \(alarm.sound.title)")
                        .font(.subheadline)
                        .foregroundColor(.white.opacity(0.75))
                }

                Spacer()

                // Snooze Button (respecting maxSnoozeCount)
                if alarm.snoozeEnabled {
                    if scheduler.canSnoozeCurrentAlarm {
                        Button {
                            scheduler.snoozeCurrentAlarm()
                        } label: {
                            VStack(spacing: 4) {
                                HStack(spacing: 8) {
                                    Image(systemName: "zzz")
                                    Text("\(alarm.snoozeMinutes)分スヌーズ")
                                        .font(.title3.weight(.bold))
                                }
                                if alarm.maxSnoozeCount > 0 {
                                    Text("残り \(alarm.maxSnoozeCount - scheduler.currentSnoozeCount) 回")
                                        .font(.caption)
                                        .opacity(0.85)
                                }
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 16)
                            .background(Color.orange)
                            .foregroundColor(.black)
                            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                        }
                        .padding(.horizontal, 28)
                    } else {
                        Text("スヌーズ上限（\(alarm.maxSnoozeCount)回）に達しました！起きて解除してください")
                            .font(.caption.weight(.semibold))
                            .foregroundColor(.yellow)
                            .padding(.horizontal, 20)
                            .multilineTextAlignment(.center)
                    }
                }

                // Dismiss Area based on DismissMethod
                dismissControlSection
                    .padding(.horizontal, 28)
                    .padding(.bottom, 28)
            }
        }
        .onAppear {
            pulse = true
            if requiredMathCount > 0 {
                generateNextMathProblem()
            }
        }
        .onDisappear {
            holdTimer?.invalidate()
        }
    }

    // MARK: - Dismiss Controls

    @ViewBuilder
    private var dismissControlSection: some View {
        switch alarm.dismissMethod {
        case .standard:
            Button {
                scheduler.dismissCurrentAlarm()
            } label: {
                Text("アラームを停止")
                    .font(.headline.weight(.bold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 18)
                    .background(Color.white.opacity(0.18))
                    .foregroundColor(.white)
                    .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
            }

        case .longPress3s, .longPress5s:
            VStack(spacing: 10) {
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .fill(Color.white.opacity(0.16))
                        .frame(height: 64)

                    GeometryReader { geo in
                        RoundedRectangle(cornerRadius: 20, style: .continuous)
                            .fill(Color.green.opacity(0.85))
                            .frame(width: geo.size.width * holdProgress, height: 64)
                    }
                    .frame(height: 64)

                    HStack {
                        Spacer()
                        Image(systemName: "hand.tap.fill")
                        Text("\(Int(requiredHoldSeconds))秒間長押しして停止")
                            .font(.headline.weight(.bold))
                        Spacer()
                    }
                    .foregroundColor(.white)
                }
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { _ in
                            if !isHolding { startHoldProgress() }
                        }
                        .onEnded { _ in
                            cancelHoldProgress()
                        }
                )

                Text("指を離すとリセットされます")
                    .font(.caption2)
                    .foregroundColor(.white.opacity(0.65))
            }

        case .mathEasy, .mathMedium:
            VStack(spacing: 12) {
                Text("計算を解いて停止 (\(mathSolvedCount + 1) / \(requiredMathCount)問目)")
                    .font(.caption.weight(.semibold))
                    .foregroundColor(.white.opacity(0.8))

                Text(mathIsMultiply ? "\(mathA) × \(mathB) = ?" : "\(mathA) + \(mathB) = ?")
                    .font(.system(size: 36, weight: .bold, design: .rounded))
                    .foregroundColor(.white)

                HStack(spacing: 10) {
                    TextField("答えを入力", text: $mathAnswerInput)
                        .keyboardType(.numberPad)
                        .font(.title2.weight(.bold))
                        .multilineTextAlignment(.center)
                        .padding(.vertical, 12)
                        .background(Color.white)
                        .foregroundColor(.black)
                        .clipShape(RoundedRectangle(cornerRadius: 14))

                    Button("決定") {
                        checkMathAnswer()
                    }
                    .font(.headline.weight(.bold))
                    .padding(.horizontal, 22)
                    .padding(.vertical, 14)
                    .background(Color.green)
                    .foregroundColor(.white)
                    .clipShape(RoundedRectangle(cornerRadius: 14))
                }
                .offset(x: mathWrongShake ? -8 : 0)

                if mathWrongShake {
                    Text("不正解！もう一度計算してみてください")
                        .font(.caption)
                        .foregroundColor(.red)
                }
            }
            .padding(16)
            .background(Color.white.opacity(0.12))
            .clipShape(RoundedRectangle(cornerRadius: 20))
        }
    }

    // MARK: - Long Press Logic

    private func startHoldProgress() {
        isHolding = true
        holdProgress = 0
        holdTimer?.invalidate()
        let interval = 0.04
        holdTimer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { _ in
            Task { @MainActor in
                holdProgress += CGFloat(interval / requiredHoldSeconds)
                if holdProgress >= 1.0 {
                    holdTimer?.invalidate()
                    holdTimer = nil
                    isHolding = false
                    scheduler.dismissCurrentAlarm()
                }
            }
        }
    }

    private func cancelHoldProgress() {
        isHolding = false
        holdTimer?.invalidate()
        withAnimation(.easeOut(duration: 0.2)) {
            holdProgress = 0
        }
    }

    // MARK: - Math Logic

    private func generateNextMathProblem() {
        mathAnswerInput = ""
        mathWrongShake = false
        if alarm.dismissMethod == .mathMedium && Bool.random() {
            mathIsMultiply = true
            mathA = Int.random(in: 3...9)
            mathB = Int.random(in: 4...12)
        } else {
            mathIsMultiply = false
            mathA = Int.random(in: 12...48)
            mathB = Int.random(in: 7...39)
        }
    }

    private func checkMathAnswer() {
        let expected = mathIsMultiply ? (mathA * mathB) : (mathA + mathB)
        if Int(mathAnswerInput.trimmingCharacters(in: .whitespaces)) == expected {
            mathSolvedCount += 1
            if mathSolvedCount >= requiredMathCount {
                scheduler.dismissCurrentAlarm()
            } else {
                generateNextMathProblem()
            }
        } else {
            withAnimation(.default) {
                mathWrongShake = true
            }
            mathAnswerInput = ""
        }
    }

    private func formattedCurrentTime(_ date: Date) -> String {
        let df = DateFormatter()
        df.dateFormat = "HH:mm"
        return df.string(from: date)
    }
}
