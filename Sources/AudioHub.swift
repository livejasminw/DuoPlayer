import AVFoundation
import UIKit
import os

/// One AVAudioEngine shared by the instrument panes and the drum pads. VLC plays the videos
/// through its own output, and iOS mixes both inside the app, so nothing here touches VLC.
final class AudioHub {
    static let shared = AudioHub()
    /// Every sound source renders at this rate; the engine's mixer converts to the hardware rate.
    static let format = AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 2)!

    private let engine = AVAudioEngine()
    private var nodes: [AVAudioSourceNode] = []

    private init() {
        let nc = NotificationCenter.default
        // A route change (headphones, AirPlay) or a sample-rate change stops the engine.
        nc.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main) { [weak self] _ in
            self?.restart(reconnect: true)
        }
        nc.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] note in
            guard let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
                  AVAudioSession.InterruptionType(rawValue: raw) == .ended else { return }
            self?.restart(reconnect: false)
        }
        nc.addObserver(forName: UIApplication.willEnterForegroundNotification, object: nil, queue: .main) { [weak self] _ in
            self?.restart(reconnect: false)
        }
    }

    func attach(_ node: AVAudioSourceNode) {
        guard !nodes.contains(where: { $0 === node }) else { return }
        engine.attach(node)
        engine.connect(node, to: engine.mainMixerNode, format: Self.format)
        nodes.append(node)
        restart(reconnect: false)
    }

    func detach(_ node: AVAudioSourceNode) {
        guard let index = nodes.firstIndex(where: { $0 === node }) else { return }
        nodes.remove(at: index)
        engine.disconnectNodeOutput(node)
        engine.detach(node)
        if nodes.isEmpty { engine.stop() }
    }

    private func restart(reconnect: Bool) {
        guard !nodes.isEmpty, !engine.isRunning else { return }
        if reconnect {
            for node in nodes {
                engine.disconnectNodeOutput(node)
                engine.connect(node, to: engine.mainMixerNode, format: Self.format)
            }
        }
        engine.prepare()
        do {
            try engine.start()
        } catch {
            print("AudioHub: engine didn't start: \(error)")
        }
    }
}

/// os_unfair_lock in stable memory (a Swift `var` of it isn't safe to lock).
final class UnfairLock {
    private let pointer: os_unfair_lock_t

    init() {
        pointer = .allocate(capacity: 1)
        pointer.initialize(to: os_unfair_lock())
    }

    deinit {
        pointer.deinitialize(count: 1)
        pointer.deallocate()
    }

    func lock() { os_unfair_lock_lock(pointer) }
    func unlock() { os_unfair_lock_unlock(pointer) }
}

/// Plays samples at any pitch, plus an optional 4-pad step sequencer timed to the sample.
/// The main thread changes it under a short lock; the audio thread renders it.
final class RenderCore {
    static let sequencerSteps = 16

    private struct Voice {
        var sample: Sample?
        var position: Double = 0
        var step: Double = 0
        var amp: Float = 0
        var env: Float = 0
        var target: Float = 0
        /// Which instrument slot owns the voice, so it can be released; -1 = nobody.
        var tag = -1
        var active = false
    }

    private let lock = UnfairLock()
    private let rate = AudioHub.format.sampleRate
    private var voices = [Voice](repeating: Voice(), count: 24)
    private var gain: Float = 1

    /// Envelope steps per frame: a 3 ms attack (instrument notes) and a 150 ms release.
    private let attackInc = Float(1 / (0.003 * AudioHub.format.sampleRate))
    private let releaseDec = Float(1 / (0.15 * AudioHub.format.sampleRate))

    // Sequencer
    private var pads: [Sample] = []
    private var pattern = [[Bool]](repeating: [Bool](repeating: false, count: RenderCore.sequencerSteps), count: 4)
    private var suppressNext = [Bool](repeating: false, count: 4)
    private var playing = false
    private var bpm: Double = 110
    private var nextStep = 0
    private var framesToStep: Double = 0
    private var firedStep = -1

    private var framesPerStep: Double { rate * 60 / bpm / 4 } // sixteenth notes

    /// The node that plays this core. It holds the core; the core never holds it.
    func makeNode() -> AVAudioSourceNode {
        AVAudioSourceNode(format: AudioHub.format) { [self] _, _, frameCount, bufferList in
            let buffers = UnsafeMutableAudioBufferListPointer(bufferList)
            let n = Int(frameCount)
            guard buffers.count >= 2,
                  let left = buffers[0].mData?.assumingMemoryBound(to: Float.self),
                  let right = buffers[1].mData?.assumingMemoryBound(to: Float.self) else { return noErr }
            left.update(repeating: 0, count: n)
            right.update(repeating: 0, count: n)
            render(left, right, n)
            return noErr
        }
    }

    private func locked<T>(_ body: () -> T) -> T {
        lock.lock()
        defer { lock.unlock() }
        return body()
    }

    // MARK: Main-thread controls

    /// 0 = silent, 1 = unity, 1.5 = +50 %.
    func setGain(_ g: Float) { locked { gain = g } }

    func noteOn(tag: Int, sample: Sample, hz: Double, velocity: Float) {
        let step = hz / sample.rootHz * sample.sampleRate / rate
        locked {
            releaseLocked(tag: tag)
            startVoice(sample: sample, step: step, velocity: velocity, tag: tag, attack: true)
        }
    }

