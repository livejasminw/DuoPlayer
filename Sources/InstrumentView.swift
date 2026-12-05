import SwiftUI

/// A pane playing Chordfield: a header with its settings, and the touch surface.
/// The header stays out of the surface so a long-press on it still toggles the clean screen.
struct InstrumentView: View {
    @ObservedObject var instrument: HarmonyInstrument
    @ObservedObject var pane: PlayerPane
    @ObservedObject var wall: Wall
    let compact: Bool

    private var multi: Bool { wall.count > 1 }

    var body: some View {
        VStack(spacing: 0) {
            if wall.cleanScreen {
                // A thin strip to long-press when everything else is hidden.
                Color.black.frame(height: 14)
            } else {
                header
            }
            InstrumentSurface(instrument: instrument) { wall.focus(pane) }
        }
        .foregroundStyle(.white)
        .tint(.white)
    }

    private var header: some View {
        HStack(spacing: 10) {
            Image(systemName: "pianokeys")
            if !compact {
                Text(HarmonyInstrument.name).font(.subheadline.bold())
            }
            Text("\(HarmonyInstrument.keyNames[instrument.key]) \(instrument.scale.rawValue)")
                .font(.caption)
                .lineLimit(1)
                .foregroundStyle(.white.opacity(0.7))
            Spacer(minLength: 4)
            Button { pane.userMuted.toggle() } label: {
                Image(systemName: pane.isSilent ? "speaker.slash.fill" : "speaker.wave.2.fill")
            }
            .accessibilityLabel(pane.userMuted ? "Unmute" : "Mute")
            if multi {
                Button { wall.solo(pane) } label: {
                    Image(systemName: pane.routedMute ? "headphones" : "headphones.circle.fill")
                }
                .accessibilityLabel("Listen to this pane only")
            }
            menu
        }
        .font(compact ? .footnote : .body)
        .padding(.horizontal, compact ? 6 : 10)
        .frame(height: compact ? 30 : 38)
        .background(Color.white.opacity(0.08))
    }

    private var menu: some View {
        Menu {
            Picker(selection: $instrument.scale) {
                ForEach(HarmonyInstrument.Scale.allCases) { Text($0.rawValue).tag($0) }
            } label: {
                Label("Scale", systemImage: "music.note.list")
            }
            .pickerStyle(.menu)
            Picker(selection: $instrument.key) {
                ForEach(0 ..< 12, id: \.self) { Text(HarmonyInstrument.keyNames[$0]).tag($0) }
            } label: {
                Label("Key", systemImage: "music.quarternote.3")
            }
            .pickerStyle(.menu)
            Picker(selection: $instrument.soundName) {
                ForEach(SoundBank.instruments) { Text($0.name).tag($0.name) }
            } label: {
                Label("Sound", systemImage: "waveform")
            }
            .pickerStyle(.menu)
            Divider()
            Button { pane.close() } label: { Label("Back to video", systemImage: "film") }
            if multi {
                Button(role: .destructive) { wall.remove(pane) } label: {
                    Label("Remove pane", systemImage: "rectangle.badge.minus")
                }
            }
        } label: {
            Image(systemName: "ellipsis.circle")
        }
        .accessibilityLabel("Instrument options")
    }
}

/// The playing surface: drag up and down for the melody, left and right for more voices.
private struct InstrumentSurface: View {
    @ObservedObject var instrument: HarmonyInstrument
    let onTouchDown: () -> Void
    @State private var touch: CGPoint?

    private static let voiceColors: [Color] = [.white, .cyan, .mint, .orange]

    var body: some View {
        GeometryReader { geo in
            let size = geo.size
            Canvas { context, size in
                draw(in: &context, size: size)
            }
            .background(
                LinearGradient(colors: [Color(white: 0.12), Color(white: 0.04)], startPoint: .top, endPoint: .bottom)
            )
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0, coordinateSpace: .local)
                    .onChanged { value in
                        if touch == nil { onTouchDown() }
                        let x = min(max(value.location.x / max(size.width, 1), 0), 1)
                        let y = min(max(1 - value.location.y / max(size.height, 1), 0), 1)
                        touch = CGPoint(x: x, y: y)
                        instrument.touch(x: x, y: y)
                    }
                    .onEnded { _ in
                        touch = nil
                        instrument.release()
                    }
            )
            .accessibilityElement()
            .accessibilityLabel("\(HarmonyInstrument.name) playing surface")
            .accessibilityHint("Drag up and down to change the note, left and right to add harmony voices.")
        }
    }

    private func y(forRow row: Int, height: CGFloat) -> CGFloat {
        let rows = CGFloat(instrument.rowCount - 1)
        return height - CGFloat(row) / rows * height
    }

    private func draw(in context: inout GraphicsContext, size: CGSize) {
        let rows = instrument.rowCount
        // Voice zones: 1 voice at the left edge … 4 at the right.
        for zone in 1 ..< HarmonyInstrument.maxVoices {
            let x = size.width * CGFloat(zone) / CGFloat(HarmonyInstrument.maxVoices)
            context.stroke(Path { $0.move(to: CGPoint(x: x, y: 0)); $0.addLine(to: CGPoint(x: x, y: size.height)) },
                           with: .color(.white.opacity(0.06)), lineWidth: 1)
        }
        for zone in 0 ..< HarmonyInstrument.maxVoices {
            let x = size.width * (CGFloat(zone) + 0.5) / CGFloat(HarmonyInstrument.maxVoices)
            context.draw(Text("\(zone + 1)").font(.caption2).foregroundColor(.white.opacity(0.25)),
                         at: CGPoint(x: x, y: size.height - 10))
        }
        // One line per note of the scale; the key note is brighter.
        for row in 0 ..< rows {
            let lineY = y(forRow: row, height: size.height)
            let key = instrument.isKeyRow(row)
            context.stroke(Path { $0.move(to: CGPoint(x: 0, y: lineY)); $0.addLine(to: CGPoint(x: size.width, y: lineY)) },
                           with: .color(.white.opacity(key ? 0.28 : 0.1)), lineWidth: key ? 1.5 : 1)
        }
        guard let touch else { return }
        let fingerX = touch.x * size.width
        // Each sounding voice: a dot on its row (harmony below the surface sits on the bottom edge).
        for (slot, row) in instrument.activeRows.enumerated() {
            let dotY = max(min(y(forRow: row, height: size.height), size.height - 4), 4)
            let radius: CGFloat = slot == 0 ? 16 : 9
            let color = Self.voiceColors[slot % Self.voiceColors.count]
            let rect = CGRect(x: fingerX - radius, y: dotY - radius, width: radius * 2, height: radius * 2)
            context.fill(Path(ellipseIn: rect.insetBy(dx: -8, dy: -8)), with: .color(color.opacity(0.18)))
            context.fill(Path(ellipseIn: rect), with: .color(color.opacity(slot == 0 ? 0.95 : 0.8)))
        }
        if let melody = instrument.activeNotes.first {
            context.draw(Text(HarmonyInstrument.noteName(melody)).font(.caption.bold()).foregroundColor(.black),
                         at: CGPoint(x: fingerX, y: max(min(y(forRow: instrument.activeRows.first ?? 0, height: size.height), size.height - 4), 4)))
        }
    }
}
