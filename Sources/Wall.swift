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
    @Published var audioMode: AudioMode = .focus { didSet { routeAudio() } }

    // One shared file picker / URL prompt for all panes (several .fileImporter
    // modifiers in sibling views don't work reliably in SwiftUI).
    @Published var showFilePicker = false
    @Published var showURLPrompt = false
    private(set) var openTarget: PlayerPane?

    init() {
        let first = PlayerPane()
        panes = [first]
        focusedID = first.id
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

    /// Splits the panes into rows, picking whichever arrangement gives the smallest pane
    /// the most 16:9 picture for the current screen. This is what makes the same app work
    /// on the narrow outer display, the wide inner display, and in either orientation.
    func rows(in size: CGSize) -> [[PlayerPane]] {
        let shape = Self.bestShape(count: panes.count, in: size)
        var rows: [[PlayerPane]] = []
        var i = 0
        for columns in shape {
            rows.append(Array(panes[i ..< i + columns]))
            i += columns
        }
        return rows
    }

    static func bestShape(count n: Int, in size: CGSize) -> [Int] {
        let candidates: [[Int]]
        switch n {
        case 1: candidates = [[1]]
        case 2: candidates = [[2], [1, 1]]
        case 3: candidates = [[2, 1], [1, 2], [3], [1, 1, 1]]
        default: candidates = [[2, 2], [4], [1, 1, 1, 1], [3, 1]]
        }
        guard size.width > 0, size.height > 0 else { return candidates[0] }

        // Area of the smallest pane's letterboxed 16:9 picture; ties go to total area.
        func score(_ shape: [Int]) -> (CGFloat, CGFloat) {
            let rowHeight = size.height / CGFloat(shape.count)
            var smallest = CGFloat.greatestFiniteMagnitude
            var total: CGFloat = 0
            for columns in shape {
                let width = min(size.width / CGFloat(columns), rowHeight * 16 / 9)
                let area = width * width * 9 / 16
                smallest = min(smallest, area)
                total += area * CGFloat(columns)
            }
            return (smallest, total)
        }

        return candidates.max { score($0) < score($1) } ?? candidates[0]
    }
}
