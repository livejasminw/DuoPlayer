import AVFoundation
import SwiftUI

/// Chordfield: one finger plays a melody with up to three harmony voices underneath,
/// always inside the chosen scale and key.
/// - Up/down sets the melody note (two octaves).
/// - Left/right sets how many voices sound: 1 at the left edge, 4 at the right.
final class HarmonyInstrument: ObservableObject {
    static let name = "Chordfield"
    static let keyNames = ["C", "C♯", "D", "E♭", "E", "F", "F♯", "G", "A♭", "A", "B♭", "B"]
    static let maxVoices = 4

    enum Scale: String, CaseIterable, Identifiable {
        case majorPentatonic = "Major pentatonic"
        case minorPentatonic = "Minor pentatonic"
        case major = "Major"
        case minor = "Minor"
        case dorian = "Dorian"
        case blues = "Blues"
        case wholeTone = "Whole tone"
        case chromatic = "Chromatic"

        var id: Self { self }

        /// Semitones above the key note.
        var steps: [Int] {
            switch self {
            case .majorPentatonic: return [0, 2, 4, 7, 9]
            case .minorPentatonic: return [0, 3, 5, 7, 10]
            case .major: return [0, 2, 4, 5, 7, 9, 11]
            case .minor: return [0, 2, 3, 5, 7, 8, 10]
            case .dorian: return [0, 2, 3, 5, 7, 9, 10]
            case .blues: return [0, 3, 5, 6, 7, 10]
            case .wholeTone: return [0, 2, 4, 6, 8, 10]
            case .chromatic: return Array(0 ..< 12)
            }
        }

        /// Harmony voices, in scale steps below the melody: roughly a third, a fifth and an octave.
        var harmony: [Int] {
            switch steps.count {
            case 5: return [-2, -3, -5]
            case 6: return [-2, -4, -6]
            case 7: return [-2, -4, -7]
            default: return [-4, -7, -12]
            }
        }
    }

    @Published var scale: Scale {
        didSet { UserDefaults.standard.set(scale.rawValue, forKey: "instrument.scale"); release() }
    }
    /// 0 = C … 11 = B.
    @Published var key: Int {
        didSet { UserDefaults.standard.set(key, forKey: "instrument.key"); release() }
    }
    @Published var soundName: String {
        didSet { UserDefaults.standard.set(soundName, forKey: "instrument.sound"); release() }
    }

    /// Sounding voices as rows of the surface (0 = bottom row, `rowCount - 1` = top); melody first.
    /// Harmony voices below the surface have negative rows.
    @Published private(set) var activeRows: [Int] = []
    /// Sounding MIDI notes, melody first.
    @Published private(set) var activeNotes: [Int] = []

    private let core: RenderCore
    private let node: AVAudioSourceNode
    private var sounding: [Int?] = Array(repeating: nil, count: HarmonyInstrument.maxVoices)

    init() {
        let defaults = UserDefaults.standard
        scale = Scale(rawValue: defaults.string(forKey: "instrument.scale") ?? "") ?? .majorPentatonic
        key = defaults.integer(forKey: "instrument.key") % 12
        let saved = defaults.string(forKey: "instrument.sound") ?? ""
        soundName = SoundBank.instruments.contains(where: { $0.name == saved }) ? saved : SoundBank.instruments[0].name
        let core = RenderCore()
        self.core = core
        node = core.makeNode()
        AudioHub.shared.attach(node)
    }

    deinit { stop() }

    var sound: SoundSet { SoundBank.instruments.first { $0.name == soundName } ?? SoundBank.instruments[0] }

    /// Rows on the surface: two octaves of the scale, both ends included.
    var rowCount: Int { scale.steps.count * 2 + 1 }

    /// Silences the instrument and disconnects it from the engine.
    func stop() {
        core.allOff()
        AudioHub.shared.detach(node)
    }

    func setGain(_ gain: Float) { core.setGain(gain) }

    /// `x` and `y` run 0…1, with y = 1 at the top.
    func touch(x: Double, y: Double) {
        let row = Int((min(max(y, 0), 1) * Double(rowCount - 1)).rounded())
        let voices = 1 + min(Self.maxVoices - 1, Int(min(max(x, 0), 0.999) * Double(Self.maxVoices)))
        let rows = [row] + scale.harmony.prefix(voices - 1).map { row + $0 }
        for slot in 0 ..< Self.maxVoices {
            let note = slot < rows.count ? midi(row: rows[slot]) : nil
            guard note != sounding[slot] else { continue }
            core.noteOff(tag: slot)
            if let note {
                let hz = SoundBank.hz(midi: note)
                core.noteOn(tag: slot, sample: sound.sample(for: hz), hz: hz, velocity: slot == 0 ? 0.7 : 0.45)
            }
            sounding[slot] = note
        }
        if activeRows != rows { activeRows = rows }
        let notes = sounding.compactMap { $0 }
        if activeNotes != notes { activeNotes = notes }
    }

    /// Finger lifted: every voice fades out.
    func release() {
        core.allOff()
        sounding = Array(repeating: nil, count: Self.maxVoices)
        activeRows = []
        activeNotes = []
    }

    /// Row 0 is the key note an octave below middle C's octave (C3 in C); the top row is two octaves up.
    func midi(row: Int) -> Int {
        let steps = scale.steps
        let octave = Int((Double(row) / Double(steps.count)).rounded(.down))
        let index = row - octave * steps.count
        return min(max(48 + key + 12 * octave + steps[index], 0), 127)
    }

    /// Whether the row is the key note (drawn brighter).
    func isKeyRow(_ row: Int) -> Bool { row % scale.steps.count == 0 }

    static func noteName(_ midi: Int) -> String { keyNames[midi % 12] + String(midi / 12 - 1) }
}
