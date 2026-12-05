import SwiftUI

/// The set of 1–9 panes on screen, which one is focused, how audio is routed, and the drum pads.
final class Wall: ObservableObject {
    enum AudioMode: String, CaseIterable, Identifiable {
        case focus = "Focused pane only"
        case mix = "All panes"
        var id: Self { self }
    }

    /// Past about 6 panes of 1080p video, the phone's decoder may start dropping frames.
    static let maxPanes = 9

    /// The hidden drum pads (Xbox controller: hold View + Menu to show them).
    let drums = DrumMachine()

    @Published private(set) var panes: [PlayerPane]
    @Published private(set) var focusedID: UUID
    /// Defaults to mixing every pane; each pane's level is set in the mixer.
    @Published var audioMode: AudioMode =
        AudioMode(rawValue: UserDefaults.standard.string(forKey: "audioMode") ?? "") ?? .mix {
        didSet {
            UserDefaults.standard.set(audioMode.rawValue, forKey: "audioMode")
            routeAudio()
        }
    }

    /// Clean screen: hides the toolbar and every pane's controls. Long-press a pane to toggle.
    @Published var cleanScreen = false
    @Published var showMixer = false

    enum DollySpeed: String, CaseIterable, Identifiable {
        case slow = "Slow", medium = "Medium", fast = "Fast"
        var id: Self { self }
        /// How long each doubling of zoom takes (1× → 10× is ~3.3 doublings).
        var secondsPerDoubling: Double {
            switch self {
            case .slow: return 1.2
            case .medium: return 0.6
            case .fast: return 0.25
            }
        }
    }

    @Published var dollySpeed: DollySpeed =
        DollySpeed(rawValue: UserDefaults.standard.string(forKey: "dollySpeed") ?? "") ?? .medium {
        didSet { UserDefaults.standard.set(dollySpeed.rawValue, forKey: "dollySpeed") }
    }

    enum SplitMode: String, CaseIterable, Identifiable {
        case auto = "Auto (along the hinge)"
        case sideBySide = "Side by side"
        case stacked = "Top and bottom"
        var id: Self { self }
    }

    @Published var splitMode: SplitMode =
        SplitMode(rawValue: UserDefaults.standard.string(forKey: "splitMode") ?? "") ?? .auto {
        didSet { UserDefaults.standard.set(splitMode.rawValue, forKey: "splitMode") }
    }

    // One shared file picker / URL prompt for all panes (several .fileImporter
    // modifiers in sibling views don't work reliably in SwiftUI).
    @Published var showFilePicker = false
    @Published var showURLPrompt = false
    private(set) var openTarget: PlayerPane?

    init() {
        let first = PlayerPane()
        panes = [first]
        focusedID = first.id
        routeAudio()
    }

    var count: Int { panes.count }

    func setCount(_ n: Int) {
        let n = min(max(n, 1), Self.maxPanes)
        while panes.count < n { panes.append(PlayerPane()) }
        while panes.count > n { panes.removeLast().close() }
        if !panes.contains(where: { $0.id == focusedID }) { focusedID = panes[0].id }
        routeAudio()
    }

    func remove(_ pane: PlayerPane) {
        pane.close()
        guard panes.count > 1 else { return }
        panes.removeAll { $0.id == pane.id }
        if focusedID == pane.id { focusedID = panes[0].id }
        routeAudio()
    }

    func focus(_ pane: PlayerPane) {
        guard focusedID != pane.id else { return }
        focusedID = pane.id
        routeAudio()
    }

    /// Make this pane the only one you hear.
    func solo(_ pane: PlayerPane) {
        focusedID = pane.id
        audioMode = .focus
        routeAudio()
    }

    /// Unmute every pane and set them all to unity gain.
    func resetMix() {
        audioMode = .mix
        for pane in panes {
            pane.userMuted = false
            pane.volume = 100
        }
        drums.muted = false
        drums.volume = 100
    }

    /// Dolly every pane to the same zoom.
    func dollyAll(to zoom: CGFloat) {
        panes.forEach { $0.dolly(to: zoom, secondsPerDoubling: dollySpeed.secondsPerDoubling) }
    }

    func playAll() { panes.forEach { $0.play() } }
    func pauseAll() { panes.forEach { $0.pause() } }

    func pickFile(for pane: PlayerPane) {
        openTarget = pane
        showFilePicker = true
    }

    func promptURL(for pane: PlayerPane) {
        openTarget = pane
        showURLPrompt = true
    }

    func open(_ url: URL) {
        guard let target = openTarget, panes.contains(where: { $0 === target }) else { return }
        target.open(url)
        focus(target)
    }

    private func routeAudio() {
        for pane in panes {
            pane.routedMute = audioMode == .focus && pane.id != focusedID
        }
    }

    // MARK: Layout

    /// A layout tree: a pane, or a row/column of smaller tiles.
    indirect enum Tile: Identifiable {
        case pane(PlayerPane)
        case stack(horizontal: Bool, spacing: CGFloat, children: [Tile])

        var id: String {
            switch self {
            case .pane(let pane): return pane.id.uuidString
            case let .stack(horizontal, _, children):
                return (horizontal ? "h[" : "v[") + children.map(\.id).joined(separator: ",") + "]"
            }
        }
    }

