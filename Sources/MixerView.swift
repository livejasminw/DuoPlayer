import SwiftUI

/// Every pane's sound in one place: hear them all at once and set each one's level.
struct MixerView: View {
    @ObservedObject var wall: Wall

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

            ForEach(Array(wall.panes.enumerated()), id: \.element.id) { index, pane in
                MixerRow(pane: pane, number: index + 1, focused: wall.focusedID == pane.id)
            }
        }
        .padding(16)
        .frame(minWidth: 300, idealWidth: 340)
        .environment(\.colorScheme, .dark)
    }
}

private struct MixerRow: View {
    @ObservedObject var pane: PlayerPane
    let number: Int
    let focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Text("\(number)")
                    .font(.caption.bold())
                    .frame(width: 20, height: 20)
                    .background(focused ? Color.accentColor : Color.white.opacity(0.2), in: Circle())
                Text(pane.hasMedia ? pane.title : "Empty")
                    .font(.subheadline)
                    .lineLimit(1)
                    .foregroundStyle(pane.hasMedia ? .primary : .secondary)
                Spacer()
                if pane.routedMute {
                    Text("not focused").font(.caption2).foregroundStyle(.secondary)
                }
                Text("\(pane.volume)%")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .frame(width: 44, alignment: .trailing)
            }
            HStack(spacing: 10) {
                Button { pane.userMuted.toggle() } label: {
                    Image(systemName: pane.isSilent ? "speaker.slash.fill" : "speaker.wave.2.fill")
                        .frame(width: 26)
                }
                .accessibilityLabel(pane.userMuted ? "Unmute pane \(number)" : "Mute pane \(number)")
                Slider(
                    value: Binding(get: { Double(pane.volume) }, set: { pane.volume = Int32($0.rounded()) }),
                    in: 0 ... 150
                )
                .accessibilityLabel("Pane \(number) volume")
            }
            .opacity(pane.isSilent ? 0.55 : 1)
        }
    }
}
