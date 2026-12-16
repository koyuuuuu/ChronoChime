import SwiftUI
import UIKit

@main
struct ChronoChimeApp: App {
    @StateObject private var scheduler = AlarmScheduler.shared
    @StateObject private var audioEngine = AlarmAudioEngine.shared
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            ZStack {
                MainTabView(scheduler: scheduler, audioEngine: audioEngine)

                if let ringing = scheduler.ringingAlarm {
                    AlarmRingingView(scheduler: scheduler, alarm: ringing)
                        .transition(.opacity.combined(with: .scale(scale: 0.98)))
                        .zIndex(999)
                }
            }
            .animation(.easeInOut(duration: 0.25), value: scheduler.ringingAlarm?.id)
            .onChange(of: scenePhase) { phase in
                switch phase {
                case .active:
                    scheduler.evaluateScheduleTick()
                    audioEngine.refreshAudioRouteInfo()
                    audioEngine.updateKeepAlive(shouldStayAlive: scheduler.shouldStayAliveInBackground)
                case .background:
                    // Ensure LiveContainer background audio session stays active while locked
                    audioEngine.updateKeepAlive(shouldStayAlive: scheduler.shouldStayAliveInBackground)
                case .inactive:
                    break
                @unknown default:
                    break
                }
            }
        }
    }
}
