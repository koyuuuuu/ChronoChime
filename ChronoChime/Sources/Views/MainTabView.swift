import SwiftUI
import UIKit

struct MainTabView: View {
    @ObservedObject var scheduler: AlarmScheduler
    @ObservedObject var audioEngine: AlarmAudioEngine

    @State private var selectedTab: Int = 0
    @State private var browsePreviewSound: SoundReference = .defaultAlarm

    var body: some View {
        TabView(selection: $selectedTab) {
            AnalogClockView(scheduler: scheduler, audioEngine: audioEngine)
                .tabItem {
                    Label("時計", systemImage: "clock.fill")
                }
                .tag(0)

            AlarmListView(scheduler: scheduler)
                .tabItem {
                    Label("アラーム", systemImage: "alarm.fill")
                }
                .tag(1)

            SoundBrowserView(selectedSound: $browsePreviewSound, isPickerMode: false)
                .tabItem {
                    Label("サウンド", systemImage: "music.note.house.fill")
                }
                .tag(2)

            LiveContainerSettingsView(scheduler: scheduler, audioEngine: audioEngine)
                .tabItem {
                    Label("LiveContainer", systemImage: "gearshape.2.fill")
                }
                .tag(3)
        }
        .tint(scheduler.selectedTheme.accentColor)
        .onChange(of: selectedTab) { newTab in
            UIApplication.shared.isIdleTimerDisabled = (newTab == 0 && scheduler.keepScreenAwakeOnClock)
        }
    }
}
