import Foundation
import AVFoundation
import AudioToolbox
import MediaPlayer
import UIKit

@MainActor
final class AlarmAudioEngine: NSObject, ObservableObject {
    static let shared = AlarmAudioEngine()

    @Published private(set) var isKeepAliveActive: Bool = false
    @Published private(set) var isRinging: Bool = false
    @Published private(set) var currentRouteDescription: String = "内蔵スピーカー"
    @Published private(set) var isUsingSpeakerForceRoute: Bool = false
    @Published private(set) var lastAudioError: String?
    @Published private(set) var currentEffectiveVolume: Float = 0.0

    /// When true, uses `.playAndRecord` + `.defaultToSpeaker` (without Bluetooth options)
    /// + `overrideOutputAudioPort(.speaker)` so the alarm blasts from iPhone's built-in speaker
    /// even while Bluetooth (AirPods etc.) or wired earphones are connected.
    @Published var forceBuiltInSpeaker: Bool {
        didSet {
            UserDefaults.standard.set(forceBuiltInSpeaker, forKey: Self.forceSpeakerKey)
            reconfigureActiveSessionIfNeeded()
        }
    }

    private static let forceSpeakerKey = "chronochime_force_builtin_speaker_v1"

    private var keepAlivePlayer: AVAudioPlayer?
    private var alarmPlayer: AVAudioPlayer?
    private var usesAppleMusicFallback: Bool = false

    private var fadeTimer: Timer?
    private var vibrationTimer: Timer?
    private var fadeElapsed: TimeInterval = 0
    private var fadeTotal: TimeInterval = 0
    private var targetVolume: Float = 1.0

    private var activeRingingSound: SoundReference?
    private var activeVibration: Bool = true

    override init() {
        if UserDefaults.standard.object(forKey: Self.forceSpeakerKey) == nil {
            self.forceBuiltInSpeaker = true
        } else {
            self.forceBuiltInSpeaker = UserDefaults.standard.bool(forKey: Self.forceSpeakerKey)
        }
        super.init()
        setupNotifications()
        refreshAudioRouteInfo()
    }

    /// Checks whether the active host bundle (ChronoChime or LiveContainer) declares NSMicrophoneUsageDescription.
    /// Checking this prevents crashes if running inside an older LiveContainer build without mic usage key.
    var isMicrophoneUsageSupportedInHostBundle: Bool {
        Bundle.main.object(forInfoDictionaryKey: "NSMicrophoneUsageDescription") != nil
    }

    // MARK: - Unified Audio Session Configuration (Never deactivates in background!)

    /// Configures and activates the AVAudioSession.
    /// IMPORTANT: On iOS, calling `setActive(false)` or switching to non-mixable while backgrounded/locked
    /// causes `AVAudioSessionErrorCodeCannotStartPlaying` / `CannotInterruptOthers`.
    /// Therefore we ALWAYS include `.mixWithOthers` and NEVER deactivate before ringing.
    @discardableResult
    private func configureAudioSession(preferSpeakerForce: Bool, allowCategoryChange: Bool) -> Bool {
        let session = AVAudioSession.sharedInstance()

        if allowCategoryChange {
            // 1. Try built-in speaker forced routing (.playAndRecord + .defaultToSpeaker, NO Bluetooth options)
            if preferSpeakerForce && isMicrophoneUsageSupportedInHostBundle {
                do {
                    try session.setCategory(
                        .playAndRecord,
                        mode: .default,
                        options: [.defaultToSpeaker, .mixWithOthers]
                    )
                    try session.setActive(true)
                    try? session.overrideOutputAudioPort(.speaker)
                    isUsingSpeakerForceRoute = true
                    lastAudioError = nil
                    refreshAudioRouteInfo()
                    return true
                } catch {
                    // Fall through safely to .playback if mic permission denied or restricted
                    lastAudioError = "スピーカー強制切替不可（標準再生へフォールバック）: \(error.localizedDescription)"
                }
            }

            // 2. Reliable .playback fallback (ignores Silent Mode switch, works locked, no mic permission needed)
            do {
                try session.setCategory(.playback, mode: .default, options: [.mixWithOthers])
                try session.setActive(true)
                isUsingSpeakerForceRoute = false
                refreshAudioRouteInfo()
                return true
            } catch {
                lastAudioError = "オーディオセッション設定エラー: \(error.localizedDescription)"
                isUsingSpeakerForceRoute = false
                refreshAudioRouteInfo()
                return false
            }
        } else {
            // While already running in background/locked screen: DO NOT deactivate or forcibly swap categories.
            // Just re-apply speaker override if already in .playAndRecord, and ensure active.
            if session.category == .playAndRecord && preferSpeakerForce {
                try? session.overrideOutputAudioPort(.speaker)
                isUsingSpeakerForceRoute = true
            }
            try? session.setActive(true)
            refreshAudioRouteInfo()
            return true
        }
    }