    func noteOff(tag: Int) { locked { releaseLocked(tag: tag) } }

    func allOff() {
        locked {
            for i in voices.indices where voices[i].tag >= 0 {
                voices[i].target = 0
                voices[i].tag = -1
            }
        }
    }

    func setPads(_ samples: [Sample]) { locked { pads = Array(samples.prefix(4)) } }
    func setPattern(_ p: [[Bool]]) { locked { pattern = p } }
    func setBPM(_ value: Double) { locked { bpm = min(max(value, 40), 300) } }

    func setPlaying(_ on: Bool) {
        locked {
            playing = on
            nextStep = 0
            framesToStep = 0
            firedStep = -1
            suppressNext = [false, false, false, false]
        }
    }

    /// Plays a pad now. When `record` is on and the sequencer is running, also writes the hit
    /// into the nearest step and returns that step.
    func hit(pad: Int, record: Bool) -> Int? {
        locked {
            guard pad < pads.count else { return nil }
            let sample = pads[pad]
            startVoice(sample: sample, step: sample.sampleRate / rate, velocity: 0.9, tag: -1, attack: false)
            guard record, playing, firedStep >= 0 else { return nil }
            let elapsed = framesPerStep - framesToStep
            if elapsed < framesPerStep / 2 {
                pattern[pad][firedStep] = true
                return firedStep
            }
            // Early for the next step: record it there, and don't play it twice this time round.
            pattern[pad][nextStep] = true
            suppressNext[pad] = true
            return nextStep
        }
    }

    /// The step that last played, or -1 when stopped.
    var playhead: Int { locked { playing ? firedStep : -1 } }

    // MARK: Audio thread

    private func releaseLocked(tag: Int) {
        for i in voices.indices where voices[i].tag == tag {
            voices[i].target = 0
            voices[i].tag = -1
        }
    }

    private func startVoice(sample: Sample, step: Double, velocity: Float, tag: Int, attack: Bool) {
        let slot = voices.firstIndex { !$0.active }
            ?? voices.indices.min { voices[$0].env < voices[$1].env } ?? 0
        voices[slot] = Voice(sample: sample, position: 0, step: step, amp: velocity,
                             env: attack ? 0 : 1, target: 1, tag: tag, active: true)
    }

    private func render(_ left: UnsafeMutablePointer<Float>, _ right: UnsafeMutablePointer<Float>, _ n: Int) {
        lock.lock()
        defer { lock.unlock() }
        var done = 0
        while done < n {
            var chunk = n - done
            if playing {
                if framesToStep <= 0 { fireStep() }
                chunk = min(chunk, max(1, Int(framesToStep.rounded(.up))))
            }
            mix(left + done, right + done, chunk)
            if playing { framesToStep -= Double(chunk) }
            done += chunk
        }
        for i in 0 ..< n {
            left[i] = Self.softClip(left[i])
            right[i] = Self.softClip(right[i])
        }
    }

    private func fireStep() {
        for p in pads.indices where pattern[p][nextStep] && !suppressNext[p] {
            startVoice(sample: pads[p], step: pads[p].sampleRate / rate, velocity: 0.9, tag: -1, attack: false)
        }
        suppressNext = [false, false, false, false]
        firedStep = nextStep
        nextStep = (nextStep + 1) % Self.sequencerSteps
        framesToStep += framesPerStep
    }

    private func mix(_ left: UnsafeMutablePointer<Float>, _ right: UnsafeMutablePointer<Float>, _ frames: Int) {
        for v in voices.indices where voices[v].active {
            guard let sample = voices[v].sample, !sample.left.isEmpty else {
                voices[v].active = false
                continue
            }
            var voice = voices[v]
            let count = sample.left.count
            let gain = self.gain
            let attackInc = self.attackInc, releaseDec = self.releaseDec
            sample.left.withUnsafeBufferPointer { l in
                sample.right.withUnsafeBufferPointer { r in
                    for i in 0 ..< frames {
                        if voice.env < voice.target {
                            voice.env = min(voice.target, voice.env + attackInc)
                        } else if voice.env > voice.target {
                            voice.env = max(0, voice.env - releaseDec)
                            if voice.env == 0 { voice.active = false; break }
                        }
                        if voice.position >= Double(count) {
                            guard sample.loops else { voice.active = false; break }
                            voice.position = voice.position.truncatingRemainder(dividingBy: Double(count))
                        }
                        let index = Int(voice.position)
                        let next = index + 1 < count ? index + 1 : (sample.loops ? 0 : index)
                        let frac = Float(voice.position - Double(index))
                        let a = voice.env * voice.amp * gain
                        left[i] += (l[index] + (l[next] - l[index]) * frac) * a
                        right[i] += (r[index] + (r[next] - r[index]) * frac) * a
                        voice.position += voice.step
                    }
                }
            }
            voices[v] = voice
        }
    }

    /// Leaves quiet signals alone and rounds off peaks instead of hard clipping.
    private static func softClip(_ x: Float) -> Float {
        let m = abs(x)
        guard m > 0.8 else { return x }
        let y = 0.8 + 0.2 * tanh((m - 0.8) / 0.2)
        return x < 0 ? -y : y
    }
}
