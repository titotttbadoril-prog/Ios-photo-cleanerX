import SwiftUI
import AVFoundation

@main
struct SwipeCleanApp: App {
    @StateObject private var store = LibraryStore()

    init() {
        try? AVAudioSession.sharedInstance().setCategory(.ambient)
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(store)
                .preferredColorScheme(.dark)
        }
    }
}
