import SwiftUI

/// Every pane's sound in one place: hear them all at once and set each one's level.
/// The drums get their own row once their panel has been opened.
struct MixerView: View {
    @ObservedObject var wall: Wall
    @ObservedObject var drums: DrumMachine

    private static let rowHeight: CGFloat = 58

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Mixer").font(.headline)
                Spacer()
                Button("Reset") { wall.resetMix() }
                    .font(.subheadline)
            }

            Picker("Sound from", selection: $wall.audioMode) {
                Text("Mix all").tag(Wall.AudioMode.mix)
                Text("Focused only").tag(Wall.AudioMode.focus)
            }
            .pickerStyle(.segmented)

            // Nine panes don't fit in a popover on a phone, so the rows scroll.
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    ForEach(Array(wall.panes.enumerated()), id: \.element.id) { index, pane in
                        PaneMixerRow(pane: pane, number: index + 1, focused: wall.focusedID == pane.id)
                    }
                    if drums.revealed {
                        MixerRow(
                            badge: "🥁", highlighted: false, title: "Drum pads", dimTitle: false, note: nil,
                            volume: $drums.volume, muted: $drums.muted, silent: drums.muted, name: "drums"
                        )
                    }
                }
            }
            .frame(height: min(CGFloat(wall.count + (drums.revealed ? 1 : 0)) * Self.rowHeight, 380))
        }
        .padding(16)
        .frame(minWidth: 300, idealWidth: 340)
        .environment(\.colorScheme, .dark)
    }
}

private struct PaneMixerRow: View {
    @ObservedObject var pane: PlayerPane
    let number: Int
    let focused: Bool

    var body: some View {
        MixerRow(
            badge: "\(number)", highlighted: focused, title: pane.mixerTitle ?? "Empty", dimTitle: pane.mixerTitle == nil,
            note: pane.routedMute ? "not focused" : nil,
            volume: $pane.volume, muted: $pane.userMuted, silent: pane.isSilent, name: "pane \(number)"
        )
    }
}

private struct MixerRow: View {
    let badge: String
    let highlighted: Bool
    let title: String
    let dimTitle: Bool
    let note: String?
    @Binding var volume: Int32
    @Binding var muted: Bool
    let silent: Bool
    /// For VoiceOver: "pane 3", "drums".
    let name: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Text(badge)
                    .font(.caption.bold())
                    .frame(width: 20, height: 20)
                    .background(highlighted ? Color.accentColor : Color.white.opacity(0.2), in: Circle())
                Text(title)
                    .font(.subheadline)
                    .lineLimit(1)
                    .foregroundStyle(dimTitle ? .secondary : .primary)
                Spacer()
                if let note {
                    Text(note).font(.caption2).foregroundStyle(.secondary)
                }
                Text("\(volume)%")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .frame(width: 44, alignment: .trailing)
            }
            HStack(spacing: 10) {
                Button { muted.toggle() } label: {
                    Image(systemName: silent ? "speaker.slash.fill" : "speaker.wave.2.fill")
                        .frame(width: 26)
                }
                .accessibilityLabel(muted ? "Unmute \(name)" : "Mute \(name)")
                Slider(
                    value: Binding(get: { Double(volume) }, set: { volume = Int32($0.rounded()) }),
                    in: 0 ... 150
                )
                .accessibilityLabel("\(name.prefix(1).uppercased() + name.dropFirst()) volume")
            }
            .opacity(silent ? 0.55 : 1)
        }
    }
}
