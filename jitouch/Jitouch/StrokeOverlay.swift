//  Copyright 2021 Supasorn Suwajanakorn and Sukolsak Sakshuwong. All rights reserved.

import AppKit

/// Incrementally build one path per stroke. Both outlines use the same path,
/// so drawing a new sample doesn't rebuild the previous points twice.
private final class StrokeView: NSView {
    private var path = CGMutablePath()
    private var start = CGPoint.zero
    private var minimum = CGPoint.zero
    var hint: String? {
        didSet { needsDisplay = true }
    }

    func append(_ point: CGPoint) {
        if path.isEmpty {
            start = point
            minimum = point
            path.move(to: point)
        } else {
            path.addLine(to: point)
            minimum.x = min(minimum.x, point.x)
            minimum.y = min(minimum.y, point.y)
        }
        needsDisplay = true
    }

    func clear() {
        path = CGMutablePath()
        hint = nil
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        context.clear(dirtyRect)
        guard !path.isEmpty else { return }
        context.setLineWidth(12)
        context.setStrokeColor(red: 0.7, green: 0, blue: 0, alpha: 0.6)
        context.strokeEllipse(in: CGRect(x: start.x - 15, y: start.y - 15, width: 30, height: 30))
        context.setLineCap(.round)
        context.setLineJoin(.round)
        context.setStrokeColor(gray: 1, alpha: 0.3)
        context.addPath(path)
        context.strokePath()
        context.setLineWidth(10)
        context.setStrokeColor(gray: 0, alpha: 0.6)
        context.addPath(path)
        context.strokePath()
        if let hint {
            (hint as NSString).draw(at: CGPoint(x: minimum.x, y: minimum.y - 70), withAttributes: [
                .font: NSFont.systemFont(ofSize: 40),
                .foregroundColor: NSColor(red: 0.7, green: 0, blue: 0, alpha: 0.5)
            ])
        }
    }
}

@MainActor
@objc(JTStrokeOverlay)
final class StrokeOverlay: NSObject {
    private let window: NSWindow
    private let stroke = StrokeView()
    private static let trackpadSize = NSSize(width: 550, height: 400)
    private static let mouseSize = NSSize(width: 800, height: 800)

    override init() {
        window = NSWindow(contentRect: NSRect(origin: .zero, size: Self.trackpadSize),
                          styleMask: .borderless, backing: .buffered, defer: false)
        super.init()
        window.isOpaque = false
        window.backgroundColor = .clear
        window.ignoresMouseEvents = true
        window.level = .screenSaver
        window.contentView = stroke
    }

    private func prepare(size: NSSize, center: NSPoint) {
        stroke.clear()
        let origin = NSPoint(x: center.x - size.width / 2, y: center.y - size.height / 2)
        window.setFrame(NSRect(origin: origin, size: size), display: false)
    }

    @objc func setUpWindowForTrackpad() {
        let mouse = NSEvent.mouseLocation
        let screens = NSScreen.screens
        guard let screen = screens.first(where: { $0.frame.contains(mouse) }) ?? screens.first else { return }
        prepare(size: Self.trackpadSize, center: NSPoint(x: screen.frame.midX, y: screen.frame.midY))
    }

    @objc func setUpWindowForMagicMouse() {
        prepare(size: Self.mouseSize, center: NSEvent.mouseLocation)
    }

    @objc(addPointX:Y:)
    func addPoint(x: CGFloat, y: CGFloat) {
        // Keep the original insets for the starting circle and the hint below.
        stroke.append(CGPoint(x: x * (stroke.bounds.width - 180) + 15,
                              y: y * (stroke.bounds.height - 130) + 115))
    }

    @objc(addRelativePointX:Y:)
    func addRelativePoint(x: CGFloat, y: CGFloat) {
        stroke.append(CGPoint(x: stroke.bounds.midX + x, y: stroke.bounds.midY + y))
    }

    @objc var hintText: String? {
        get { stroke.hint }
        set { stroke.hint = newValue }
    }

    @objc func show() {
        window.orderFrontRegardless()
    }

    @objc func clear() {
        stroke.clear()
        window.orderOut(nil)
    }
}