    private func reconfigureActiveSessionIfNeeded() {
        guard isKeepAliveActive || isRinging else { return }
        let isForeground = UIApplication.shared.applicationState == .active
        configureAudioSession(preferSpeakerForce: forceBuiltInSpeaker, allowCategoryChange: isForeground)
    }

    func restoreSessionAfterPreview() {
        reconfigureActiveSessionIfNeeded()
    }

    // MARK: - LiveContainer / SideStore Background Keep-Alive

    func updateKeepAlive(shouldStayAlive: Bool) {
        if shouldStayAlive {
            startKeepAliveIfNeeded()
        } else if !isRinging {
            stopKeepAliveAndDeactivateIfIdle()
        }
    }

    func startKeepAliveIfNeeded() {
        if isRinging { return }
        if let player = keepAlivePlayer, player.isPlaying {
            isKeepAliveActive = true
            return
        }

        let isForeground = UIApplication.shared.applicationState == .active
        configureAudioSession(preferSpeakerForce: forceBuiltInSpeaker, allowCategoryChange: isForeground)

        guard let url = Self.resolveBundledFile(named: "silence_keepalive.wav") else {
            lastAudioError = "無音キープアライブ音源が見つかりません"
            isKeepAliveActive = false
            return
        }

        do {
            let player = try AVAudioPlayer(contentsOf: url)
            player.numberOfLoops = -1
            // Tiny non-zero gain on exact zero-sample PCM keeps CoreAudio stream alive overnight
            player.volume = 0.01
            player.prepareToPlay()
            let started = player.play()
            keepAlivePlayer = player
            isKeepAliveActive = started
            if started {
                lastAudioError = nil
            }
            refreshAudioRouteInfo()
        } catch {
            lastAudioError = "バックグラウンド待機開始エラー: \(error.localizedDescription)"
            isKeepAliveActive = false
        }
    }

    private func stopKeepAliveAndDeactivateIfIdle() {
        keepAlivePlayer?.stop()
        keepAlivePlayer = nil
        isKeepAliveActive = false
        isUsingSpeakerForceRoute = false
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        refreshAudioRouteInfo()
    }

    // MARK: - Alarm Ringing (Works in Locked Screen, Silent Mode, & Built-in Speaker)

    func startRinging(
        sound: SoundReference,
        targetVolume: Float,
        fadeInSeconds: Int,
        vibrationEnabled: Bool
    ) {
        // Stop any previous alarm playback WITHOUT deactivating AVAudioSession or stopping keep-alive first!
        fadeTimer?.invalidate()
        fadeTimer = nil
        vibrationTimer?.invalidate()
        vibrationTimer = nil
        alarmPlayer?.stop()
        alarmPlayer = nil
        if usesAppleMusicFallback {
            MPMusicPlayerController.applicationMusicPlayer.stop()
            usesAppleMusicFallback = false
        }

        self.activeRingingSound = sound
        self.targetVolume = max(0.2, min(1.0, targetVolume))
        self.fadeTotal = TimeInterval(max(0, fadeInSeconds))
        self.fadeElapsed = 0
        self.activeVibration = vibrationEnabled

        // CRITICAL FIX:
        // Never call setActive(false) before ringing!
        // If we are already active in background (keep-alive running), keep the active session untouched
        // so iOS never rejects playback with `cannotStartPlaying` / `cannotInterruptOthers`.
        let isForeground = UIApplication.shared.applicationState == .active
        let hasActiveKeepAlive = (keepAlivePlayer?.isPlaying == true)
        configureAudioSession(
            preferSpeakerForce: forceBuiltInSpeaker,
            allowCategoryChange: isForeground || !hasActiveKeepAlive
        )

        var started = false

        if sound.sourceType == .appleMusic {
            started = startAppleMusicPlayback(persistentIDString: sound.resourceKey)
        } else if let url = SoundLibraryManager.shared.resolveURL(for: sound) {
            started = startAVAudioPlayer(with: url)
        }

        // Guaranteed safety fallback: play built-in Twin Bell so user NEVER oversleeps
        if !started, let fallbackURL = Self.resolveBundledFile(named: "builtin_twin_bell.m4a") {
            lastAudioError = "選択音源の再生に失敗したため標準ベルで鳴動しました"
            started = startAVAudioPlayer(with: fallbackURL)
        }

        // If playback still failed on current session (e.g. .playAndRecord issue), force .playback retry
        if !started {
            configureAudioSession(preferSpeakerForce: false, allowCategoryChange: true)
            if let url = SoundLibraryManager.shared.resolveURL(for: sound) ?? Self.resolveBundledFile(named: "builtin_twin_bell.m4a") {
                started = startAVAudioPlayer(with: url)
            }
        }

        isRinging = started
        if started {
            lastAudioError = nil
        }

        // Keep keepAlivePlayer running silently alongside OR stop only after alarmPlayer is confirmed playing
        if started, let alarm = alarmPlayer, alarm.isPlaying {
            keepAlivePlayer?.stop()
            keepAlivePlayer = nil
            isKeepAliveActive = false
        }

        if vibrationEnabled {
            startVibrationLoop()
        }
        refreshAudioRouteInfo()
    }

