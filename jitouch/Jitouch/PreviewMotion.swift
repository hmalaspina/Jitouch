// Original Jitouch motion data, copyright 2021 Supasorn Suwajanakorn and Sukolsak Sakshuwong.
// Coordinates are fractions of the touch surface. All times are in seconds.
import Foundation

struct PreviewMotion {
    struct Finger {
        let start, end: CGPoint
        let from, to, appear, disappear: Double
        let pressed: Bool

        init(_ x: Double, _ y: Double, _ u: Double, _ v: Double, from: Double, to: Double,
             appear: Double? = nil, disappear: Double? = nil, pressed: Bool = false) {
            start = CGPoint(x: x, y: y)
            end = CGPoint(x: u, y: v)
            self.from = from
            self.to = to
            self.appear = appear ?? from
            self.disappear = disappear ?? to
            self.pressed = pressed
        }

        func point(at time: Double) -> CGPoint? {
            guard time >= appear, time <= disappear else { return nil }
            let t = min(1, max(0, (time - from) / max(to - from, 0.0001)))
            let ease = (1 - cos(.pi * t)) / 2
            return CGPoint(x: start.x + (end.x - start.x) * ease, y: start.y + (end.y - start.y) * ease)
        }
    }

    struct Curve {
        let start, first, second, end: CGPoint
        init(_ x: Double, _ y: Double, _ a: Double, _ b: Double,
             _ c: Double, _ d: Double, _ u: Double, _ v: Double) {
            start = CGPoint(x: x, y: y)
            first = CGPoint(x: a, y: b)
            second = CGPoint(x: c, y: d)
            end = CGPoint(x: u, y: v)
        }
    }

    let duration: Double
    let fingers: [Finger]

