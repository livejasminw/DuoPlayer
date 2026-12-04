import SwiftUI
import UIKit

/// The view VLC renders into. libVLC adds its own render view as a subview sized to our
/// bounds *at the moment playback starts* (often 0×0 before layout) and doesn't reliably
/// follow later size changes, which left pictures tiny or off-size. Forcing every subview
/// to fill our bounds on each layout pass keeps the picture matched to the pane.
final class VideoSurface: UIView {
    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .black
        isUserInteractionEnabled = false
        clipsToBounds = true
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func layoutSubviews() {
        super.layoutSubviews()
        for view in subviews where view.frame != bounds {
            view.frame = bounds
            view.setNeedsLayout()
        }
    }

    override func didAddSubview(_ subview: UIView) {
        super.didAddSubview(subview)
        subview.frame = bounds
        subview.autoresizingMask = [.flexibleWidth, .flexibleHeight]
    }
}

/// Holds a pane's persistent surface and keeps it exactly the host's size.
final class VideoHost: UIView {
    var surface: UIView?

    override func layoutSubviews() {
        super.layoutSubviews()
        surface?.frame = bounds
    }
}

/// Hosts a pane's persistent VLC surface. When SwiftUI rebuilds the layout,
/// the same surface is re-parented into the new host instead of being recreated.
struct VLCVideoView: UIViewRepresentable {
    let pane: PlayerPane

    func makeUIView(context: Context) -> VideoHost {
        let host = VideoHost()
        host.backgroundColor = .black
        host.clipsToBounds = true
        host.isUserInteractionEnabled = false // taps go to the SwiftUI controls
        adopt(into: host)
        return host
    }

    func updateUIView(_ host: VideoHost, context: Context) {
        if pane.videoView.superview !== host { adopt(into: host) }
        host.setNeedsLayout()
    }

    private func adopt(into host: VideoHost) {
        let surface = pane.videoView
        surface.removeFromSuperview()
        host.surface = surface
        host.addSubview(surface)
        host.setNeedsLayout()
    }
}
