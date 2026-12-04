import SwiftUI
import UniformTypeIdentifiers

struct WallView: View {
    @ObservedObject var wall: Wall
    @State private var barOpen = true
    @State private var urlText = ""

    var body: some View {
        GeometryReader { geo in
            let rows = wall.rows(in: geo.size)
            VStack(spacing: 2) {
                ForEach(rows.indices, id: \.self) { r in
                    HStack(spacing: 2) {
                        ForEach(rows[r]) { pane in
                            PaneView(pane: pane, wall: wall)
                        }
                    }
                }
            }
        }
        .background(Color.black.ignoresSafeArea())
        .overlay(alignment: .top) { bar.padding(.top, 4) }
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
                    Picker("Sound from", selection: $wall.audioMode) {
                        ForEach(Wall.AudioMode.allCases) { Text($0.rawValue).tag($0) }
                    }
                } label: {
                    Image(systemName: wall.audioMode == .focus ? "speaker.wave.2.circle" : "speaker.wave.3.fill")
                }
                .accessibilityLabel("Audio mode")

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
