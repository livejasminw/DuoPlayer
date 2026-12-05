import AVFoundation

/// A decoded sound, ready to play at any pitch.
final class Sample {
    let left: [Float]
    let right: [Float]
    let sampleRate: Double
    /// The pitch the sound was recorded at.
    let rootHz: Double
    /// Built-in waveforms repeat for as long as the note is held; recordings play once.
    let loops: Bool

    init(left: [Float], right: [Float], sampleRate: Double, rootHz: Double, loops: Bool) {
        self.left = left
        self.right = right
        self.sampleRate = sampleRate
        self.rootHz = rootHz
        self.loops = loops
    }
}

/// One instrument sound: one or more recorded notes.
struct SoundSet: Identifiable {
    let name: String
    let samples: [Sample]
    var id: String { name }

    /// The recording closest in pitch, so it's stretched as little as possible.
    func sample(for hz: Double) -> Sample {
        samples.min { abs(log2($0.rootHz / hz)) < abs(log2($1.rootHz / hz)) } ?? samples[0]
    }
}

/// Loads the sounds bundled from the project's `Sounds` folder (see Sounds/README.md),
/// with built-in chip waves and synthesized drums when it's empty.
enum SoundBank {
    static let audioExtensions: Set<String> = ["wav", "wave", "aif", "aiff", "caf", "m4a", "mp3"]
    private static let folder = Bundle.main.resourceURL?.appendingPathComponent("Sounds", isDirectory: true)

    /// Your sounds first, then the built-in ones.
    static let instruments: [SoundSet] = loadInstruments() + [
        SoundSet(name: "Chip pulse", samples: [wave(pulse: true)]),
        SoundSet(name: "Chip triangle", samples: [wave(pulse: false)]),
    ]

    /// Pads A, B, X, Y.
    static let drums: [(name: String, sample: Sample)] = loadDrums()

    static func hz(midi: Int) -> Double { 440 * pow(2, Double(midi - 69) / 12) }

    // MARK: Loading

    private static func loadInstruments() -> [SoundSet] {
        guard let dir = folder?.appendingPathComponent("Instruments", isDirectory: true) else { return [] }
        var sets: [SoundSet] = []
        for url in contents(of: dir) {
            if isDirectory(url) {
                let samples = audioFiles(in: url).compactMap { file in
                    load(file, rootHz: hz(midi: noteNumber(in: file.deletingPathExtension().lastPathComponent) ?? 60))
                }
                if !samples.isEmpty { sets.append(SoundSet(name: url.lastPathComponent, samples: samples)) }
            } else if audioExtensions.contains(url.pathExtension.lowercased()) {
                let name = url.deletingPathExtension().lastPathComponent
                if let sample = load(url, rootHz: hz(midi: noteNumber(in: name) ?? 60)) {
                    sets.append(SoundSet(name: name, samples: [sample]))
                }
            }
        }
        return sets
    }

    private static func loadDrums() -> [(name: String, sample: Sample)] {
        var pads: [(name: String, sample: Sample)] = []
        if let dir = folder?.appendingPathComponent("Drums", isDirectory: true) {
            for url in audioFiles(in: dir) where pads.count < 4 {
                guard let sample = load(url, rootHz: 440) else { continue }
                pads.append((padName(url.deletingPathExtension().lastPathComponent), sample))
            }
        }
        let builtIn = ["Kick", "Snare", "Hat", "Clap"]
        while pads.count < 4 {
            pads.append((builtIn[pads.count], synthDrum(pads.count)))
        }
        return pads
    }