    func stopRinging(resumeKeepAlive: Bool) {
        fadeTimer?.invalidate()
        fadeTimer = nil
        vibrationTimer?.invalidate()
        vibrationTimer = nil

        alarmPlayer?.stop()
        alarmPlayer = nil

        if usesAppleMusicFallback {
            MPMusicPlayerController.applicationMusicPlayer.stop()
            usesAppleMusicFallback = false
        }

        isRinging = false
        currentEffectiveVolume = 0
        activeRingingSound = nil

        if resumeKeepAlive {
            // Re-start silent keep-alive without deactivating the audio session
            startKeepAliveIfNeeded()
        } else {
            stopKeepAliveAndDeactivateIfIdle()
        }
    }

    // MARK: - Internal Playback Helpers

    private func startAVAudioPlayer(with url: URL) -> Bool {
        do {
            let player = try AVAudioPlayer(contentsOf: url)
            player.numberOfLoops = -1
            let initialVol: Float = fadeTotal > 0 ? min(0.12, targetVolume) : targetVolume
            player.volume = initialVol
            currentEffectiveVolume = initialVol
            player.prepareToPlay()
            let ok = player.play()
            alarmPlayer = player

            if ok && fadeTotal > 0 {
                startFadeInTimer()
            }
            return ok
        } catch {
            lastAudioError = "再生エラー: \(error.localizedDescription)"
            return false
        }
    }

    private func startAppleMusicPlayback(persistentIDString: String) -> Bool {
        guard SoundLibraryManager.shared.isAppleMusicSupportedInHostBundle else {
            return false
        }
        guard let pid = UInt64(persistentIDString) else { return false }

        let predicate = MPMediaPropertyPredicate(
            value: NSNumber(value: pid),
            forProperty: MPMediaItemPropertyPersistentID
        )
        let query = MPMediaQuery(filterPredicates: [predicate])
        guard let item = query.items?.first else { return false }

        if let assetURL = item.assetURL {
            return startAVAudioPlayer(with: assetURL)
        }

        let musicPlayer = MPMusicPlayerController.applicationMusicPlayer
        musicPlayer.setQueue(with: MPMediaItemCollection(items: [item]))
        musicPlayer.repeatMode = .one
        musicPlayer.prepareToPlay()
        musicPlayer.play()
        usesAppleMusicFallback = true
        currentEffectiveVolume = targetVolume
        return true
    }

