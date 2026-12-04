import UIKit
import MobileVLCKit

/// One independent player: its own libVLC media player, its own video surface,
/// and its own transport/audio state. Up to four of these run side by side.
final class PlayerPane: NSObject, ObservableObject, Identifiable, VLCMediaPlayerDelegate {
    let id = UUID()
    let player = VLCMediaPlayer()

    /// The surface VLC renders into. It lives as long as the pane and is moved between
    /// SwiftUI hosts when the layout changes (fold/unfold, rotation, pane count), so the
    /// video output never has to be torn down and playback never hiccups.
    /// Starts non-zero so libVLC never sets up its renderer against a 0×0 view.
    let videoView: UIView = VideoSurface(frame: CGRect(x: 0, y: 0, width: 320, height: 180))

    @Published private(set) var title = ""
    @Published private(set) var hasMedia = false
    @Published private(set) var isPlaying = false
    @Published private(set) var position: Float = 0
    @Published private(set) var elapsedMs = 0
    @Published private(set) var durationMs = 0
    @Published private(set) var errorMessage: String?

    /// 0–150 (VLC: 100 is unity gain, above that is software boost).
    @Published var volume: Int32 = 100 { didSet { applyAudio() } }
    @Published var userMuted = false { didSet { applyAudio() } }
    @Published var rate: Float = 1 { didSet { player.rate = rate } }
    @Published var loops = false
    /// Set by the wall in "focused pane only" audio mode.
    @Published var routedMute = false { didSet { applyAudio() } }

    var isSilent: Bool { userMuted || routedMute }

    private var scopedURL: URL?
    private var isScrubbing = false

    override init() {
        super.init()
        player.drawable = videoView
        player.delegate = self
    }

    deinit {
        player.stop()
        scopedURL?.stopAccessingSecurityScopedResource()
    }

    // MARK: Media

    func open(_ url: URL) {
        release()
        // Files picked from the Files app are security-scoped; hold access while playing.
        if url.isFileURL, url.startAccessingSecurityScopedResource() {
            scopedURL = url
        }
        let media = VLCMedia(url: url)
        media.addOptions([
            "network-caching": 1000,
            "file-caching": 300,
        ])
        player.media = media
        // Make sure the surface has its real on-screen size before VLC builds its renderer.
        videoView.superview?.layoutIfNeeded()
        title = url.isFileURL
            ? url.deletingPathExtension().lastPathComponent
            : (url.host ?? url.absoluteString)
        hasMedia = true
        errorMessage = nil
        position = 0
        elapsedMs = 0
        durationMs = 0
        player.play()
    }

    func close() {
        release()
        title = ""
        hasMedia = false
        isPlaying = false
        position = 0
        elapsedMs = 0
        durationMs = 0
        errorMessage = nil
    }

    private func release() {
        player.stop()
        scopedURL?.stopAccessingSecurityScopedResource()
        scopedURL = nil
    }

    // MARK: Transport

    func togglePlay() { isPlaying ? pause() : play() }

    func play() {
        guard hasMedia else { return }
        player.play()
    }

    func pause() {
        guard player.isPlaying else { return }
        player.pause()
    }

    func skip(seconds: Int32) {
        if seconds >= 0 { player.jumpForward(seconds) } else { player.jumpBackward(-seconds) }
    }

    func beginScrub() { isScrubbing = true }

    func scrub(to fraction: Float) {
        position = fraction
        elapsedMs = Int(Float(durationMs) * fraction)
    }

    func endScrub() {
        player.position = position
        isScrubbing = false
    }

    // MARK: Audio

    private func applyAudio() {
        let audio: VLCAudio? = player.audio
        guard let audio else { return }
        audio.volume = volume
        audio.isMuted = isSilent
    }

    // MARK: VLCMediaPlayerDelegate (called off the main thread)

    @objc func mediaPlayerStateChanged(_ aNotification: Notification) {
        DispatchQueue.main.async { [weak self] in self?.syncState() }
    }

    @objc func mediaPlayerTimeChanged(_ aNotification: Notification) {
        DispatchQueue.main.async { [weak self] in self?.syncTime() }
    }

    private func syncState() {
        isPlaying = player.isPlaying
        switch player.state {
        case .playing:
            errorMessage = nil
            // libVLC can reset volume/rate when its audio output starts; re-apply ours.
            applyAudio()
            if player.rate != rate { player.rate = rate }
        case .ended:
            if loops {
                player.stop()
                player.play()
            }
        case .error:
            errorMessage = "VLC couldn't play this media."
        default:
            break
        }
        syncTime()
    }

    private func syncTime() {
        let media: VLCMedia? = player.media
        durationMs = Int(media?.length.intValue ?? 0)
        guard !isScrubbing else { return }
        let time: VLCTime? = player.time
        elapsedMs = Int(time?.intValue ?? 0)
        position = player.position
    }
}

extension Int {
    /// Milliseconds as m:ss or h:mm:ss.
    var clock: String {
        let s = Swift.max(self, 0) / 1000
        let h = s / 3600, m = (s % 3600) / 60, sec = s % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, sec) : String(format: "%d:%02d", m, sec)
    }
}
