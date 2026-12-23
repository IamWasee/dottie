//
//  DottieMarkFit.swift
//  leanring-buddy
//
//  Marks that land exactly (drawing plan PR 3, Wasee 23 Dec). A ring was
//  an ellipse drawn inside the target's box plus a few points, which cuts
//  the box's corners: around a word the ring crossed its first and last
//  letters, and the guide's hand-drawn ring then wobbled, tilted and
//  shrank at its end on top of that. Here a ring is sized so its edge
//  clears every corner by a margin, and a ring's points can be checked to
//  really go around the target. Foundation only, so it can be unit tested.
//

import CoreGraphics
import Foundation

enum DottieMarkFit {

    /// The half-widths of an ellipse whose edge passes through the
    /// target's corners pushed out by the margin, so the ring clears the
    /// whole target. The short side gets a little room and the long side
    /// stays close, the way a person rings a word.
    static func enclosingEllipseRadii(around target: CGRect, margin: CGFloat) -> CGSize {
        let halfWidth = max(target.width / 2 + margin, 1)
        let halfHeight = max(target.height / 2 + margin, 1)
        let shortHalf = min(halfWidth, halfHeight)
        let longHalf = max(halfWidth, halfHeight)
        // A thing about as wide as it's tall gets a round ring through its
        // pushed-out corners.
        if longHalf / shortHalf < 1.25 {
            return CGSize(width: halfWidth * CGFloat(2).squareRoot(), height: halfHeight * CGFloat(2).squareRoot())
        }
        // The short radius is set first; the long one is then just long
        // enough for the corner to sit on the edge.
        let shortRadius = max(shortHalf + 8, shortHalf * 1.45)
        let shortShare = shortHalf / shortRadius
        let longRadius = longHalf / (1 - shortShare * shortShare).squareRoot()
        return halfWidth >= halfHeight
            ? CGSize(width: longRadius, height: shortRadius)
            : CGSize(width: shortRadius, height: longRadius)
    }

    /// The box the enclosing ellipse is drawn in.
    static func enclosingEllipseRect(around target: CGRect, margin: CGFloat) -> CGRect {
        let radii = enclosingEllipseRadii(around: target, margin: margin)
        return CGRect(x: target.midX - radii.width, y: target.midY - radii.height, width: radii.width * 2, height: radii.height * 2)
    }

    /// Whether a ring drawn through these points goes around the whole
    /// target with at least the margin to spare: every corner of the
    /// target pushed out by the margin is inside it. Counts turns, so a
    /// ring that overlaps itself at its end still counts as one ring.
    static func ringEncloses(_ ringPoints: [CGPoint], target: CGRect, margin: CGFloat) -> Bool {
        guard ringPoints.count >= 3 else { return false }
        let outer = target.insetBy(dx: -margin, dy: -margin)
        let checkedPoints = [
            CGPoint(x: outer.minX, y: outer.minY), CGPoint(x: outer.maxX, y: outer.minY),
            CGPoint(x: outer.maxX, y: outer.maxY), CGPoint(x: outer.minX, y: outer.maxY),
            CGPoint(x: outer.midX, y: outer.minY), CGPoint(x: outer.midX, y: outer.maxY),
            CGPoint(x: outer.minX, y: outer.midY), CGPoint(x: outer.maxX, y: outer.midY)
        ]
        return checkedPoints.allSatisfy { windingNumber(of: $0, around: ringPoints) != 0 }
    }

    /// How many times the closed path through the points winds around
    /// the point (0 when it's outside).
    static func windingNumber(of point: CGPoint, around polygon: [CGPoint]) -> Int {
        var winding = 0
        for index in polygon.indices {
            let start = polygon[index]
            let end = polygon[(index + 1) % polygon.count]
            let side = (end.x - start.x) * (point.y - start.y) - (point.x - start.x) * (end.y - start.y)
            if start.y <= point.y {
                if end.y > point.y, side > 0 { winding += 1 }
            } else if end.y <= point.y, side < 0 {
                winding -= 1
            }
        }
        return winding
    }

    /// How far an arrow's tip is from the target's edge (0 on it,
    /// negative inside it).
    static func distanceFromEdge(of target: CGRect, to tip: CGPoint) -> CGFloat {
        let outsideX = max(target.minX - tip.x, 0, tip.x - target.maxX)
        let outsideY = max(target.minY - tip.y, 0, tip.y - target.maxY)
        if outsideX == 0, outsideY == 0 {
            return -min(tip.x - target.minX, target.maxX - tip.x, tip.y - target.minY, target.maxY - tip.y)
        }
        return hypot(outsideX, outsideY)
    }

    /// A short line from a label moved away from its mark back to where
    /// it was meant to sit, so it still reads as that mark's label: from
    /// the label's edge nearest the spot to just short of the spot.
    static func leaderLine(fromLabel labelRect: CGRect, toSpot spot: CGPoint, gap: CGFloat = 4) -> (start: CGPoint, end: CGPoint)? {
        let labelCenter = CGPoint(x: labelRect.midX, y: labelRect.midY)
        let start = edgePoint(of: labelRect, toward: spot, gap: gap)
        let length = hypot(spot.x - start.x, spot.y - start.y)
        guard length > gap * 3, !labelRect.contains(spot) else { return nil }
        let direction = CGVector(dx: (spot.x - labelCenter.x), dy: (spot.y - labelCenter.y))
        let directionLength = max(hypot(direction.dx, direction.dy), 1)
        let end = CGPoint(x: spot.x - direction.dx / directionLength * gap, y: spot.y - direction.dy / directionLength * gap)
        return (start: start, end: end)
    }

    /// Where the line from the rect's middle toward the point leaves the
    /// rect, plus a gap.
    static func edgePoint(of rect: CGRect, toward point: CGPoint, gap: CGFloat) -> CGPoint {
        let center = CGPoint(x: rect.midX, y: rect.midY)
        let directionLength = hypot(point.x - center.x, point.y - center.y)
        guard directionLength > 0 else { return center }
        let directionX = (point.x - center.x) / directionLength
        let directionY = (point.y - center.y) / directionLength
        let reachX = directionX == 0 ? CGFloat.greatestFiniteMagnitude : (rect.width / 2) / abs(directionX)
        let reachY = directionY == 0 ? CGFloat.greatestFiniteMagnitude : (rect.height / 2) / abs(directionY)
        let reach = min(reachX, reachY) + gap
        return CGPoint(x: center.x + directionX * reach, y: center.y + directionY * reach)
    }
}
