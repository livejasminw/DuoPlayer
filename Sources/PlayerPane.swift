import UIKit
import MobileVLCKit

/// One independent player: its own libVLC media player, its own video surface,
/// and its own transport/audio state. Up to nine of these run side by side.
/// A pane can also be a Chordfield instrument instead of a video.
final class PlayerPane: NSObject, ObservableObject, Identifiable, VLCMediaPlayerDelegate {
    let id = UUID()
    let player = VLCMediaPlayer()

    /// The surface VLC renders into. It lives as long as the pane and is moved between
    /// SwiftUI hosts when the layout changes (fold/unfold, rotation, pane count), so the
    /// video output never has to be torn down and playback never hiccups.
    /// Starts non-zero so libVLC never sets up its renderer against a 0×0 view.
    let videoView = VideoSurface(frame: CGRect(x: 0, y: 0, width: 320, height: 180))

    /// Current digital zoom (1 = whole picture). Read-only here; change it with the zoom API.
    @Published private(set) var zoom: CGFloat = 1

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

    /// Set when the pane is an instrument instead of a video. Volume, mute and solo apply to it too.
    @Published private(set) var instrument: HarmonyInstrument?

    /// What the mixer calls this pane; nil when it's empty.
    var mixerTitle: String? {
        if instrument != nil { return HarmonyInstrument.name }
        return hasMedia ? title : nil
    }

    var isSilent: Bool { userMuted || routedMute }

    private var scopedURL: URL?
    private var isScrubbing = false

    override init() {
        super.init()
        player.drawable = videoView
        player.delegate = self
        videoView.onZoomChange = { [weak self] z in
            guard let self else { return }
            // Publishing every frame of a dolly would re-render the controls 60×/s; 1 % steps are plenty.
            if z == 1 || z == VideoSurface.maxZoom || abs(z - self.zoom) / self.zoom > 0.01 { self.zoom = z }
        }
    }

    deinit {
        instrument?.stop()
        link?.invalidate()
        player.stop()
        scopedURL?.stopAccessingSecurityScopedResource()
    }

    // MARK: Media

    func open(_ url: URL) {
        endInstrument()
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
        endInstrument()
        release()
        title = ""
        hasMedia = false
        isPlaying = false
        position = 0
        elapsedMs = 0
        durationMs = 0
        errorMessage = nil
        setZoom(1)
    }

    // MARK: Instrument

    /// Turns the pane into a Chordfield instrument (closing any video).
    func startInstrument() {
        close()
        instrument = HarmonyInstrument()
        applyAudio()
    }

    private func endInstrument() {
        instrument?.stop()
        instrument = nil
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
        instrument?.setGain(isSilent ? 0 : Float(volume) / 100)
        let audio: VLCAudio? = player.audio
        guard let audio else { return }
        audio.volume = volume
        audio.isMuted = isSilent
    }

    // MARK: Zoom (dolly)

    /// Zoom presets offered in each pane.
    static let zoomPresets: [CGFloat] = [1, 2, 5, 10, 20, 50, 100]

    private enum Dolly {
        /// Glide to a target zoom, evenly in log space so every doubling takes the same time.
        case glide(from: CGFloat, to: CGFloat, start: CFTimeInterval, duration: Double)
        /// Keep zooming while a button is held: `direction` is +1 (in) or -1 (out).
        case hold(direction: Double, secondsPerDoubling: Double, last: CFTimeInterval)
    }

    private var dollyState: Dolly?
    private var link: CADisplayLink?
    var isDollying: Bool { dollyState != nil }

    /// Pinch / programmatic zoom. Cancels any running dolly.
    func setZoom(_ z: CGFloat, from start: (zoom: CGFloat, pan: CGPoint)? = nil, focus: CGPoint = .zero) {
        stopDolly()
        videoView.setZoom(z, from: start, focus: focus)
    }

    var pan: CGPoint { videoView.pan }

    func setPan(_ p: CGPoint) { videoView.setPan(p) }

    /// Smooth dolly to `target` (e.g. 10× or 20×), keeping the centre of the frame in place.
    func dolly(to target: CGFloat, secondsPerDoubling: Double) {
        let from = videoView.zoom
        let to = min(max(target, 1), VideoSurface.maxZoom)
        let doublings = abs(log2(to / from))
        guard doublings > 0.001 else { return }
        startDolly(.glide(from: from, to: to, start: CACurrentMediaTime(),
                          duration: max(0.35, Double(doublings) * secondsPerDoubling)))
    }

    /// Start zooming continuously (while a button is held).
    func beginDolly(zoomingIn: Bool, secondsPerDoubling: Double) {
        startDolly(.hold(direction: zoomingIn ? 1 : -1, secondsPerDoubling: secondsPerDoubling,
                         last: CACurrentMediaTime()))
    }

    /// Stop a held dolly. A glide keeps going.
    func endDolly() {
        if case .hold = dollyState { stopDolly() }
    }

    func resetZoom(secondsPerDoubling: Double) { dolly(to: 1, secondsPerDoubling: secondsPerDoubling) }

    private func startDolly(_ d: Dolly) {
        dollyState = d
        if link == nil {
            let link = CADisplayLink(target: DisplayLinkProxy(self), selector: #selector(DisplayLinkProxy.tick(_:)))
            link.add(to: .main, forMode: .common)
            self.link = link
        }
    }

    private func stopDolly() {
        dollyState = nil
        link?.invalidate()
        link = nil
    }

    fileprivate func tick() {
        let now = CACurrentMediaTime()
        switch dollyState {
        case let .glide(from, to, start, duration):
            let p = min(1, (now - start) / duration)
            let e = p * p * (3 - 2 * p) // ease in and out, like a camera dolly
            videoView.setZoom(from * pow(to / from, CGFloat(e)))
            if p >= 1 { stopDolly() }
        case let .hold(direction, secondsPerDoubling, last):
            let dt = min(now - last, 0.1)
            let z = videoView.zoom * CGFloat(pow(2, direction * dt / secondsPerDoubling))
            videoView.setZoom(z)
            dollyState = .hold(direction: direction, secondsPerDoubling: secondsPerDoubling, last: now)
            if videoView.zoom <= 1 || videoView.zoom >= VideoSurface.maxZoom { stopDolly() }
        case nil:
            stopDolly()
        }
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

/// CADisplayLink retains its target; this keeps it from retaining the pane.
private final class DisplayLinkProxy: NSObject {
    weak var pane: PlayerPane?
    init(_ pane: PlayerPane) { self.pane = pane }
    @objc func tick(_ link: CADisplayLink) {
        if let pane { pane.tick() } else { link.invalidate() }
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
