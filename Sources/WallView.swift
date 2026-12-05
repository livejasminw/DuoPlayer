import SwiftUI
import UniformTypeIdentifiers

struct WallView: View {
    @ObservedObject var wall: Wall
    @State private var barOpen = true
    @State private var urlText = ""
    @State private var showCleanHint = false

    var body: some View {
        GeometryReader { geo in
            let layout = wall.arrangement(in: geo.size, portrait: isPortrait)
            // Wider gap between the two halves keeps pictures off the crease.
            let outer = layout.columns
                ? AnyLayout(HStackLayout(spacing: 6)) : AnyLayout(VStackLayout(spacing: 6))
            let inner = layout.columns
                ? AnyLayout(VStackLayout(spacing: 2)) : AnyLayout(HStackLayout(spacing: 2))
            outer {
                ForEach(layout.groups.indices, id: \.self) { g in
                    inner {
                        ForEach(layout.groups[g]) { pane in
                            PaneView(pane: pane, wall: wall)
                        }
                    }
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .background(Color.black.ignoresSafeArea())
        .overlay(alignment: .top) {
            if !wall.cleanScreen { bar.padding(.top, 4).transition(.opacity) }
        }
        .overlay {
            if showCleanHint {
                Text("Long-press a video to show controls")
                    .font(.footnote.bold())
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(.ultraThinMaterial, in: Capsule())
                    .foregroundStyle(.white)
                    .environment(\.colorScheme, .dark)
                    .allowsHitTesting(false)
                    .transition(.opacity)
            }
        }
        .onChange(of: wall.cleanScreen) { _, clean in
            if clean { wall.showMixer = false }
            withAnimation { showCleanHint = clean }
            guard clean else { return }
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(2))
                withAnimation(.easeOut(duration: 0.4)) { showCleanHint = false }
            }
        }
        .fileImporter(isPresented: $wall.showFilePicker, allowedContentTypes: [.item]) { result in
            // .item, not .movie: VLC plays MKV, AVI, FLAC, etc. that iOS doesn't classify as movies.
            if case .success(let url) = result { wall.open(url) }
        }
        .alert("Open network stream", isPresented: $wall.showURLPrompt) {
            TextField("https://… rtsp://… smb://…", text: $urlText)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .keyboardType(.URL)
            Button("Play") {
                let text = urlText.trimmingCharacters(in: .whitespacesAndNewlines)
                if let url = URL(string: text), url.scheme != nil { wall.open(url) }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("HTTP(S), HLS, RTSP, RTMP, SMB and anything else VLC can open.")
        }
        .onAppear { UIApplication.shared.isIdleTimerDisabled = true }
    }

    /// Re-read on every layout pass (rotation changes the geometry, which re-runs the body).
    private var isPortrait: Bool {
        let scene = UIApplication.shared.connectedScenes.first { $0 is UIWindowScene } as? UIWindowScene
        return scene?.interfaceOrientation.isLandscape != true
    }

    @ViewBuilder private var bar: some View {
        if barOpen {
            HStack(spacing: 14) {
                Picker("Panes", selection: Binding(get: { wall.count }, set: { wall.setCount($0) })) {
                    ForEach(1 ... Wall.maxPanes, id: \.self) { Text("\($0)").tag($0) }
                }
                .pickerStyle(.segmented)
                .frame(width: 150)

                Button { wall.playAll() } label: { Image(systemName: "play.fill") }
                    .accessibilityLabel("Play all")
                Button { wall.pauseAll() } label: { Image(systemName: "pause.fill") }
                    .accessibilityLabel("Pause all")

                Menu {
                    Picker("Split", selection: $wall.splitMode) {
                        ForEach(Wall.SplitMode.allCases) { Text($0.rawValue).tag($0) }
                    }
                } label: {
                    Image(systemName: wall.splitMode == .stacked ? "rectangle.split.1x2" : "rectangle.split.2x1")
                }
                .accessibilityLabel("Split direction")

                Button { wall.showMixer.toggle() } label: {
                    Image(systemName: wall.audioMode == .focus ? "speaker.wave.2.circle" : "slider.vertical.3")
                }
                .accessibilityLabel("Audio mixer")
                .popover(isPresented: $wall.showMixer) {
                    MixerView(wall: wall)
                        .presentationCompactAdaptation(.popover)
                }

                Button { withAnimation { wall.cleanScreen = true } } label: { Image(systemName: "eye.slash") }
                    .accessibilityLabel("Hide all controls")

                Button { withAnimation { barOpen = false } } label: { Image(systemName: "chevron.up") }
                    .accessibilityLabel("Hide toolbar")
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(.ultraThinMaterial, in: Capsule())
            .foregroundStyle(.white)
            .environment(\.colorScheme, .dark)
        } else {
            Button { withAnimation { barOpen = true } } label: {
                Image(systemName: "square.grid.2x2")
                    .padding(8)
                    .background(.ultraThinMaterial, in: Circle())
            }
            .foregroundStyle(.white)
            .accessibilityLabel("Show toolbar")
        }
    }
}