    /// Gap between the two halves of the screen: wider, to keep pictures off the crease.
    static let hingeGap: CGFloat = 6
    /// Gap between panes inside a half.
    static let paneGap: CGFloat = 2

    /// Picks the layout for the current screen.
    /// - Unfolded (near-square inner display): split along the hinge so every picture sits
    ///   entirely on one half and none crosses the fold. In portrait the hinge runs top to
    ///   bottom (halves side by side); in landscape it runs left to right (halves stacked).
    ///   Each half then arranges its own panes.
    /// - Folded (tall/wide outer display): whatever gives the smallest pane the most picture.
    /// - "Side by side" / "Top and bottom" override Auto on any screen.
    func arrangement(in size: CGSize, portrait: Bool) -> Tile {
        switch splitMode {
        case .sideBySide:
            return halves(horizontal: true, in: size)
        case .stacked:
            return halves(horizontal: false, in: size)
        case .auto:
            let aspect = size.width / max(size.height, 1)
            if panes.count > 1, aspect > 0.75, aspect < 1.33 {
                return halves(horizontal: portrait, in: size)
            }
            return Self.grid(panes, in: size)
        }
    }

    /// Two halves split along the hinge (fewer panes in the first half); each half is its own grid.
    private func halves(horizontal: Bool, in size: CGSize) -> Tile {
        guard panes.count > 1 else { return Self.grid(panes, in: size) }
        let split = panes.count / 2
        let half = horizontal
            ? CGSize(width: (size.width - Self.hingeGap) / 2, height: size.height)
            : CGSize(width: size.width, height: (size.height - Self.hingeGap) / 2)
        return .stack(horizontal: horizontal, spacing: Self.hingeGap, children: [
            Self.grid(Array(panes[..<split]), in: half),
            Self.grid(Array(panes[split...]), in: half),
        ])
    }

    /// Lays out panes as rows or columns, choosing the grouping that gives the smallest pane the most picture.
    static func grid(_ panes: [PlayerPane], in size: CGSize) -> Tile {
        guard panes.count > 1 else { return panes.first.map(Tile.pane) ?? .stack(horizontal: true, spacing: 0, children: []) }
        let shape = bestFit(count: panes.count, in: size)
        var groups: [Tile] = []
        var i = 0
        for k in shape.sizes {
            let members = panes[i ..< i + k].map { Tile.pane($0) }
            groups.append(members.count == 1 ? members[0] : .stack(horizontal: !shape.columns, spacing: paneGap, children: members))
            i += k
        }
        return groups.count == 1 ? groups[0] : .stack(horizontal: shape.columns, spacing: paneGap, children: groups)
    }

    /// `columns == true` means the groups are side-by-side columns (each stacked top to bottom);
    /// otherwise they're rows (each split left to right). `sizes` is how many panes each group holds.
    static func bestFit(count n: Int, in size: CGSize) -> (columns: Bool, sizes: [Int]) {
        let groupings = compositions[min(max(n, 1), maxPanes)]
        let candidates = groupings.flatMap { [(columns: true, sizes: $0), (columns: false, sizes: $0)] }
        guard size.width > 0, size.height > 0 else { return candidates[0] }

        // Area of the smallest pane's letterboxed 16:9 picture; ties go to total area.
        func score(_ c: (columns: Bool, sizes: [Int])) -> (CGFloat, CGFloat) {
            var smallest = CGFloat.greatestFiniteMagnitude
            var total: CGFloat = 0
            let groupCount = CGFloat(c.sizes.count)
            for k in c.sizes {
                let cell = c.columns
                    ? CGSize(width: size.width / groupCount, height: size.height / CGFloat(k))
                    : CGSize(width: size.width / CGFloat(k), height: size.height / groupCount)
                let width = min(cell.width, cell.height * 16 / 9)
                let area = width * width * 9 / 16
                smallest = min(smallest, area)
                total += area * CGFloat(k)
            }
            return (smallest, total)
        }

        // max(by:) keeps the first of equal scores, so the tidiest grouping wins ties.
        return candidates.max { score($0) < score($1) } ?? candidates[0]
    }

    /// For each pane count, every way to split it into ordered groups (9 panes: 256 ways),
    /// the most even and fewest groups first.
    private static let compositions: [[[Int]]] = (0 ... maxPanes).map { n in
        guard n > 0 else { return [[1]] }
        var out: [[Int]] = []
        func build(_ remaining: Int, _ acc: [Int]) {
            if remaining == 0 { out.append(acc); return }
            for k in 1 ... remaining { build(remaining - k, acc + [k]) }
        }
        build(n, [])
        func spread(_ g: [Int]) -> Int { (g.max() ?? 0) - (g.min() ?? 0) }
        return out.sorted { (spread($0), $0.count) < (spread($1), $1.count) }
    }
}