    static func trackpad(_ name: String) -> PreviewMotion? {
        switch name {
        case "One-Fix Left-Tap":
            return PreviewMotion(duration: 1.2, fingers: [
                Finger(0.36, 0.49, 0.36, 0.49, from: 0.6, to: 0.9),
                Finger(0.5, 0.5, 0.5, 0.5, from: 0, to: 2),
            ])
        case "One-Fix Right-Tap":
            return PreviewMotion(duration: 1.2, fingers: [
                Finger(0.5, 0.5, 0.5, 0.5, from: 0, to: 2),
                Finger(0.64, 0.49, 0.64, 0.49, from: 0.6, to: 0.9),
            ])
        case "One-Fix One-Slide":
            return PreviewMotion(duration: 6, fingers: [
                Finger(0.43, 0.5, 0.43, 0.5, from: 0, to: 6),
                Finger(0.57, 0.57, 0.57, 0.43, from: 0.8, to: 1.6, appear: 0.66, disappear: 2),
                Finger(0.57, 0.5, 0.57, 0.5, from: 3, to: 3.3),
                Finger(0.57, 0.43, 0.57, 0.57, from: 4.3, to: 5.1, appear: 4.16, disappear: 5.5),
            ])
        case "One-Fix Two-Slide-Up":
            return PreviewMotion(duration: 2.2, fingers: [
                Finger(0.36, 0.5, 0.36, 0.5, from: 0, to: 2.2),
                Finger(0.5, 0.41, 0.5, 0.62, from: 0.8, to: 1.6, appear: 0.66, disappear: 2),
                Finger(0.64, 0.38, 0.64, 0.6, from: 0.8, to: 1.6, appear: 0.66, disappear: 2),
            ])
        case "One-Fix Two-Slide-Down":
            return PreviewMotion(duration: 2.2, fingers: [
                Finger(0.36, 0.5, 0.36, 0.5, from: 0, to: 2.2),
                Finger(0.5, 0.62, 0.5, 0.41, from: 0.8, to: 1.6, appear: 0.66, disappear: 2),
                Finger(0.64, 0.6, 0.64, 0.38, from: 0.8, to: 1.6, appear: 0.66, disappear: 2),
            ])
        case "One-Fix-Press Two-Slide-Up":
            return PreviewMotion(duration: 2.2, fingers: [
                Finger(0.36, 0.5, 0.36, 0.5, from: 0, to: 2.2, pressed: true),
                Finger(0.5, 0.41, 0.5, 0.62, from: 0.8, to: 1.6, appear: 0.66, disappear: 2),
                Finger(0.64, 0.38, 0.64, 0.6, from: 0.8, to: 1.6, appear: 0.66, disappear: 2),
            ])
        case "One-Fix-Press Two-Slide-Down":
            return PreviewMotion(duration: 2.2, fingers: [
                Finger(0.36, 0.5, 0.36, 0.5, from: 0, to: 2.2, pressed: true),
                Finger(0.5, 0.62, 0.5, 0.41, from: 0.8, to: 1.6, appear: 0.66, disappear: 2),
                Finger(0.64, 0.6, 0.64, 0.38, from: 0.8, to: 1.6, appear: 0.66, disappear: 2),
            ])
        case "Two-Fix Index-Double-Tap":
            return PreviewMotion(duration: 2, fingers: [
                Finger(0.5, 0.53, 0.5, 0.53, from: 0, to: 2),
                Finger(0.64, 0.51, 0.64, 0.51, from: 0, to: 2),
                Finger(0.36, 0.5, 0.36, 0.5, from: 1, to: 1.2),
                Finger(0.36, 0.5, 0.36, 0.5, from: 1.4, to: 1.6),
            ])
        case "Two-Fix Middle-Double-Tap":
            return PreviewMotion(duration: 2, fingers: [
                Finger(0.36, 0.5, 0.36, 0.5, from: 0, to: 2),
                Finger(0.64, 0.51, 0.64, 0.51, from: 0, to: 2),
                Finger(0.5, 0.53, 0.5, 0.53, from: 1, to: 1.2),
                Finger(0.5, 0.53, 0.5, 0.53, from: 1.4, to: 1.6),
            ])
        case "Two-Fix Ring-Double-Tap":
            return PreviewMotion(duration: 2, fingers: [
                Finger(0.36, 0.5, 0.36, 0.5, from: 0, to: 2),
                Finger(0.5, 0.53, 0.5, 0.53, from: 0, to: 2),
                Finger(0.64, 0.51, 0.64, 0.51, from: 1, to: 1.2),
                Finger(0.64, 0.51, 0.64, 0.51, from: 1.4, to: 1.6),
            ])
        case "Two-Fix One-Slide-Up":
            return PreviewMotion(duration: 2, fingers: [
                Finger(0.5, 0.5, 0.5, 0.5, from: 0, to: 8),
                Finger(0.64, 0.49, 0.64, 0.49, from: 0, to: 8),
                Finger(0.36, 0.45, 0.36, 0.53, from: 1, to: 1.5, appear: 0.92, disappear: 1.66),
            ])
        case "Two-Fix One-Slide-Down":
            return PreviewMotion(duration: 2, fingers: [
                Finger(0.5, 0.5, 0.5, 0.5, from: 0, to: 8),
                Finger(0.64, 0.49, 0.64, 0.49, from: 0, to: 8),
                Finger(0.36, 0.53, 0.36, 0.45, from: 1, to: 1.5, appear: 0.92, disappear: 1.66),
            ])
        case "Two-Fix One-Slide-Left":
            return PreviewMotion(duration: 2, fingers: [
                Finger(0.5, 0.5, 0.5, 0.5, from: 0, to: 8),
                Finger(0.64, 0.49, 0.64, 0.49, from: 0, to: 8),
                Finger(0.36, 0.48, 0.31, 0.48, from: 1, to: 1.5, appear: 0.92, disappear: 1.66),
            ])
        case "Two-Fix One-Slide-Right":
            return PreviewMotion(duration: 2, fingers: [
                Finger(0.5, 0.5, 0.5, 0.5, from: 0, to: 8),
                Finger(0.64, 0.49, 0.64, 0.49, from: 0, to: 8),
                Finger(0.31, 0.48, 0.36, 0.48, from: 1, to: 1.5, appear: 0.92, disappear: 1.66),
            ])
        case "Three-Finger Tap":
            return PreviewMotion(duration: 7.6, fingers: [
                Finger(0.36, 0.5, 0.36, 0.5, from: 0.5, to: 0.8),
                Finger(0.5, 0.53, 0.5, 0.53, from: 0.5, to: 0.8),
                Finger(0.64, 0.51, 0.64, 0.51, from: 0.5, to: 0.8),
                Finger(0.36, 0.5, 0.36, 0.5, from: 2, to: 3.8),
                Finger(0.5, 0.53, 0.5, 0.53, from: 3, to: 3.3),
                Finger(0.64, 0.51, 0.64, 0.51, from: 3, to: 3.3),
                Finger(0.36, 0.5, 0.36, 0.5, from: 6, to: 6.3),
                Finger(0.5, 0.53, 0.5, 0.53, from: 5, to: 7),
                Finger(0.64, 0.51, 0.64, 0.51, from: 6, to: 6.3),
            ])
        case "Three-Finger Click":
            return PreviewMotion(duration: 1.4, fingers: [
                Finger(0.36, 0.5, 0.36, 0.5, from: 0, to: 2),
                Finger(0.5, 0.53, 0.5, 0.53, from: 0, to: 2),
                Finger(0.64, 0.51, 0.64, 0.51, from: 0, to: 2),
                Finger(0.36, 0.5, 0.36, 0.5, from: 0.5, to: 0.8, pressed: true),
                Finger(0.5, 0.53, 0.5, 0.53, from: 0.5, to: 0.8, pressed: true),
                Finger(0.64, 0.51, 0.64, 0.51, from: 0.5, to: 0.8, pressed: true),
            ])
        case "Three-Finger Pinch-In":
            return PreviewMotion(duration: 2, fingers: [
                Finger(0.5, 0.51, 0.5, 0.5, from: 0, to: 0.74),
                Finger(0.31, 0.48, 0.36, 0.48, from: 0.08, to: 0.58, appear: 0, disappear: 0.74),
                Finger(0.69, 0.48, 0.64, 0.48, from: 0.08, to: 0.58, appear: 0, disappear: 0.74),
            ])
        case "Three-Finger Pinch-Out":
            return PreviewMotion(duration: 2, fingers: [
                Finger(0.5, 0.5, 0.5, 0.51, from: 0, to: 0.74),
                Finger(0.36, 0.48, 0.31, 0.48, from: 0.08, to: 0.58, appear: 0, disappear: 0.74),
                Finger(0.64, 0.48, 0.69, 0.48, from: 0.08, to: 0.58, appear: 0, disappear: 0.74),
            ])
        case "Three-Swipe-Up":
            return PreviewMotion(duration: 1.6, fingers: [
                Finger(0.36, 0.43, 0.36, 0.57, from: 0.6, to: 1.1, appear: 0, disappear: 1.26),
                Finger(0.5, 0.46, 0.5, 0.6, from: 0.6, to: 1.1, appear: 0, disappear: 1.26),
                Finger(0.64, 0.43, 0.64, 0.57, from: 0.6, to: 1.1, appear: 0, disappear: 1.26),
            ])
        case "Three-Swipe-Down":
            return PreviewMotion(duration: 1.6, fingers: [
                Finger(0.36, 0.57, 0.36, 0.43, from: 0.6, to: 1.1, appear: 0, disappear: 1.26),
                Finger(0.5, 0.6, 0.5, 0.46, from: 0.6, to: 1.1, appear: 0, disappear: 1.26),
                Finger(0.64, 0.57, 0.64, 0.43, from: 0.6, to: 1.1, appear: 0, disappear: 1.26),
            ])
        case "Three-Swipe-Left":
            return PreviewMotion(duration: 1.6, fingers: [
                Finger(0.43, 0.5, 0.29, 0.5, from: 0.6, to: 1.1, appear: 0, disappear: 1.26),
                Finger(0.57, 0.53, 0.43, 0.53, from: 0.6, to: 1.1, appear: 0, disappear: 1.26),
                Finger(0.71, 0.5, 0.57, 0.5, from: 0.6, to: 1.1, appear: 0, disappear: 1.26),
            ])
        case "Three-Swipe-Right":
            return PreviewMotion(duration: 1.6, fingers: [
                Finger(0.29, 0.5, 0.43, 0.5, from: 0.6, to: 1.1, appear: 0, disappear: 1.26),
                Finger(0.43, 0.53, 0.57, 0.53, from: 0.6, to: 1.1, appear: 0, disappear: 1.26),
                Finger(0.57, 0.5, 0.71, 0.5, from: 0.6, to: 1.1, appear: 0, disappear: 1.26),
            ])
        case "Four-Finger Tap":
            return PreviewMotion(duration: 5, fingers: [
                Finger(0.29, 0.5, 0.29, 0.5, from: 0.5, to: 0.8),
                Finger(0.43, 0.53, 0.43, 0.53, from: 0.5, to: 0.8),
                Finger(0.57, 0.51, 0.57, 0.51, from: 0.5, to: 0.8),
                Finger(0.71, 0.48, 0.71, 0.48, from: 0.5, to: 0.8),
                Finger(0.29, 0.5, 0.29, 0.5, from: 2, to: 3.8),
                Finger(0.43, 0.53, 0.43, 0.53, from: 3, to: 3.3),
                Finger(0.57, 0.51, 0.57, 0.51, from: 3, to: 3.3),
                Finger(0.71, 0.48, 0.71, 0.48, from: 3, to: 3.3),
            ])
        case "Four-Finger Click":
            return PreviewMotion(duration: 1.4, fingers: [
                Finger(0.29, 0.5, 0.29, 0.5, from: 0, to: 2),
                Finger(0.43, 0.53, 0.43, 0.53, from: 0, to: 2),
                Finger(0.57, 0.51, 0.57, 0.51, from: 0, to: 2),
                Finger(0.71, 0.48, 0.71, 0.48, from: 0, to: 2),
                Finger(0.29, 0.5, 0.29, 0.5, from: 0.5, to: 0.8, pressed: true),
                Finger(0.43, 0.53, 0.43, 0.53, from: 0.5, to: 0.8, pressed: true),
                Finger(0.57, 0.51, 0.57, 0.51, from: 0.5, to: 0.8, pressed: true),
                Finger(0.71, 0.48, 0.71, 0.48, from: 0.5, to: 0.8, pressed: true),
            ])
        case "Four-Swipe-Up":
            return PreviewMotion(duration: 1.6, fingers: [
                Finger(0.29, 0.43, 0.29, 0.57, from: 0.6, to: 1.1, appear: 0, disappear: 1.26),
                Finger(0.43, 0.46, 0.43, 0.6, from: 0.6, to: 1.1, appear: 0, disappear: 1.26),
                Finger(0.57, 0.46, 0.57, 0.6, from: 0.6, to: 1.1, appear: 0, disappear: 1.26),
                Finger(0.71, 0.43, 0.71, 0.57, from: 0.6, to: 1.1, appear: 0, disappear: 1.26),
            ])
        case "Four-Swipe-Down":
            return PreviewMotion(duration: 1.6, fingers: [
                Finger(0.29, 0.57, 0.29, 0.43, from: 0.6, to: 1.1, appear: 0, disappear: 1.26),
                Finger(0.43, 0.6, 0.43, 0.46, from: 0.6, to: 1.1, appear: 0, disappear: 1.26),
                Finger(0.57, 0.6, 0.57, 0.46, from: 0.6, to: 1.1, appear: 0, disappear: 1.26),
                Finger(0.71, 0.57, 0.71, 0.43, from: 0.6, to: 1.1, appear: 0, disappear: 1.26),
            ])
        case "Four-Swipe-Left":
            return PreviewMotion(duration: 1.6, fingers: [
                Finger(0.36, 0.5, 0.22, 0.5, from: 0.6, to: 1.1, appear: 0, disappear: 1.26),
                Finger(0.5, 0.53, 0.36, 0.53, from: 0.6, to: 1.1, appear: 0, disappear: 1.26),
                Finger(0.64, 0.53, 0.5, 0.53, from: 0.6, to: 1.1, appear: 0, disappear: 1.26),
                Finger(0.78, 0.5, 0.64, 0.5, from: 0.6, to: 1.1, appear: 0, disappear: 1.26),
            ])
        case "Four-Swipe-Right":
            return PreviewMotion(duration: 1.6, fingers: [
                Finger(0.22, 0.5, 0.36, 0.5, from: 0.6, to: 1.1, appear: 0, disappear: 1.26),
                Finger(0.36, 0.53, 0.5, 0.53, from: 0.6, to: 1.1, appear: 0, disappear: 1.26),
                Finger(0.5, 0.53, 0.64, 0.53, from: 0.6, to: 1.1, appear: 0, disappear: 1.26),
                Finger(0.64, 0.5, 0.78, 0.5, from: 0.6, to: 1.1, appear: 0, disappear: 1.26),
            ])
        case "Pinky-To-Index":
            return PreviewMotion(duration: 2, fingers: [
                Finger(0.29, 0.45, 0.29, 0.45, from: 0.6, to: 0.8),
                Finger(0.43, 0.51, 0.43, 0.51, from: 0.4, to: 0.8),
                Finger(0.57, 0.485, 0.57, 0.485, from: 0.2, to: 0.8),
                Finger(0.71, 0.43, 0.71, 0.43, from: 0, to: 0.8),
            ])
        case "Index-To-Pinky":
            return PreviewMotion(duration: 2, fingers: [
                Finger(0.29, 0.45, 0.29, 0.45, from: 0, to: 0.8),
                Finger(0.43, 0.51, 0.43, 0.51, from: 0.2, to: 0.8),
                Finger(0.57, 0.485, 0.57, 0.485, from: 0.4, to: 0.8),
                Finger(0.71, 0.43, 0.71, 0.43, from: 0.6, to: 0.8),
            ])
        case "Left-Side Scroll":
            return PreviewMotion(duration: 4.2, fingers: [
                Finger(0.05, 0.5, 0.05, 0.6, from: 0.4, to: 1.6, appear: 0.2, disappear: 1.6),
                Finger(0.15, 0.5, 0.15, 0.6, from: 0.4, to: 1.6, appear: 0.2, disappear: 1.6),
                Finger(0.05, 0.6, 0.05, 0.4, from: 1.6, to: 2.8, appear: 1.6, disappear: 2.8),
                Finger(0.15, 0.6, 0.15, 0.4, from: 1.6, to: 2.8, appear: 1.6, disappear: 2.8),
                Finger(0.05, 0.4, 0.05, 0.5, from: 2.8, to: 4, appear: 2.8, disappear: 4.2),
                Finger(0.15, 0.4, 0.15, 0.5, from: 2.8, to: 4, appear: 2.8, disappear: 4.2),
            ])
        case "Right-Side Scroll":
            return PreviewMotion(duration: 4.2, fingers: [
                Finger(0.95, 0.5, 0.95, 0.6, from: 0.4, to: 1.6, appear: 0.2, disappear: 1.6),
                Finger(0.85, 0.5, 0.85, 0.6, from: 0.4, to: 1.6, appear: 0.2, disappear: 1.6),
                Finger(0.95, 0.6, 0.95, 0.4, from: 1.6, to: 2.8, appear: 1.6, disappear: 2.8),
                Finger(0.85, 0.6, 0.85, 0.4, from: 1.6, to: 2.8, appear: 1.6, disappear: 2.8),
                Finger(0.95, 0.4, 0.95, 0.5, from: 2.8, to: 4, appear: 2.8, disappear: 4.2),
                Finger(0.85, 0.4, 0.85, 0.5, from: 2.8, to: 4, appear: 2.8, disappear: 4.2),
            ])
        default: return nil
        }
    }