    private func startFadeInTimer() {
        fadeTimer?.invalidate()
        let step: TimeInterval = 0.25
        fadeTimer = Timer.scheduledTimer(withTimeInterval: step, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self, let player = self.alarmPlayer, self.isRinging else {
                    self?.fadeTimer?.invalidate()
                    return
                }
                self.fadeElapsed += step
                let progress = min(1.0, self.fadeElapsed / max(1.0, self.fadeTotal))
                let curved = Float(pow(progress, 1.25))
                let vol = max(0.10, self.targetVolume * curved)
                player.volume = vol
                self.currentEffectiveVolume = vol
                if progress >= 1.0 {
                    player.volume = self.targetVolume
                    self.currentEffectiveVolume = self.targetVolume
                    self.fadeTimer?.invalidate()
                }
            }
        }
        if let fadeTimer {
            RunLoop.main.add(fadeTimer, forMode: .common)
        }
    }

    private func startVibrationLoop() {
        vibrationTimer?.invalidate()
        triggerSingleVibration()
        vibrationTimer = Timer.scheduledTimer(withTimeInterval: 1.4, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.isRinging else { return }
                self.triggerSingleVibration()
            }
        }
        if let vibrationTimer {
            RunLoop.main.add(vibrationTimer, forMode: .common)
        }
    }

    private func triggerSingleVibration() {
        AudioServicesPlaySystemSound(kSystemSoundID_Vibrate)
        let generator = UINotificationFeedbackGenerator()
        generator.notificationOccurred(.warning)
    }

    // MARK: - Audio Session Interruption & Route Recovery

    private func setupNotifications() {
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleAudioInterruption(_:)),
            name: AVAudioSession.interruptionNotification,
            object: AVAudioSession.sharedInstance()
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleRouteChange(_:)),
            name: AVAudioSession.routeChangeNotification,
            object: AVAudioSession.sharedInstance()
        )
    }

    @objc private func handleAudioInterruption(_ notification: Notification) {
        guard let info = notification.userInfo,
              let typeValue = info[AVAudioSessionInterruptionTypeKey] as? UInt,
              let type = AVAudioSession.InterruptionType(rawValue: typeValue) else { return }

        Task { @MainActor in
            switch type {
            case .began:
                break
            case .ended:
                if isRinging, let sound = activeRingingSound {
                    configureAudioSession(preferSpeakerForce: forceBuiltInSpeaker, allowCategoryChange: false)
                    if let player = alarmPlayer, !player.isPlaying {
                        player.play()
                    } else if usesAppleMusicFallback {
                        MPMusicPlayerController.applicationMusicPlayer.play()
                    } else if alarmPlayer == nil {
                        startRinging(sound: sound, targetVolume: targetVolume, fadeInSeconds: 0, vibrationEnabled: activeVibration)
                    }
                } else if isKeepAliveActive {
                    keepAlivePlayer?.stop()
                    keepAlivePlayer = nil
                    startKeepAliveIfNeeded()
                }
            @unknown default:
                break
            }
        }
    }

    @objc private func handleRouteChange(_ notification: Notification) {
        Task { @MainActor in
            let session = AVAudioSession.sharedInstance()
            // Re-enforce built-in speaker if headphones/Bluetooth connected or disconnected
            if forceBuiltInSpeaker && session.category == .playAndRecord {
                try? session.overrideOutputAudioPort(.speaker)
            }
            refreshAudioRouteInfo()

            // Never let headphone plug/unplug pause our alarm or keep-alive
            if isRinging, let player = alarmPlayer, !player.isPlaying {
                try? session.setActive(true)
                player.play()
            } else if isKeepAliveActive, let keeper = keepAlivePlayer, !keeper.isPlaying {
                try? session.setActive(true)
                keeper.play()
            }
        }
    }

    func refreshAudioRouteInfo() {
        let outputs = AVAudioSession.sharedInstance().currentRoute.outputs
        if let first = outputs.first {
            switch first.portType {
            case .builtInSpeaker:
                currentRouteDescription = "iPhone内蔵スピーカー"
            case .builtInReceiver:
                currentRouteDescription = "受話スピーカー"
            case .bluetoothA2DP, .bluetoothHFP, .bluetoothLE:
                currentRouteDescription = "Bluetooth (\(first.portName))"
            case .headphones:
                currentRouteDescription = "有線イヤホン (\(first.portName))"
            default:
                currentRouteDescription = first.portName
            }
        } else {
            currentRouteDescription = "iPhone内蔵スピーカー"
        }
    }

    // MARK: - Bundle Helper

    static func resolveBundledFile(named filename: String) -> URL? {
        let nsName = filename as NSString
        let base = nsName.deletingPathExtension
        let ext = nsName.pathExtension

        if let url = Bundle.main.url(forResource: base, withExtension: ext, subdirectory: "Sounds") {
            return url
        }
        if let url = Bundle.main.url(forResource: base, withExtension: ext) {
            return url
        }
        return nil
    }
}