    private static func contents(of dir: URL) -> [URL] {
        let urls = (try? FileManager.default.contentsOfDirectory(
            at: dir, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles])) ?? []
        return urls.sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
    }

    private static func audioFiles(in dir: URL) -> [URL] {
        contents(of: dir).filter { !isDirectory($0) && audioExtensions.contains($0.pathExtension.lowercased()) }
    }

    private static func isDirectory(_ url: URL) -> Bool {
        (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true
    }

    /// "1 Kick" → "Kick".
    private static func padName(_ name: String) -> String {
        let trimmed = name.drop { $0.isNumber || $0 == " " || $0 == "_" || $0 == "-" || $0 == "." }
        return trimmed.isEmpty ? name : String(trimmed)
    }

    /// Reads a file, drops the silence before the sound starts, and keeps at most 8 seconds.
    private static func load(_ url: URL, rootHz: Double) -> Sample? {
        guard let file = try? AVAudioFile(forReading: url) else { return nil }
        let format = file.processingFormat // always Float32, one buffer per channel
        let frames = AVAudioFrameCount(min(file.length, AVAudioFramePosition(format.sampleRate * 8)))
        guard frames > 0, let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames) else { return nil }
        do { try file.read(into: buffer, frameCount: frames) } catch { return nil }
        guard let data = buffer.floatChannelData else { return nil }
        let n = Int(buffer.frameLength)
        var left = Array(UnsafeBufferPointer(start: data[0], count: n))
        var right = format.channelCount > 1 ? Array(UnsafeBufferPointer(start: data[1], count: n)) : left
        if let start = left.indices.first(where: { abs(left[$0]) > 0.001 || abs(right[$0]) > 0.001 }), start > 0 {
            left.removeFirst(start)
            right.removeFirst(start)
        }
        guard !left.isEmpty else { return nil }
        return Sample(left: left, right: right, sampleRate: format.sampleRate, rootHz: rootHz, loops: false)
    }

    /// The note in a file name: "C4", "F#3", "Eb5", "Bass C2", or a MIDI number like "60". C4 = 60.
    static func noteNumber(in name: String) -> Int? {
        if let n = Int(name), (0 ... 127).contains(n) { return n }
        let ns = name as NSString
        let all = NSRange(location: 0, length: ns.length)
        let notePattern = try! NSRegularExpression(pattern: "(?:^|[^A-Za-z])([A-Ga-g])(#|♯|b|♭|s)?(-?[0-9])(?![0-9])")
        if let m = notePattern.matches(in: name, range: all).last {
            let letter = ns.substring(with: m.range(at: 1)).uppercased()
            let accidental = m.range(at: 2).location == NSNotFound ? "" : ns.substring(with: m.range(at: 2))
            guard let octave = Int(ns.substring(with: m.range(at: 3))),
                  let base = ["C": 0, "D": 2, "E": 4, "F": 5, "G": 7, "A": 9, "B": 11][letter] else { return nil }
            let shift = ["#", "♯", "s"].contains(accidental) ? 1 : (["b", "♭"].contains(accidental) ? -1 : 0)
            let midi = (octave + 1) * 12 + base + shift
            return (0 ... 127).contains(midi) ? midi : nil
        }
        let numberPattern = try! NSRegularExpression(pattern: "(?:^|[^0-9])([0-9]{2,3})$")
        if let m = numberPattern.firstMatch(in: name, range: all),
           let n = Int(ns.substring(with: m.range(at: 1))), (0 ... 127).contains(n) {
            return n
        }
        return nil
    }

    // MARK: Built-in sounds

    private static let builtInRate = 44_100.0

    /// One cycle of a chip-style wave, repeated while the note is held.
    private static func wave(pulse: Bool) -> Sample {
        let n = 2048
        var table = [Float](repeating: 0, count: n)
        for i in 0 ..< n {
            let p = Float(i) / Float(n)
            table[i] = pulse
                ? (p < 0.25 ? 0.75 : -0.25) * 0.45   // 25 % pulse, centred on zero
                : (p < 0.5 ? 4 * p - 1 : 3 - 4 * p) * 0.55
        }
        return Sample(left: table, right: table, sampleRate: builtInRate, rootHz: builtInRate / Double(n), loops: true)
    }

    /// 0 kick, 1 snare, 2 hat, 3 clap.
    private static func synthDrum(_ kind: Int) -> Sample {
        let sr = builtInRate
        let length = [0.35, 0.25, 0.09, 0.3][kind]
        var seed: UInt32 = 0x1234_5678 &+ UInt32(kind)
        func noise() -> Float {
            seed = seed &* 1_664_525 &+ 1_013_904_223
            return Float(seed >> 8) / Float(1 << 23) - 1
        }
        var out = [Float](repeating: 0, count: Int(sr * length))
        var phase = 0.0
        var previous: Float = 0
        for i in out.indices {
            let t = Double(i) / sr
            switch kind {
            case 0:
                phase += 2 * .pi * (45 + 110 * exp(-t * 30)) / sr
                out[i] = Float(sin(phase) * exp(-t * 7)) * 0.9
            case 1:
                out[i] = noise() * 0.5 * Float(exp(-t * 22)) + Float(sin(2 * .pi * 185 * t) * exp(-t * 35)) * 0.4
            case 2:
                let n = noise()
                out[i] = (n - previous) * 0.35 * Float(exp(-t * 55))
                previous = n
            default:
                let env = t < 0.03 ? exp(-t.truncatingRemainder(dividingBy: 0.01) * 300) : exp(-(t - 0.03) * 18)
                out[i] = noise() * 0.5 * Float(env)
            }
        }
        return Sample(left: out, right: out, sampleRate: sr, rootHz: 440, loops: false)
    }
}
