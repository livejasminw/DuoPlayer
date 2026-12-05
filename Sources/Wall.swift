import SwiftUI

/// The set of 1–4 panes on screen, which one is focused, and how audio is routed.
final class Wall: ObservableObject {
    enum AudioMode: String, CaseIterable, Identifiable {
        case focus = "Focused pane only"
        case mix = "All panes"
        var id: Self { self }
    }

    static let maxPanes = 4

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

    /// How the panes are grouped: `columns == true` means groups are side-by-side columns
    /// (each stacked top-to-bottom inside); otherwise groups are rows (each split left-to-right).
    struct Arrangement {
        var columns: Bool
        var groups: [[PlayerPane]]
    }

    /// Picks the arrangement for the current screen.
    /// - Unfolded (near-square inner display): split along the hinge so every picture sits
    ///   entirely on one half and none crosses the fold. In portrait the hinge runs top to
    ///   bottom (panes side by side); in landscape it runs left to right (panes stacked).
    /// - Folded (tall/wide outer display): whatever gives the smallest pane the most picture.
    /// - "Side by side" / "Top and bottom" override Auto on any screen.
    func arrangement(in size: CGSize, portrait: Bool) -> Arrangement {
        let n = panes.count
        let shape: (columns: Bool, sizes: [Int])
        switch splitMode {
        case .sideBySide:
            shape = (true, Self.halves(n))
        case .stacked:
            shape = (false, Self.halves(n))
        case .auto:
            let aspect = size.width / max(size.height, 1)
            if n > 1, aspect > 0.75, aspect < 1.33 {
                shape = (portrait, Self.halves(n))
            } else {
                shape = Self.bestFit(count: n, in: size)
            }
        }
        var groups: [[PlayerPane]] = []
        var i = 0
        for k in shape.sizes {
            groups.append(Array(panes[i ..< i + k]))
            i += k
        }
        return Arrangement(columns: shape.columns, groups: groups)
    }

    /// Panes per half: 1 | 1+1 | 1+2 | 2+2.
    static func halves(_ n: Int) -> [Int] {
        [[1], [1, 1], [1, 2], [2, 2]][min(max(n, 1), 4) - 1]
    }

    static func bestFit(count n: Int, in size: CGSize) -> (columns: Bool, sizes: [Int]) {
        let groupings: [[Int]]
        switch n {
        case 1: groupings = [[1]]
        case 2: groupings = [[1, 1]]
        case 3: groupings = [[1, 2], [2, 1], [1, 1, 1]]
        default: groupings = [[2, 2], [1, 1, 1, 1], [1, 3], [3, 1]]
        }
        let candidates = groupings.flatMap { [(columns: true, sizes: $0), (columns: false, sizes: $0)] }
        guard size.width > 0, size.height > 0 else { return candidates[0] }

        // Area of the smallest pane's letterboxed 16:9 picture; ties go to total area.
        func score(_ c: (columns: Bool, sizes: [Int])) -> (CGFloat, CGFloat) {
            var smallest = CGFloat.greatestFiniteMagnitude
            var total: CGFloat = 0
            for k in c.sizes {
                let groupCount = CGFloat(c.sizes.count)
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

        return candidates.max { score($0) < score($1) } ?? candidates[0]
    }
}
