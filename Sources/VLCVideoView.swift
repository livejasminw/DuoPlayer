import SwiftUI

/// Hosts a pane's persistent VLC video surface. When SwiftUI rebuilds the layout,
/// the same surface is re-parented into the new host instead of being recreated.
struct VLCVideoView: UIViewRepresentable {
    let pane: PlayerPane

    func makeUIView(context: Context) -> UIView {
        let host = UIView()
        host.backgroundColor = .black
        host.clipsToBounds = true
        host.isUserInteractionEnabled = false // taps go to the SwiftUI controls
        adopt(into: host)
        return host
    }

    func updateUIView(_ host: UIView, context: Context) {
        if pane.videoView.superview !== host { adopt(into: host) }
    }

    private func adopt(into host: UIView) {
        let surface = pane.videoView
        surface.removeFromSuperview()
        surface.frame = host.bounds
        surface.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        host.addSubview(surface)
    }
}