    static func mouse(_ name: String) -> PreviewMotion? {
        switch name {
        case "Middle-Fix Index-Near-Tap":
            return PreviewMotion(duration: 1.2, fingers: [
                Finger(0.5, 0.75, 0.5, 0.75, from: 0.6, to: 0.9),
                Finger(0.75, 0.75, 0.75, 0.75, from: 0, to: 2),
            ])
        case "Middle-Fix Index-Far-Tap":
            return PreviewMotion(duration: 1.2, fingers: [
                Finger(0.25, 0.75, 0.25, 0.75, from: 0.6, to: 0.9),
                Finger(0.75, 0.75, 0.75, 0.75, from: 0, to: 2),
            ])
        case "Index-Fix Middle-Near-Tap":
            return PreviewMotion(duration: 1.2, fingers: [
                Finger(0.5, 0.75, 0.5, 0.75, from: 0.6, to: 0.9),
                Finger(0.25, 0.75, 0.25, 0.75, from: 0, to: 2),
            ])
        case "Index-Fix Middle-Far-Tap":
            return PreviewMotion(duration: 1.2, fingers: [
                Finger(0.75, 0.75, 0.75, 0.75, from: 0.6, to: 0.9),
                Finger(0.25, 0.75, 0.25, 0.75, from: 0, to: 2),
            ])
        case "Middle-Fix Index-Slide-Out":
            return PreviewMotion(duration: 2, fingers: [
                Finger(0.75, 0.75, 0.75, 0.75, from: 0, to: 8),
                Finger(0.45, 0.75, 0.25, 0.75, from: 1, to: 1.5, appear: 0.92, disappear: 1.66),
            ])
        case "Middle-Fix Index-Slide-In":
            return PreviewMotion(duration: 2, fingers: [
                Finger(0.75, 0.75, 0.75, 0.75, from: 0, to: 8),
                Finger(0.25, 0.75, 0.45, 0.75, from: 1, to: 1.5, appear: 0.92, disappear: 1.66),
            ])
        case "Index-Fix Middle-Slide-Out":
            return PreviewMotion(duration: 2, fingers: [
                Finger(0.25, 0.75, 0.25, 0.75, from: 0, to: 8),
                Finger(0.6, 0.75, 0.75, 0.75, from: 1, to: 1.5, appear: 0.92, disappear: 1.66),
            ])
        case "Index-Fix Middle-Slide-In":
            return PreviewMotion(duration: 2, fingers: [
                Finger(0.25, 0.75, 0.25, 0.75, from: 0, to: 8),
                Finger(0.75, 0.75, 0.6, 0.75, from: 1, to: 1.5, appear: 0.92, disappear: 1.66),
            ])
        case "Three-Swipe-Left":
            return PreviewMotion(duration: 2, fingers: [
                Finger(0.3, 0.75, 0.15, 0.75, from: 1, to: 1.5, appear: 0.92, disappear: 1.66),
                Finger(0.55, 0.75, 0.4, 0.75, from: 1, to: 1.5, appear: 0.92, disappear: 1.66),
                Finger(0.8, 0.75, 0.65, 0.75, from: 1, to: 1.5, appear: 0.92, disappear: 1.66),
            ])
        case "Three-Swipe-Right":
            return PreviewMotion(duration: 2, fingers: [
                Finger(0.2, 0.75, 0.35, 0.75, from: 1, to: 1.5, appear: 0.92, disappear: 1.66),
                Finger(0.45, 0.75, 0.6, 0.75, from: 1, to: 1.5, appear: 0.92, disappear: 1.66),
                Finger(0.7, 0.75, 0.85, 0.75, from: 1, to: 1.5, appear: 0.92, disappear: 1.66),
            ])
        case "Three-Swipe-Up":
            return PreviewMotion(duration: 2, fingers: [
                Finger(0.25, 0.75, 0.25, 0.83, from: 1, to: 1.5, appear: 0.92, disappear: 1.66),
                Finger(0.5, 0.75, 0.5, 0.83, from: 1, to: 1.5, appear: 0.92, disappear: 1.66),
                Finger(0.75, 0.75, 0.75, 0.83, from: 1, to: 1.5, appear: 0.92, disappear: 1.66),
            ])
        case "Three-Swipe-Down":
            return PreviewMotion(duration: 2, fingers: [
                Finger(0.25, 0.75, 0.25, 0.67, from: 1, to: 1.5, appear: 0.92, disappear: 1.66),
                Finger(0.5, 0.75, 0.5, 0.67, from: 1, to: 1.5, appear: 0.92, disappear: 1.66),
                Finger(0.75, 0.75, 0.75, 0.67, from: 1, to: 1.5, appear: 0.92, disappear: 1.66),
            ])
        case "Three-Finger Click":
            return PreviewMotion(duration: 1.4, fingers: [
                Finger(0.25, 0.75, 0.25, 0.75, from: 0.5, to: 0.8, pressed: true),
                Finger(0.5, 0.75, 0.5, 0.75, from: 0.5, to: 0.8, pressed: true),
                Finger(0.75, 0.75, 0.75, 0.75, from: 0.5, to: 0.8, pressed: true),
            ])
        case "V-Shape":
            return PreviewMotion(duration: 2, fingers: [
                Finger(0.11, 0.84, 0.11, 0.84, from: 0, to: 8),
                Finger(0.87, 0.84, 0.87, 0.84, from: 0, to: 8),
            ])
        case "Middle Click":
            return PreviewMotion(duration: 1.4, fingers: [
                Finger(0.75, 0.75, 0.75, 0.75, from: 0.5, to: 0.8, pressed: true),
                Finger(0.5, 0.75, 0.5, 0.75, from: 0.5, to: 0.8, pressed: true),
            ])
        case "Two-Fix One-Slide-Up":
            return PreviewMotion(duration: 2, fingers: [
                Finger(0.5, 0.75, 0.5, 0.75, from: 0, to: 8),
                Finger(0.75, 0.75, 0.75, 0.75, from: 0, to: 8),
                Finger(0.25, 0.72, 0.25, 0.78, from: 1, to: 1.5, appear: 0.92, disappear: 1.7),
            ])
        case "Two-Fix One-Slide-Down":
            return PreviewMotion(duration: 2, fingers: [
                Finger(0.5, 0.75, 0.5, 0.75, from: 0, to: 8),
                Finger(0.75, 0.75, 0.75, 0.75, from: 0, to: 8),
                Finger(0.25, 0.78, 0.25, 0.72, from: 1, to: 1.5, appear: 0.92, disappear: 1.7),
            ])
        case "Two-Fix One-Slide-Left":
            return PreviewMotion(duration: 2, fingers: [
                Finger(0.5, 0.75, 0.5, 0.75, from: 0, to: 8),
                Finger(0.75, 0.75, 0.75, 0.75, from: 0, to: 8),
                Finger(0.25, 0.75, 0.17, 0.75, from: 1, to: 1.5, appear: 0.92, disappear: 1.7),
            ])
        case "Two-Fix One-Slide-Right":
            return PreviewMotion(duration: 2, fingers: [
                Finger(0.5, 0.75, 0.5, 0.75, from: 0, to: 8),
                Finger(0.75, 0.75, 0.75, 0.75, from: 0, to: 8),
                Finger(0.17, 0.75, 0.25, 0.75, from: 1, to: 1.5, appear: 0.92, disappear: 1.7),
            ])
        case "Thumb":
            return PreviewMotion(duration: 1.4, fingers: [
                Finger(0.15, 0.55, 0.15, 0.55, from: 0, to: 2),
            ])
        default: return nil
        }
    }

