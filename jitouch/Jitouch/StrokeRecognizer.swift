//  Copyright 2021 Supasorn Suwajanakorn and Sukolsak Sakshuwong. All rights reserved.

import Foundation

/// One instance per input stream. Only the angle templates and score tables
/// are shared. The mouse tap and trackpad callback never mutate the same scores.
@objc(JTStrokeRecognizer)
final class StrokeRecognizer: NSObject {
    private struct Direction {
        let center: Float
        let span: Float
        let low: Float
        let high: Float
        let opposite: Float
        let oppositeSpan: Float

        init(_ degrees: Double, _ tolerance: Double) {
            center = Float(degrees * .pi / 180)
            span = Float(tolerance * .pi / 180)
            let lower = Double(center - span)
            let upper = Double(center + span)
            low = Float(lower < -.pi ? lower + 2 * .pi : lower)
            high = Float(upper > .pi ? upper - 2 * .pi : upper)
            opposite = Float(Double(center) + (center > 0 ? -Double.pi : Double.pi))
            oppositeSpan = Float(Double.pi - Double(span))
        }

        func contains(_ angle: Float) -> Bool {
            if low > high { return angle >= low || angle <= high }
            return angle >= low && angle <= high
        }
    }

    private struct Template {
        let name: String
        let directions: [Direction]

        init(_ name: String, _ steps: [(Double, Double)]) {
            self.name = name
            directions = steps.map(Direction.init)
        }
    }

    // Order breaks ties. Each pair is a direction and its tolerance in degrees.
    private static let templates = [
        Template("A", [(65, 20), (-65, 20)]),
        Template("B", [(90, 30), (-45, 50), (-135, 30), (-45, 30), (-135, 30)]),
        Template("C", [(-135, 30), (-45, 30), (0, 30)]),
        Template("D", [(90, 30), (-45, 20), (-135, 20)]),
        Template("E", [(-135, 30), (-45, 30), (-135, 30), (-45, 30)]),
        Template("F", [(-180, 20), (-90, 20)]),
        Template("G", [(-135, 30), (-45, 30), (45, 30), (180, 30)]),
        Template("H", [(-90, 20), (90, 30), (0, 60), (-90, 30)]),
        Template("Down", [(-90, 20)]),
        Template("Up", [(90, 20)]),
        Template("Y", [(-60, 30), (60, 20), (-120, 30)]),
        Template("J", [(-90, 20), (170, 30)]),
        Template("K", [(-135, 30), (90, 30), (-45, 30)]),
        Template("L", [(-90, 20), (0, 20)]),
        Template("M", [(60, 30), (-60, 30), (60, 30), (-60, 30)]),
        Template("N", [(90, 20), (-60, 30), (90, 20)]),
        Template("O", [(-135, 30), (-60, 30), (60, 30), (135, 30)]),
        Template("P", [(90, 30), (-45, 20), (-135, 20)]),
        Template("Q", [(-135, 30), (-60, 30), (60, 30), (110, 30), (-60, 20)]),
        Template("R", [(90, 20), (-45, 30), (-135, 30), (-45, 30)]),
        Template("S", [(-135, 30), (-45, 30), (-135, 30), (180, 50)]),
        Template("T", [(0, 20), (-90, 20)]),
        Template("U", [(-90, 20), (0, 20), (90, 20)]),
        Template("V", [(-60, 30), (60, 20)]),
        Template("W", [(-60, 30), (60, 30), (-60, 30), (60, 30)]),
        Template("X", [(45, 30), (180, 20), (-45, 30)]),
        Template("Z", [(0, 20), (-135, 30), (0, 20)]),
        Template("Left", [(180, 35)]),
        Template("Right", [(0, 35)]),
        Template("Left-Right", [(180, 30), (0, 30)]),
        Template("Right-Left", [(0, 30), (180, 30)]),
        Template("/ Down", [(-120, 25)]),
        Template("/ Up", [(60, 25)]),
        Template("\\ Down", [(-60, 25)]),
        Template("\\ Up", [(120, 25)]),
        Template("Up-Left", [(90, 20), (180, 20)]),
        Template("Up-Right", [(90, 20), (0, 20)]),
        Template("Left-Up", [(180, 20), (90, 20)]),
        Template("Right-Up", [(0, 20), (90, 20)]),
    ]

