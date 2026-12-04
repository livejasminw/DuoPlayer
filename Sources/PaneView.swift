import SwiftUI

/// One tile of the wall: the video plus its own, independent controls.
struct PaneView: View {
    @ObservedObject var pane: PlayerPane
    @ObservedObject var wall: Wall
    @State private var controlsVisible = true
    @State private var hideTask: Task<Void, Never>?

    private var focused: Bool { wall.focusedID == pane.id }
    private var multi: Bool { wall.count > 1 }
    private static let speeds: [Float] = [0.5, 0.75, 1, 1.25, 1.5, 2]

    var body: some View {
        GeometryReader { geo in
            let compact = geo.size.width < 300 || geo.size.height < 170
            ZStack {
                VLCVideoView(pane: pane)

                if !pane.hasMedia {
                    emptyState(compact: compact)
                } else if controlsVisible {
                    controls(compact: compact).transition(.opacity)
                }

                if let message = pane.errorMessage {
                    Text(message)
                        .font(.caption)
                        .padding(8)
                        .background(.red.opacity(0.8), in: RoundedRectangle(cornerRadius: 8))
                        .foregroundStyle(.white)
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .contentShape(Rectangle())
            .onTapGesture {
                wall.focus(pane)
                let show = !controlsVisible
                withAnimation(.easeInOut(duration: 0.2)) { controlsVisible = show }
                if show { poke() }
            }
        }
        .overlay {
            if multi && focused {
                Rectangle().strokeBorder(Color.accentColor, lineWidth: 2).allowsHitTesting(false)
            }
        }
        .onChange(of: pane.isPlaying) { _, playing in
            if playing {
                poke()
            } else {
                withAnimation { controlsVisible = true }
            }
        }
    }

    // MARK: Empty

    private func emptyState(compact: Bool) -> some View {
        VStack(spacing: compact ? 6 : 12) {
            Image(systemName: "film.stack")
                .font(.system(size: compact ? 22 : 34))
                .foregroundStyle(.white.opacity(0.5))
            if !compact { Text("Empty pane").font(.headline) }
            HStack {
                Button { wall.pickFile(for: pane) } label: { Label("File", systemImage: "folder") }
                Button { wall.promptURL(for: pane) } label: { Label("URL", systemImage: "link") }
            }
            .buttonStyle(.bordered)
            .controlSize(compact ? .small : .regular)
            if multi {
                Button("Remove pane", role: .destructive) { wall.remove(pane) }
                    .font(.caption)
            }
        }
        .foregroundStyle(.white)
    }

    // MARK: Controls

    private func controls(compact: Bool) -> some View {
        ZStack {
            LinearGradient(
                colors: [.black.opacity(0.65), .clear, .clear, .black.opacity(0.75)],
                startPoint: .top, endPoint: .bottom
            )
            .allowsHitTesting(false)

            VStack(spacing: compact ? 4 : 8) {
                topBar(compact: compact)
                Spacer(minLength: 0)
                transport(compact: compact)
                Spacer(minLength: 0)
                bottomBar(compact: compact)
            }
            .padding(compact ? 6 : 10)
        }
        .foregroundStyle(.white)
        .tint(.white)
    }

    private func topBar(compact: Bool) -> some View {
        HStack(spacing: 10) {
            Text(pane.title)
                .font(compact ? .caption.bold() : .subheadline.bold())
                .lineLimit(1)
            if pane.rate != 1 {
                Text(String(format: "%gx", pane.rate)).font(.caption2.monospacedDigit())
            }
            Spacer(minLength: 4)
            if multi {
                Button { wall.solo(pane); poke() } label: {
                    Image(systemName: pane.routedMute ? "headphones" : "headphones.circle.fill")
                }
                .accessibilityLabel("Listen to this pane only")
            }
            menu
        }
        .font(compact ? .footnote : .body)
    }

    private var menu: some View {
        Menu {
            Button { wall.pickFile(for: pane) } label: { Label("Open file…", systemImage: "folder") }
            Button { wall.promptURL(for: pane) } label: { Label("Open stream URL…", systemImage: "link") }
            Toggle(isOn: $pane.loops) { Label("Loop", systemImage: "repeat") }
            Picker(selection: $pane.rate) {
                ForEach(Self.speeds, id: \.self) { Text(String(format: "%gx", $0)).tag($0) }
            } label: {
                Label("Speed", systemImage: "speedometer")
            }
            .pickerStyle(.menu)
            Divider()
            Button(role: .destructive) { pane.close() } label: { Label("Close media", systemImage: "xmark") }
            if multi {
                Button(role: .destructive) { wall.remove(pane) } label: {
                    Label("Remove pane", systemImage: "rectangle.badge.minus")
                }
            }
        } label: {
            Image(systemName: "ellipsis.circle")
        }
        .accessibilityLabel("Pane options")
    }

    private func transport(compact: Bool) -> some View {
        HStack(spacing: compact ? 20 : 36) {
            Button { pane.skip(seconds: -10); poke() } label: { Image(systemName: "gobackward.10") }
                .font(compact ? .body : .title2)
            Button { pane.togglePlay(); poke() } label: {
                Image(systemName: pane.isPlaying ? "pause.fill" : "play.fill")
            }
            .font(compact ? .title2 : .largeTitle)
            Button { pane.skip(seconds: 10); poke() } label: { Image(systemName: "goforward.10") }
                .font(compact ? .body : .title2)
        }
    }

    private func bottomBar(compact: Bool) -> some View {
        VStack(spacing: 2) {
            Slider(
                value: Binding(get: { Double(pane.position) }, set: { pane.scrub(to: Float($0)) }),
                in: 0 ... 1,
                onEditingChanged: { editing in
                    editing ? pane.beginScrub() : pane.endScrub()
                    poke()
                }
            )
            .disabled(pane.durationMs == 0) // live streams aren't seekable

            HStack(spacing: 10) {
                Text(pane.elapsedMs.clock)
                Button { pane.userMuted.toggle(); poke() } label: {
                    Image(systemName: pane.isSilent ? "speaker.slash.fill" : "speaker.wave.2.fill")
                }
                .accessibilityLabel(pane.userMuted ? "Unmute" : "Mute")
                if !compact {
                    Slider(
                        value: Binding(get: { Double(pane.volume) }, set: { pane.volume = Int32($0) }),
                        in: 0 ... 150,
                        onEditingChanged: { _ in poke() }
                    )
                    .frame(maxWidth: 140)
                }
                Spacer(minLength: 0)
                Text(pane.durationMs > 0 ? pane.durationMs.clock : "LIVE")
            }
            .font(.caption.monospacedDigit())
        }
    }

    /// Restart the auto-hide timer.
    private func poke() {
        hideTask?.cancel()
        hideTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(4))
            guard !Task.isCancelled, pane.isPlaying else { return }
            withAnimation(.easeOut(duration: 0.25)) { controlsVisible = false }
        }
    }
}
