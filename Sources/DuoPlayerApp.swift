import AVFoundation
import SwiftUI

@main
struct DuoPlayerApp: App {
    @StateObject private var wall = Wall()

    init() {
        // Play through the silent switch, like a video app should.
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .moviePlayback)
        try? session.setActive(true)
    }

    var body: some Scene {
        WindowGroup {
            WallView(wall: wall)
                .preferredColorScheme(.dark)
                .statusBarHidden()
                .persistentSystemOverlays(.hidden)
        }
    }
}
