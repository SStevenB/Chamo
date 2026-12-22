import Foundation
import CoreGraphics

/// Finds the loop in a freehand mouse path. The path may start anywhere (the pointer first has to travel to the thing
/// you circle), so only the part that closes on itself counts. Coordinates are points.
public struct Lasso {
    public private(set) var points: [CGPoint] = []
    static let minSize = CGSize(width: 40, height: 18)   // smaller loops are just a wobble of the hand
    static let minArea: CGFloat = 1200
    static let closeEnough: CGFloat = 14                 // a big loop also counts when its ends almost meet

    public init() {}

    /// Adds a mouse position. Returns the circled area as soon as the path closes a loop.
    public mutating func add(_ p: CGPoint) -> CGRect? {
        guard let last = points.last else { points = [p]; return nil }
        guard hypot(p.x - last.x, p.y - last.y) >= 2 else { return nil }
        points.append(p)
        let n = points.count
        guard n > 3 else { return nil }
        // Oldest first, so the biggest loop wins.
        for j in 0..<(n - 3) {
            if let x = Self.crossing(points[j], points[j + 1], last, p), let r = Self.area([x] + points[(j + 1)..<(n - 1)]) { return r }
        }
        for j in 0..<(n - 3) where hypot(points[j].x - p.x, points[j].y - p.y) <= Self.closeEnough {
            if let r = Self.area(Array(points[j...])), min(r.width, r.height) > 4 * Self.closeEnough { return r }
        }
        return nil
    }

    /// Everything the path went around, for when you finish by hand without closing the loop.
    public var bounds: CGRect? {
        let r = Self.box(points)
        return r.width >= Self.minSize.width && r.height >= Self.minSize.height ? r : nil
    }

    private static func area(_ loop: [CGPoint]) -> CGRect? {
        let r = box(loop)
        guard r.width >= minSize.width, r.height >= minSize.height else { return nil }
        var twice: CGFloat = 0
        for i in loop.indices { let a = loop[i], b = loop[(i + 1) % loop.count]; twice += a.x * b.y - b.x * a.y }
        let inside = abs(twice) / 2
        return inside >= minArea && inside >= 0.35 * r.width * r.height ? r : nil    // a real loop, not a scribble
    }

    private static func box(_ p: [CGPoint]) -> CGRect {
        guard let f = p.first else { return .zero }
        return p.reduce(CGRect(origin: f, size: .zero)) { $0.union(CGRect(origin: $1, size: .zero)) }
    }

    private static func crossing(_ a: CGPoint, _ b: CGPoint, _ c: CGPoint, _ d: CGPoint) -> CGPoint? {
        let r = CGPoint(x: b.x - a.x, y: b.y - a.y), s = CGPoint(x: d.x - c.x, y: d.y - c.y)
        let k = r.x * s.y - r.y * s.x
        guard abs(k) > 1e-9 else { return nil }
        let t = ((c.x - a.x) * s.y - (c.y - a.y) * s.x) / k, u = ((c.x - a.x) * r.y - (c.y - a.y) * r.x) / k
        return (0...1).contains(t) && (0...1).contains(u) ? CGPoint(x: a.x + t * r.x, y: a.y + t * r.y) : nil
    }
}
