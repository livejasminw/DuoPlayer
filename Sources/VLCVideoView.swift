import SwiftUI
import UIKit

/// The view VLC renders into. libVLC adds its own render view as a subview sized to our
/// bounds *at the moment playback starts* (often 0×0 before layout) and doesn't reliably
/// follow later size changes, which left pictures tiny or off-size. Forcing every subview
/// to fill our bounds on each layout pass keeps the picture matched to the pane.
///
/// The surface also carries the pane's digital zoom: a scale plus a pan offset applied as a
/// transform. The host clips to its bounds, so zooming crops into the picture.
final class VideoSurface: UIView {
    static let maxZoom: CGFloat = 100

    private(set) var zoom: CGFloat = 1
    /// Offset of the picture's centre from the pane's centre, in points.
    private(set) var pan: CGPoint = .zero
    /// Called whenever `zoom` changes.
    var onZoomChange: ((CGFloat) -> Void)?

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
        // The pane was resized (fold, rotation, pane count): keep the pan inside the picture.
        applyTransform()
    }

    override func didAddSubview(_ subview: UIView) {
        super.didAddSubview(subview)
        subview.frame = bounds
        subview.autoresizingMask = [.flexibleWidth, .flexibleHeight]
    }

    /// Sets the zoom so the picture point under `focus` stays put.
    /// - Parameters:
    ///   - start: zoom and pan to scale from (a pinch's starting state); defaults to the current state.
    ///   - focus: the point to zoom around, relative to the pane's centre. `.zero` zooms on the centre.
    func setZoom(_ z: CGFloat, from start: (zoom: CGFloat, pan: CGPoint)? = nil, focus: CGPoint = .zero) {
        let (z0, p0) = start ?? (zoom, pan)
        let z1 = min(max(z, 1), Self.maxZoom)
        let k = z1 / max(z0, 1)
        // A picture point c shows at pan + zoom·c. Keep the point under `focus` there.
        pan = CGPoint(x: focus.x - (focus.x - p0.x) * k, y: focus.y - (focus.y - p0.y) * k)
        let changed = z1 != zoom
        zoom = z1
        applyTransform()
        if changed { onZoomChange?(zoom) }
    }

    func setPan(_ p: CGPoint) {
        pan = p
        applyTransform()
    }

    private func applyTransform() {
        // Never pan past the picture's edge.
        let maxX = bounds.width * (zoom - 1) / 2
        let maxY = bounds.height * (zoom - 1) / 2
        pan.x = min(max(pan.x, -maxX), maxX)
        pan.y = min(max(pan.y, -maxY), maxY)
        // Scale about the centre first, then translate.
        let t = CGAffineTransform(translationX: pan.x, y: pan.y).scaledBy(x: zoom, y: zoom)
        if transform != t { transform = t }
    }
}

/// Holds a pane's persistent surface and keeps it exactly the host's size.
final class VideoHost: UIView {
    var surface: UIView?

    override func layoutSubviews() {
        super.layoutSubviews()
        // bounds + center rather than frame: the surface may carry a zoom transform.
        guard let surface else { return }
        let size = CGRect(origin: .zero, size: bounds.size)
        if surface.bounds != size { surface.bounds = size }
        surface.center = CGPoint(x: bounds.midX, y: bounds.midY)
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