    private struct Progress {
        var step = 0
        var score: Float = 0
    }

    private var progress = Array(repeating: Progress(), count: templates.count)

    private static func scoreTable(low: Float, high: Float) -> [Float] {
        let samples = (-100...100).map { index -> Float in
            let x = Double(index) / 100
            return Float(1 / sqrt(2 * Double.pi * 0.3 * 0.3) * exp(-x * x / (2 * 0.3 * 0.3)))
        }
        let minimum = samples[0], maximum = samples[100]
        return samples.map { ($0 - minimum) * (high - low) / (maximum - minimum) + low }
    }

    private static let rewards = scoreTable(low: 0.5, high: 1)
    private static let penalties = scoreTable(low: 0.1, high: 1.5)

    private static func score(_ table: [Float], angle: Float, center: Float, span: Float) -> Float {
        // Preserve the original single-precision interval and double-precision
        // binning at the wrap-around between -π and π.
        for turn in -1...1 {
            let input = Double(angle) + 2 * .pi * Double(turn)
            if input >= Double(center - span), input <= Double(center + span) {
                let bin = Int(100.0.addingProduct((input - Double(center)) / Double(span), 100))
                return table[min(200, max(0, bin))]
            }
        }
        return 0
    }

    @objc func reset() {
        for index in progress.indices { progress[index] = Progress() }
    }

    /// Returns false once every candidate falls below the cancellation threshold.
    @objc func advance(_ angle: Float) -> Bool {
        guard angle.isFinite else { return false }
        var highest = -Float.infinity
        for index in progress.indices {
            let directions = Self.templates[index].directions
            var candidate = progress[index]
            if candidate.step < directions.count, directions[candidate.step].contains(angle) {
                candidate.step += 1
            }
            let direction = directions[max(0, candidate.step - 1)]
            if candidate.step > 0 {
                candidate.score += Self.score(Self.rewards, angle: angle, center: direction.center, span: direction.span)
            }
            let penalty = Self.score(Self.penalties, angle: angle,
                                     center: direction.opposite, span: direction.oppositeSpan)
            candidate.score -= candidate.step == directions.count ? 2 * penalty : penalty
            highest = max(highest, candidate.score)
            progress[index] = candidate
        }
        return highest >= -5
    }

    @objc(resultWithDeltaY:width:height:)
    func result(deltaY: Float, width: Float, height: Float) -> String {
        let width = width == 0 ? 1e-8 : width
        let height = height == 0 ? 1e-8 : height
        let rise = Double(deltaY / height)
        var best = "?"
        var score = -Float.infinity
        for index in progress.indices {
            let template = Self.templates[index]
            let candidate = progress[index]
            guard candidate.step == template.directions.count, candidate.score > score else { continue }
            // Some symbols share directions. Use the stroke proportions and
            // vertical displacement to distinguish the completed candidates.
            switch template.name {
            case "H" where best == "B", "J" where best == "Y": continue
            case "D" where rise > 0.2, "P" where rise < 0.2: continue
            case "N" where rise < 0.3, "Y" where -rise < 0.5: continue
            case "O" where rise < -0.2, "G" where rise > -0.2: continue
            case "T", "F", "Left-Up", "Right-Up":
                if Double(height / width) < 0.2 { continue }
            case "L", "Up-Left", "Up-Right":
                if Double(width / height) < 0.2 { continue }
            default: break
            }
            best = template.name
            score = candidate.score
        }
        return score >= 0 ? best : "?"
    }
}
