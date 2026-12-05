import SwiftUI

/// One tile of the wall: the video plus its own, independent controls, or a Chordfield instrument.
struct PaneView: View {
    @ObservedObject var pane: PlayerPane
    @ObservedObject var wall: Wall
    @State private var controlsVisible = true
    @State private var hideTask: Task<Void, Never>?
    @State private var pinchStart: ZoomStart?
    @State private var dragStart: CGPoint?

    private struct ZoomStart { var zoom: CGFloat; var pan: CGPoint }

    private var focused: Bool { wall.focusedID == pane.id }
    private var multi: Bool { wall.count > 1 }
    private static let speeds: [Float] = [0.5, 0.75, 1, 1.25, 1.5, 2]

    var body: some View {
        GeometryReader { geo in
            let compact = geo.size.width < 300 || geo.size.height < 170
            // Nine panes on a phone: keep only play/pause and the seek bar.
            let tiny = geo.size.width < 200 || geo.size.height < 130
            ZStack {
                if let instrument = pane.instrument {
                    InstrumentView(instrument: instrument, pane: pane, wall: wall, compact: compact)
                } else {
                    VLCVideoView(pane: pane)

                    if !pane.hasMedia {
                        emptyState(compact: compact)
                    } else if controlsVisible && !wall.cleanScreen {
                        controls(compact: compact, tiny: tiny).transition(.opacity)
                    }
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
                guard !wall.cleanScreen else { return }
                let show = !controlsVisible
                withAnimation(.easeInOut(duration: 0.2)) { controlsVisible = show }
                if show { poke() }
            }
            // Long-press anywhere on a video: hide or show every icon on screen.
            .onLongPressGesture(minimumDuration: 0.6) {
                UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                let clean = !wall.cleanScreen
                withAnimation(.easeInOut(duration: 0.2)) { wall.cleanScreen = clean }
                if !clean {
                    controlsVisible = true
                    poke()
                }
            }
            // An instrument pane uses the drag for playing, so no zoom there.
            .gesture(zoomGesture(in: geo.size), including: pane.instrument == nil ? .all : .subviews)
        }
        .overlay {
            if multi && focused && !wall.cleanScreen {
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
                Button { wall.pickFile(for: pane) } label: { emptyLabel("File", "folder", compact) }
                Button { wall.promptURL(for: pane) } label: { emptyLabel("URL", "link", compact) }
                Button { pane.startInstrument(); wall.focus(pane) } label: {
                    emptyLabel("Instrument", "pianokeys", compact)
                }
                .accessibilityLabel("Play an instrument in this pane")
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

    @ViewBuilder private func emptyLabel(_ title: String, _ icon: String, _ compact: Bool) -> some View {
        if compact {
            Image(systemName: icon).accessibilityLabel(title)
        } else {
            Label(title, systemImage: icon)
        }
    }

    // MARK: Controls

    private func controls(compact: Bool, tiny: Bool) -> some View {
        ZStack {
            LinearGradient(
                colors: [.black.opacity(0.65), .clear, .clear, .black.opacity(0.75)],
                startPoint: .top, endPoint: .bottom
            )
            .allowsHitTesting(false)

            VStack(spacing: compact ? 4 : 8) {
                topBar(compact: compact)
                Spacer(minLength: 0)
                ZStack {
                    transport(compact: compact, tiny: tiny)
                    if !tiny {
                        HStack {
                            Spacer()
                            zoomStrip(compact: compact)
                        }
                    }
                }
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
            Button { pane.startInstrument(); wall.focus(pane) } label: {
                Label("Play an instrument here", systemImage: "pianokeys")
            }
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

    private func transport(compact: Bool, tiny: Bool) -> some View {
        HStack(spacing: compact ? 20 : 36) {
            if !tiny {
                Button { pane.skip(seconds: -10); poke() } label: { Image(systemName: "gobackward.10") }
                    .font(compact ? .body : .title2)
            }
            Button { pane.togglePlay(); poke() } label: {
                Image(systemName: pane.isPlaying ? "pause.fill" : "play.fill")
            }
            .font(compact ? .title2 : .largeTitle)
            if !tiny {
                Button { pane.skip(seconds: 10); poke() } label: { Image(systemName: "goforward.10") }
                    .font(compact ? .body : .title2)
            }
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

    // MARK: Zoom

    private var spd: Double { wall.dollySpeed.secondsPerDoubling }

    private static func zoomText(_ z: CGFloat) -> String {
        z < 9.95 ? String(format: "%.1fx", z) : String(format: "%.0fx", z)
    }

    /// Hold + to dolly in, hold − to dolly out; the readout opens the presets.
    private func zoomStrip(compact: Bool) -> some View {
        VStack(spacing: compact ? 4 : 10) {
            Button {} label: { Image(systemName: "plus.magnifyingglass").padding(4) }
                .buttonStyle(HoldStyle { pressed in
                    if pressed { pane.beginDolly(zoomingIn: true, secondsPerDoubling: spd) } else { pane.endDolly() }
                    poke()
                })
                .accessibilityLabel("Hold to dolly in")

            Menu {
                ForEach(PlayerPane.zoomPresets, id: \.self) { z in
                    Button { pane.dolly(to: z, secondsPerDoubling: spd); poke() } label: {
                        Text(z == 1 ? "1x (reset)" : Self.zoomText(z))
                    }
                }
                Divider()
                Button { wall.dollyAll(to: pane.zoom) } label: {
                    Label("Match all panes to \(Self.zoomText(pane.zoom))", systemImage: "square.grid.2x2")
                }
                Picker(selection: $wall.dollySpeed) {
                    ForEach(Wall.DollySpeed.allCases) { Text($0.rawValue).tag($0) }
                } label: {
                    Label("Dolly speed", systemImage: "gauge.with.dots.needle.50percent")
                }
                .pickerStyle(.menu)
            } label: {
                Text(Self.zoomText(pane.zoom))
                    .font(.caption.monospacedDigit().bold())
                    .padding(.horizontal, 6)
                    .padding(.vertical, 3)
                    .background(.black.opacity(0.45), in: Capsule())
            }
            .accessibilityLabel("Zoom presets")

            Button {} label: { Image(systemName: "minus.magnifyingglass").padding(4) }
                .buttonStyle(HoldStyle { pressed in
                    if pressed { pane.beginDolly(zoomingIn: false, secondsPerDoubling: spd) } else { pane.endDolly() }
                    poke()
                })
                .accessibilityLabel("Hold to dolly out")
        }
        .font(compact ? .body : .title3)
        .onDisappear { pane.endDolly() }
    }

    /// Pinch to zoom around your fingers; drag to move around a zoomed picture.
    private func zoomGesture(in size: CGSize) -> some Gesture {
        let pinch = MagnifyGesture()
            .onChanged { value in
                let start = pinchStart ?? ZoomStart(zoom: pane.videoView.zoom, pan: pane.pan)
                if pinchStart == nil {
                    pinchStart = start
                    wall.focus(pane)
                }
                let focus = CGPoint(x: value.startLocation.x - size.width / 2,
                                    y: value.startLocation.y - size.height / 2)
                pane.setZoom(start.zoom * value.magnification, from: (zoom: start.zoom, pan: start.pan), focus: focus)
            }
            .onEnded { _ in pinchStart = nil }
        let drag = DragGesture(minimumDistance: 8)
            .onChanged { value in
                guard pinchStart == nil, pane.videoView.zoom > 1 else { return }
                let start = dragStart ?? pane.pan
                if dragStart == nil { dragStart = start }
                pane.setPan(CGPoint(x: start.x + value.translation.width, y: start.y + value.translation.height))
            }
            .onEnded { _ in dragStart = nil }
        return pinch.simultaneously(with: drag)
    }

    /// Restart the auto-hide timer.
    private func poke() {
        hideTask?.cancel()
        hideTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(4))
            guard !Task.isCancelled, pane.isPlaying, !pane.isDollying else {
                if !Task.isCancelled, pane.isDollying { poke() }
                return
            }
            withAnimation(.easeOut(duration: 0.25)) { controlsVisible = false }
        }
    }
}

/// A button style that reports press and release, for hold-to-dolly.
private struct HoldStyle: ButtonStyle {
    let onPress: (Bool) -> Void

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.5 : 1)
            .onChange(of: configuration.isPressed) { _, pressed in onPress(pressed) }
    }
}
