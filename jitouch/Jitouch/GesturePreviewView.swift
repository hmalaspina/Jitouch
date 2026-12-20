import AppKit

// Cache arc length once per gesture so drawing at a steady speed does not
// require resampling the Bezier curves on every frame.
private struct StrokePreview {
    let path = NSBezierPath()
    private var samples: [(time: Double, point: CGPoint)] = []
    private var elapsed = 0.0
    var duration: Double { elapsed + 1 }

    init(_ curves: [PreviewMotion.Curve], spacing: CGFloat) {
        let scale = min(0.4, 0.9 - spacing)
        func scaled(_ p: CGPoint) -> CGPoint {
            CGPoint(x: (p.x - 0.5) * scale + 0.5, y: (p.y - 0.5) * scale * 1.25 + 0.5)
        }
        for curve in curves {
            let start = scaled(curve.start), end = scaled(curve.end)
            let a = scaled(curve.first), b = scaled(curve.second)
            if path.isEmpty { path.move(to: start) }
            path.curve(to: end, controlPoint1: a, controlPoint2: b)
            var previous = start
            samples.append((elapsed, start))
            for step in 1...100 {
                let t = Double(step) / 100, u = 1 - t
                func coordinate(_ x: Double, _ a: Double, _ b: Double, _ y: Double) -> Double {
                    u*u*u*x + 3*u*u*t*a + 3*u*t*t*b + t*t*t*y
                }
                let point = CGPoint(x: coordinate(start.x, a.x, b.x, end.x),
                                    y: coordinate(start.y, a.y, b.y, end.y))
                elapsed += hypot(point.x - previous.x, point.y - previous.y) * 1.7
                samples.append((elapsed, point))
                previous = point
            }
        }
    }

    func point(at time: Double) -> CGPoint? {
        guard time <= elapsed + 0.3 else { return nil }
        var low = 0, high = samples.count
        while low < high {
            let middle = (low + high) / 2
            if samples[middle].time < time { low = middle + 1 } else { high = middle }
        }
        return low == samples.count ? samples.last?.point : samples[low].point
    }
}

@objc(GesturePreviewView)
final class GesturePreviewView: NSView {
    private let device: Int32
    private var motion: PreviewMotion?
    private var stroke: StrokePreview?
    private var start = 0.0
    @objc private(set) var timer: Timer?
    @objc private(set) var ges: String?
    @objc var handed = false
    @objc var drawingSpacing: CGFloat = 0.38
    @objc var hasAnimation: Bool { stroke != nil || motion != nil }

    @objc init(device: Int32) {
        self.device = device
        let size = device == MAGICMOUSE ? NSSize(width: 128, height: 200) : NSSize(width: 204, height: 156)
        super.init(frame: NSRect(origin: .zero, size: size))
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    @objc func showGesture(_ name: String) {
        ges = name
        stroke = nil
        motion = nil
        switch device {
        case TRACKPAD: motion = PreviewMotion.trackpad(name)
        case MAGICMOUSE: motion = PreviewMotion.mouse(name)
        case CHARRECOGNITION:
            let curves = PreviewMotion.recognition(name)
            if !curves.isEmpty { stroke = StrokePreview(curves, spacing: drawingSpacing) }
        default: break
        }
        start = ProcessInfo.processInfo.systemUptime
        isHidden = !hasAnimation
        needsDisplay = true
        guard hasAnimation else { stopTimer(); return }
        guard timer == nil else { return }
        let tick = Timer(timeInterval: 1.0 / 50, repeats: true) { [weak self] timer in
            guard let self else { timer.invalidate(); return }
            MainActor.assumeIsolated { self.needsDisplay = true }
        }
        timer = tick
        RunLoop.main.add(tick, forMode: .common)
    }

    @objc func stopTimer() {
        timer?.invalidate()
        timer = nil
    }

    override func draw(_ dirtyRect: NSRect) {
        guard bounds.width > 24, bounds.height > 24, hasAnimation, let context = NSGraphicsContext.current?.cgContext else { return }
        let radius: CGFloat = device == MAGICMOUSE ? 36 : 10
        let surface = NSBezierPath(roundedRect: bounds.insetBy(dx: 5, dy: 5), xRadius: radius, yRadius: radius)
        NSColor.controlBackgroundColor.setFill()
        surface.fill()
        NSColor.separatorColor.setStroke()
        surface.stroke()
        context.saveGState()
        defer { context.restoreGState() }
        context.translateBy(x: 12, y: 12)
        let width = bounds.width - 24, height = bounds.height - 24
        let elapsed = ProcessInfo.processInfo.systemUptime - start
        NSColor.controlAccentColor.set()
        func dot(_ p: CGPoint, pressed: Bool = false, offset: CGFloat = 0) {
            let x = (handed ? 1 - p.x : p.x) + offset
            let rect = CGRect(x: x * width - 8, y: p.y * height - 8, width: 16, height: 16)
            if pressed {
                context.setLineWidth(2)
                context.strokeEllipse(in: rect.insetBy(dx: -3, dy: -3))
            }
            context.fillEllipse(in: rect)
        }
        if let motion {
            let time = elapsed.truncatingRemainder(dividingBy: motion.duration)
            for finger in motion.fingers {
                if let p = finger.point(at: time) { dot(p, pressed: finger.pressed) }
            }
        } else if let stroke {
            context.saveGState()
            context.setLineCap(.round)
            context.setLineJoin(.round)
            context.setLineWidth(7)
            NSColor.tertiaryLabelColor.setStroke()
            context.scaleBy(x: width, y: height)
            context.addPath(stroke.path.cgPath)
            context.scaleBy(x: 1 / width, y: 1 / height)
            context.strokePath()
            context.restoreGState()
            if let p = stroke.point(at: elapsed.truncatingRemainder(dividingBy: stroke.duration)) {
                dot(p, offset: -drawingSpacing / 2)
                if drawingSpacing > 0 { dot(p, offset: drawingSpacing / 2) }
            }
        }
    }
}
