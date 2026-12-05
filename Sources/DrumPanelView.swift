import SwiftUI

/// The hidden drum panel: four pads (A, B, X, Y) and their 16-step pattern.
/// Tap a pad to play it, tap a step to switch it on or off.
struct DrumPanelView: View {
    @ObservedObject var drums: DrumMachine

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            header
            ForEach(0 ..< 4, id: \.self) { pad in
                row(pad)
            }
        }
        .padding(12)
        .frame(maxWidth: 620)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16))
        .foregroundStyle(.white)
        .environment(\.colorScheme, .dark)
    }

    private var header: some View {
        HStack(spacing: 12) {
            Text("Pads").font(.headline)
            Button { drums.togglePlay() } label: {
                Image(systemName: drums.isPlaying ? "stop.fill" : "play.fill")
            }
            .accessibilityLabel(drums.isPlaying ? "Stop sequencer" : "Start sequencer")
            Button { drums.isRecording.toggle() } label: {
                Image(systemName: drums.isRecording ? "record.circle.fill" : "record.circle")
                    .foregroundStyle(drums.isRecording ? Color.red : Color.white)
            }
            .accessibilityLabel(drums.isRecording ? "Stop recording" : "Record pad hits")
            Stepper(value: $drums.bpm, in: 40 ... 240, step: 5) {
                Text("\(Int(drums.bpm)) BPM").font(.caption.monospacedDigit())
            }
            .fixedSize()
            Spacer(minLength: 0)
            Text(drums.controllerName ?? "No controller")
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            Button("Clear") { drums.clear() }.font(.caption)
            Button { drums.togglePanel() } label: { Image(systemName: "xmark.circle.fill") }
                .accessibilityLabel("Hide pads")
        }
    }

    private func row(_ pad: Int) -> some View {
        let color = DrumMachine.buttonColors[pad]
        return HStack(spacing: 3) {
            Button { drums.hit(pad) } label: {
                HStack(spacing: 4) {
                    Text(DrumMachine.buttonNames[pad])
                        .font(.caption.bold())
                        .frame(width: 18, height: 18)
                        .background(color.opacity(drums.lit[pad] ? 1 : 0.7), in: Circle())
                        .foregroundStyle(.black)
                    Text(drums.padNames[pad])
                        .font(.caption)
                        .lineLimit(1)
                        .frame(width: 52, alignment: .leading)
                }
                .padding(.vertical, 3)
                .padding(.horizontal, 4)
                .background(color.opacity(drums.lit[pad] ? 0.45 : 0), in: RoundedRectangle(cornerRadius: 6))
            }
            .accessibilityLabel("Play \(drums.padNames[pad])")

            ForEach(0 ..< DrumMachine.steps, id: \.self) { step in
                let on = drums.pattern[pad][step]
                let current = step == drums.playhead
                RoundedRectangle(cornerRadius: 3)
                    .fill(on ? color.opacity(current ? 1 : 0.75) : Color.white.opacity(step % 4 == 0 ? 0.18 : 0.1))
                    .overlay(
                        RoundedRectangle(cornerRadius: 3)
                            .strokeBorder(Color.white.opacity(current ? 0.9 : 0), lineWidth: 1.5)
                    )
                    .frame(maxWidth: .infinity)
                    .frame(height: 22)
                    .contentShape(Rectangle())
                    .onTapGesture { drums.toggle(pad: pad, step: step) }
                    .accessibilityLabel("\(drums.padNames[pad]) step \(step + 1), \(on ? "on" : "off")")
                    .accessibilityAddTraits(.isButton)
            }
        }
    }
}