    static func recognition(_ name: String) -> [Curve] {
        switch name {
        case "A":
            return [
                Curve(0.13, 0.01, 0.13, 0.01, 0.5, 1, 0.52, 1),
                Curve(0.52, 1, 0.52, 1, 0.87, 0, 0.87, 0),
            ]
        case "B":
            return [
                Curve(0.23, 0.01, 0.23, 0.01, 0.24, 0.99, 0.23, 1),
                Curve(0.23, 1, 0.97, 1, 0.73, 0.52, 0.38, 0.51),
                Curve(0.38, 0.51, 1.17, 0.49, 0.74, 0, 0.37, 0.01),
            ]
        case "C":
            return [
                Curve(0.85, 0.9, -0.13, 1.41, -0.11, -0.41, 0.83, 0.1),
            ]
        case "D":
            return [
                Curve(0.16, 0, 0.16, 0, 0.16, 0.99, 0.17, 0.99),
                Curve(0.17, 0.99, 1.06, 0.98, 1.15, 0, 0.3, 0),
            ]
        case "E":
            return [
                Curve(0.73, 0.98, 0.07, 1.1, 0.11, 0.49, 0.63, 0.5),
                Curve(0.63, 0.5, 0.04, 0.5, 0.11, -0.15, 0.71, 0.04),
            ]
        case "F":
            return [
                Curve(0.82, 1, 0.82, 1, 0.21, 1, 0.21, 1),
                Curve(0.21, 1, 0.21, 1, 0.21, -0.01, 0.21, -0.01),
            ]
        case "G":
            return [
                Curve(0.81, 0.86, 0.51, 1.15, 0.09, 0.91, 0.1, 0.45),
                Curve(0.1, 0.45, 0.09, -0.08, 0.87, -0.18, 0.87, 0.45),
                Curve(0.87, 0.45, 0.87, 0.44, 0.4, 0.45, 0.4, 0.45),
            ]
        case "H":
            return [
                Curve(0.19, 0.99, 0.19, 0.99, 0.19, 0, 0.19, 0),
                Curve(0.19, 0, 0.22, 0.79, 0.83, 0.65, 0.82, 0),
            ]
        case "J":
            return [
                Curve(0.68, 0.99, 0.67, 0.99, 0.67, 0.33, 0.67, 0.33),
                Curve(0.67, 0.33, 0.66, -0.22, 0.31, 0.08, 0.26, 0.28),
            ]
        case "K":
            return [
                Curve(0.82, 1, 0.82, 1, 0.17, 0, 0.17, 0),
                Curve(0.17, 0, 0.17, 0, 0.17, 1, 0.17, 1),
                Curve(0.17, 1, 0.17, 1, 0.86, 0.01, 0.86, 0.01),
            ]
        case "L":
            return [
                Curve(0.2, 0.99, 0.2, 0.99, 0.2, 0, 0.2, 0),
                Curve(0.2, 0, 0.2, 0, 0.83, 0, 0.83, 0),
            ]
        case "M":
            return [
                Curve(0.01, 0.01, 0.01, 0.01, 0.01, 0.99, 0.01, 0.99),
                Curve(0.01, 0.99, 0.01, 0.99, 0.51, 0, 0.51, 0),
                Curve(0.51, 0, 0.51, 0, 0.99, 1, 0.99, 1),
                Curve(0.99, 1, 0.99, 1, 0.99, 0, 0.99, 0),
            ]
        case "N":
            return [
                Curve(0.16, 0.01, 0.16, 0.01, 0.17, 1, 0.17, 1),
                Curve(0.17, 1, 0.17, 1, 0.84, 0.02, 0.84, 0.02),
                Curve(0.84, 0.02, 0.84, 0.02, 0.84, 1, 0.84, 1),
            ]
        case "O":
            return [
                Curve(0.44, 0.99, -0.08, 0.95, -0.01, 0.02, 0.5, 0.01),
                Curve(0.5, 0.01, 1.01, 0.03, 1.09, 0.99, 0.58, 0.99),
            ]
        case "P":
            return [
                Curve(0.24, 0.01, 0.24, 0.01, 0.24, 0.99, 0.24, 0.99),
                Curve(0.24, 0.99, 1.12, 1, 0.81, 0.49, 0.37, 0.48),
            ]
        case "Q":
            return [
                Curve(0.41, 0.99, -0.01, 0.98, 0, 0.01, 0.5, 0.02),
                Curve(0.5, 0.02, 0.99, 0.02, 1.03, 0.97, 0.58, 0.99),
                Curve(0.58, 0.99, 0.43, 0.98, 0.75, 0.1, 0.83, 0.06),
            ]
        case "R":
            return [
                Curve(0.25, 0, 0.25, 0, 0.24, 1, 0.25, 1),
                Curve(0.25, 1, 0.98, 1, 0.93, 0.47, 0.38, 0.49),
                Curve(0.38, 0.49, 0.38, 0.48, 0.8, 0.01, 0.8, 0.01),
            ]
        case "S":
            return [
                Curve(0.74, 0.92, 0.26, 1.2, -0.01, 0.57, 0.47, 0.51),
                Curve(0.47, 0.51, 1.05, 0.45, 0.74, -0.3, 0.21, 0.16),
            ]
        case "T":
            return [
                Curve(0.17, 1, 0.17, 1, 0.81, 0.99, 0.81, 0.99),
                Curve(0.81, 0.99, 0.81, 0.99, 0.81, 0, 0.81, 0),
            ]
        case "U":
            return [
                Curve(0.16, 1, 0.16, 1, 0.16, 0.4, 0.16, 0.41),
                Curve(0.16, 0.41, 0.16, -0.11, 0.83, -0.11, 0.83, 0.4),
                Curve(0.83, 0.4, 0.83, 0.39, 0.83, 1, 0.83, 1),
            ]
        case "V":
            return [
                Curve(0.14, 1, 0.14, 1, 0.52, 0.01, 0.53, 0.01),
                Curve(0.53, 0.01, 0.52, 0, 0.85, 1, 0.85, 1),
            ]
        case "W":
            return [
                Curve(0.01, 0.99, 0.01, 0.99, 0.22, 0, 0.22, 0),
                Curve(0.22, 0, 0.22, 0, 0.49, 1, 0.49, 1),
                Curve(0.49, 1, 0.49, 1, 0.77, 0, 0.77, 0),
                Curve(0.77, 0, 0.77, 0, 0.99, 1, 0.99, 1),
            ]
        case "X":
            return [
                Curve(0.13, 0.01, 0.13, 0.01, 0.85, 1, 0.85, 1),
                Curve(0.85, 1, 0.85, 1, 0.13, 1, 0.13, 1),
                Curve(0.13, 1, 0.13, 1, 0.84, 0.01, 0.84, 0.01),
            ]
        case "Y":
            return [
                Curve(0.16, 1, 0.18, 0.34, 0.8, 0.33, 0.85, 1),
                Curve(0.85, 1, 0.85, 1, 0.78, 0.01, 0.33, 0.02),
            ]
        case "Z":
            return [
                Curve(0.15, 0.99, 0.15, 0.99, 0.86, 0.99, 0.86, 0.99),
                Curve(0.86, 0.99, 0.86, 0.99, 0.16, 0.01, 0.16, 0.01),
                Curve(0.16, 0.01, 0.16, 0.01, 0.83, 0.01, 0.83, 0.01),
            ]
        case "Up":
            return [
                Curve(0.5, 0.2, 0.5, 0.2, 0.5, 0.83, 0.5, 0.83),
            ]
        case "Down":
            return [
                Curve(0.5, 0.83, 0.5, 0.83, 0.5, 0.2, 0.5, 0.2),
            ]
        case "Left":
            return [
                Curve(0.83, 0.5, 0.83, 0.5, 0.2, 0.5, 0.2, 0.5),
            ]
        case "Right":
            return [
                Curve(0.2, 0.5, 0.2, 0.5, 0.83, 0.5, 0.83, 0.5),
            ]
        case "Left-Right":
            return [
                Curve(0.83, 0.5, 0.83, 0.5, 0.2, 0.5, 0.2, 0.5),
                Curve(0.2, 0.5, 0.2, 0.5, 0.83, 0.5, 0.83, 0.5),
            ]
        case "Right-Left":
            return [
                Curve(0.2, 0.5, 0.2, 0.5, 0.83, 0.5, 0.83, 0.5),
                Curve(0.83, 0.5, 0.83, 0.5, 0.2, 0.5, 0.2, 0.5),
            ]
        case "Up-Left":
            return [
                Curve(0.81, 0, 0.81, 0, 0.81, 0.99, 0.81, 0.99),
                Curve(0.81, 0.99, 0.81, 0.99, 0.17, 1, 0.17, 1),
            ]
        case "Up-Right":
            return [
                Curve(0.21, -0.01, 0.21, -0.01, 0.21, 1, 0.21, 1),
                Curve(0.21, 1, 0.21, 1, 0.82, 1, 0.82, 1),
            ]
        case "Left-Up":
            return [
                Curve(0.83, 0, 0.83, 0, 0.2, 0, 0.2, 0),
                Curve(0.2, 0, 0.2, 0, 0.2, 0.99, 0.2, 0.99),
            ]
        case "Right-Up":
            return [
                Curve(0.17, 0, 0.17, 0, 0.81, 0, 0.81, 0),
                Curve(0.81, 0, 0.81, 0, 0.81, 0.99, 0.81, 0.99),
            ]
        case "/ Up":
            return [
                Curve(0.2, 0.2, 0.2, 0.2, 0.7, 0.7, 0.7, 0.7),
            ]
        case "/ Down":
            return [
                Curve(0.7, 0.7, 0.7, 0.7, 0.2, 0.2, 0.2, 0.2),
            ]
        case "\\ Up":
            return [
                Curve(0.7, 0.2, 0.7, 0.2, 0.2, 0.7, 0.2, 0.7),
            ]
        case "\\ Down":
            return [
                Curve(0.2, 0.7, 0.2, 0.7, 0.7, 0.2, 0.7, 0.2),
            ]
        default: return []
        }
    }
}
