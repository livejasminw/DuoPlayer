import AVFoundation
import GameController
import SwiftUI

/// Four drum pads and a 16-step sequencer, played from a game controller.
/// - A, B, X, Y: play pads 1–4 (whether or not the panel is showing).
/// - Hold View + Menu for 1 second: show or hide the drum panel.
/// - RB: start/stop the sequencer. LB: record on/off (hits land on the nearest step).
/// - D-pad up/down: tempo ±5 BPM.
final class DrumMachine: ObservableObject {
    static let steps = RenderCore.sequencerSteps
    static let buttonNames = ["A", "B", "X", "Y"]
    static let buttonColors: [Color] = [.green, .red, .blue, .yellow]

    let padNames: [String]

    @Published var pattern: [[Bool]] {
        didSet {
            core.setPattern(pattern)
            UserDefaults.standard.set(pattern.map { row in row.map { $0 ? "1" : "0" }.joined() }, forKey: "drums.pattern")
        }
    }
    @Published var bpm: Double {
        didSet { core.setBPM(bpm); UserDefaults.standard.set(bpm, forKey: "drums.bpm") }
    }
    @Published private(set) var isPlaying = false
    @Published var isRecording = false
    /// The step that last played, or -1 when stopped.
    @Published private(set) var playhead = -1
    /// Pads that just played, for the flash on screen.
    @Published private(set) var lit = [false, false, false, false]

    /// 0–150, like a pane, so the drums get their own mixer channel.
    @Published var volume: Int32 = 100 { didSet { applyGain() } }
    @Published var muted = false { didSet { applyGain() } }

    @Published var showPanel = false { didSet { if showPanel { revealed = true } } }
    /// The drums appear in the mixer only once you've found them.
    @Published private(set) var revealed = false
    @Published private(set) var controllerName: String?

    private let core = RenderCore()
    private var node: AVAudioSourceNode?
    private var poll: Timer?
    private var comboWork: DispatchWorkItem?
    private var flashWork: [DispatchWorkItem?] = [nil, nil, nil, nil]

    init() {
        let pads = SoundBank.drums
        padNames = pads.map(\.name)
        let defaults = UserDefaults.standard
        let saved = defaults.stringArray(forKey: "drums.pattern") ?? []
        pattern = (0 ..< 4).map { row in
            let text = row < saved.count ? Array(saved[row]) : []
            return (0 ..< Self.steps).map { $0 < text.count && text[$0] == "1" }
        }
        let savedBPM = defaults.double(forKey: "drums.bpm")
        bpm = savedBPM >= 40 ? savedBPM : 110
        core.setPads(pads.map(\.sample))
        core.setPattern(pattern)
        core.setBPM(bpm)

        let nc = NotificationCenter.default
        nc.addObserver(forName: .GCControllerDidConnect, object: nil, queue: .main) { [weak self] note in
            if let controller = note.object as? GCController { self?.configure(controller) }
        }
        nc.addObserver(forName: .GCControllerDidDisconnect, object: nil, queue: .main) { [weak self] _ in
            self?.controllerName = GCController.controllers().first { $0.extendedGamepad != nil }?.vendorName
        }
        GCController.controllers().forEach(configure)
    }

    // MARK: Playing

    func hit(_ pad: Int) {
        attachIfNeeded()
        if let step = core.hit(pad: pad, record: isRecording) {
            pattern[pad][step] = true
        }
        flash(pad)
    }

    func togglePlay() {
        attachIfNeeded()
        isPlaying.toggle()
        core.setPlaying(isPlaying)
        if isPlaying {
            let timer = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] _ in self?.tick() }
            RunLoop.main.add(timer, forMode: .common)
            poll = timer
        } else {
            poll?.invalidate()
            poll = nil
            playhead = -1
        }
    }

    func toggle(pad: Int, step: Int) { pattern[pad][step].toggle() }

    func clear() {
        pattern = (0 ..< 4).map { _ in [Bool](repeating: false, count: Self.steps) }
    }

    func togglePanel() {
        withAnimation(.easeInOut(duration: 0.2)) { showPanel.toggle() }
        if showPanel { attachIfNeeded() }
    }

    private func attachIfNeeded() {
        guard node == nil else { return }
        let node = core.makeNode()
        self.node = node
        applyGain()
        AudioHub.shared.attach(node)
    }

    private func applyGain() { core.setGain(muted ? 0 : Float(volume) / 100) }

    private func tick() {
        let step = core.playhead
        guard step != playhead else { return }
        playhead = step
        guard step >= 0 else { return }
        for pad in 0 ..< 4 where pattern[pad][step] { flash(pad) }
    }

    private func flash(_ pad: Int) {
        lit[pad] = true
        flashWork[pad]?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.lit[pad] = false }
        flashWork[pad] = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12, execute: work)
    }

    // MARK: Controller

    private func configure(_ controller: GCController) {
        guard let gamepad = controller.extendedGamepad else { return }
        controller.handlerQueue = .main
        controllerName = controller.vendorName ?? "Controller"

        let faces = [gamepad.buttonA, gamepad.buttonB, gamepad.buttonX, gamepad.buttonY]
        for (pad, button) in faces.enumerated() {
            button.pressedChangedHandler = { [weak self] _, _, pressed in
                if pressed { self?.hit(pad) }
            }
        }
        gamepad.rightShoulder.pressedChangedHandler = { [weak self] _, _, pressed in
            if pressed { self?.togglePlay() }
        }
        gamepad.leftShoulder.pressedChangedHandler = { [weak self] _, _, pressed in
            if pressed { self?.isRecording.toggle() }
        }
        gamepad.dpad.up.pressedChangedHandler = { [weak self] _, _, pressed in
            if pressed, let self { self.bpm = min(self.bpm + 5, 240) }
        }
        gamepad.dpad.down.pressedChangedHandler = { [weak self] _, _, pressed in
            if pressed, let self { self.bpm = max(self.bpm - 5, 40) }
        }
        let combo: GCControllerButtonValueChangedHandler = { [weak self, weak gamepad] _, _, _ in
            guard let self, let gamepad else { return }
            self.comboChanged(both: gamepad.buttonMenu.isPressed && gamepad.buttonOptions?.isPressed == true)
        }
        gamepad.buttonMenu.pressedChangedHandler = combo
        gamepad.buttonOptions?.pressedChangedHandler = combo
    }

    /// The panel toggles once View + Menu have both been held for a second.
    private func comboChanged(both: Bool) {
        comboWork?.cancel()
        comboWork = nil
        guard both else { return }
        let work = DispatchWorkItem { [weak self] in
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            self?.togglePanel()
        }
        comboWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1, execute: work)
    }
}
