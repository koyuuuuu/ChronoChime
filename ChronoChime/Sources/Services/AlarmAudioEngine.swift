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
    @Published private(set) var currentRouteDescription: String = "スピーカー"
    @Published private(set) var lastAudioError: String?
    @Published private(set) var currentEffectiveVolume: Float = 0.0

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
        super.init()
        setupNotifications()
        refreshAudioRouteInfo()
    }

    // MARK: - LiveContainer Background Keep-Alive

    /// Starts or stops the zero-amplitude looping audio session that keeps LiveContainer
    /// alive in background & while the screen is locked.
    func updateKeepAlive(shouldStayAlive: Bool) {
        if shouldStayAlive {
            startKeepAliveIfNeeded()
        } else if !isRinging {
            stopKeepAlive()
        }
    }

    func startKeepAliveIfNeeded() {
        if isRinging { return }
        if let player = keepAlivePlayer, player.isPlaying {
            isKeepAliveActive = true
            return
        }

        do {
            let session = AVAudioSession.sharedInstance()
            // .playback bypasses hardware silent switch and keeps background audio alive
            // .mixWithOthers prevents stopping user's music/podcasts while waiting for alarm
            try session.setCategory(.playback, mode: .default, options: [.mixWithOthers])
            try session.setActive(true)

            guard let url = Self.resolveBundledFile(named: "silence_keepalive.wav") else {
                lastAudioError = "無音キープアライブ音源が見つかりません"
                isKeepAliveActive = false
                return
            }

            let player = try AVAudioPlayer(contentsOf: url)
            player.numberOfLoops = -1
            // Keep volume tiny non-zero on exact zero-sample PCM so iOS CoreAudio never optimizes away the stream
            player.volume = 0.01
            player.prepareToPlay()
            let started = player.play()
            keepAlivePlayer = player
            isKeepAliveActive = started
            lastAudioError = nil
            refreshAudioRouteInfo()
        } catch {
            lastAudioError = "バックグラウンド待機開始エラー: \(error.localizedDescription)"
            isKeepAliveActive = false
        }
    }

    func stopKeepAlive() {
        keepAlivePlayer?.stop()
        keepAlivePlayer = nil
        isKeepAliveActive = false
    }

    // MARK: - Alarm Ringing (Works in Locked & Silent Mode)

    func startRinging(
        sound: SoundReference,
        targetVolume: Float,
        fadeInSeconds: Int,
        vibrationEnabled: Bool
    ) {
        stopRinging(resumeKeepAlive: false)

        self.activeRingingSound = sound
        self.targetVolume = max(0.15, min(1.0, targetVolume))
        self.fadeTotal = TimeInterval(max(0, fadeInSeconds))
        self.fadeElapsed = 0
        self.activeVibration = vibrationEnabled
        self.usesAppleMusicFallback = false

        // Switch audio session to exclusive .playback (interrupts other audio + ignores Silent Mode switch!)
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .default, options: [])
            try session.setActive(true)
            refreshAudioRouteInfo()
        } catch {
            lastAudioError = "オーディオセッション切替エラー: \(error.localizedDescription)"
        }

        var started = false

        if sound.sourceType == .appleMusic {
            started = startAppleMusicPlayback(persistentIDString: sound.resourceKey)
        } else if let url = SoundLibraryManager.shared.resolveURL(for: sound) {
            started = startAVAudioPlayer(with: url)
        }

        // Guaranteed safety fallback: if custom/music file failed, play built-in Twin Bell so user NEVER oversleeps
        if !started, let fallbackURL = Self.resolveBundledFile(named: "builtin_twin_bell.m4a") {
            lastAudioError = "選択音源の再生に失敗したため標準ベルで鳴動しました"
            started = startAVAudioPlayer(with: fallbackURL)
        }

        isRinging = started

        if vibrationEnabled {
            startVibrationLoop()
        }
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
            // Re-enter mixable silent keep-alive for remaining alarms
            keepAlivePlayer?.stop()
            keepAlivePlayer = nil
            startKeepAliveIfNeeded()
        } else {
            stopKeepAlive()
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        }
    }

    // MARK: - Internal Playback Helpers

    private func startAVAudioPlayer(with url: URL) -> Bool {
        do {
            let player = try AVAudioPlayer(contentsOf: url)
            player.numberOfLoops = -1
            let initialVol: Float = fadeTotal > 0 ? min(0.08, targetVolume) : targetVolume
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

        // If track has local non-DRM assetURL, play via AVAudioPlayer for smooth fade-in & seamless loop
        if let assetURL = item.assetURL {
            return startAVAudioPlayer(with: assetURL)
        }

        // Otherwise fallback to MPMusicPlayerController (works for Apple Music catalog tracks)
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
        fadeTimer = Timer.scheduledTimer(withTimeInterval: step, repeats: true) { [weak self] timer in
            Task { @MainActor in
                guard let self, let player = self.alarmPlayer, self.isRinging else {
                    timer.invalidate()
                    return
                }
                self.fadeElapsed += step
                let progress = min(1.0, self.fadeElapsed / max(1.0, self.fadeTotal))
                // Gentle perceptual ease-in curve
                let curved = Float(pow(progress, 1.35))
                let vol = max(0.06, self.targetVolume * curved)
                player.volume = vol
                self.currentEffectiveVolume = vol
                if progress >= 1.0 {
                    player.volume = self.targetVolume
                    self.currentEffectiveVolume = self.targetVolume
                    timer.invalidate()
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
                    // Resume alarm immediately after phone call / Siri ends
                    try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default, options: [])
                    try? AVAudioSession.sharedInstance().setActive(true)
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
            refreshAudioRouteInfo()
            // If headphones are unplugged while ringing or keeping alive, keep playing through phone speaker!
            if isRinging, let player = alarmPlayer, !player.isPlaying {
                try? AVAudioSession.sharedInstance().setActive(true)
                player.play()
            } else if isKeepAliveActive, let keeper = keepAlivePlayer, !keeper.isPlaying {
                try? AVAudioSession.sharedInstance().setActive(true)
                keeper.play()
            }
        }
    }

    func refreshAudioRouteInfo() {
        let outputs = AVAudioSession.sharedInstance().currentRoute.outputs
        if let first = outputs.first {
            currentRouteDescription = first.portName
        } else {
            currentRouteDescription = "内蔵スピーカー"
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
