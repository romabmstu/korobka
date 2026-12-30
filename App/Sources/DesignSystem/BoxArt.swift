import SwiftUI

/// The cardboard box from the icon. Its flaps swing open as files approach.
struct BoxArt: View {
    /// 0 is taped shut, 1 is wide open.
    var openness: Double

    var body: some View {
        ZStack {
            InsideShape()
                .fill(Theme.Kraft.inside)
                .opacity(openness > 0 ? 1 : 0)
            FlapShape(side: .back, openness: openness)
                .fill(Theme.Kraft.shade)
            FrontShape()
                .fill(
                    LinearGradient(colors: [Theme.Kraft.face, Theme.Kraft.shade], startPoint: .top, endPoint: .bottom))
            FlapShape(side: .left, openness: openness)
                .fill(Theme.Kraft.light)
            FlapShape(side: .right, openness: openness)
                .fill(
                    LinearGradient(
                        colors: [Theme.Kraft.light, Theme.Kraft.face], startPoint: .leading, endPoint: .trailing))
            TapeShape()
                .fill(Theme.Kraft.tape.opacity(0.9))
                .opacity(1 - min(1, openness * 3))
            LabelShape()
                .fill(Theme.Kraft.tape.opacity(0.85))
        }
        .aspectRatio(1.25, contentMode: .fit)
        .shadow(color: .black.opacity(0.16), radius: 14, y: 8)
        .animation(.spring(duration: 0.45, bounce: 0.35), value: openness)
        .accessibilityHidden(true)
    }
}

/// Coordinates of the box in a unit square; every shape scales from here.
private enum BoxGeometry {
    static let left = 0.16
    static let right = 0.84
    static let rim = 0.40
    static let bottom = 0.94
    static let backLeft = 0.24
    static let backRight = 0.76
    static let backRim = 0.27

    static func point(_ x: Double, _ y: Double, in rect: CGRect) -> CGPoint {
        CGPoint(x: rect.minX + x * rect.width, y: rect.minY + y * rect.height)
    }

    static func polygon(_ points: [(Double, Double)], in rect: CGRect) -> Path {
        Path { path in
            path.addLines(points.map { point($0.0, $0.1, in: rect) })
            path.closeSubpath()
        }
    }
}

private struct FrontShape: Shape {
    func path(in rect: CGRect) -> Path {
        let top = BoxGeometry.point(BoxGeometry.left, BoxGeometry.rim, in: rect)
        let bottom = BoxGeometry.point(BoxGeometry.right, BoxGeometry.bottom, in: rect)
        let radius = rect.width * 0.035
        return Path(
            roundedRect: CGRect(x: top.x, y: top.y, width: bottom.x - top.x, height: bottom.y - top.y),
            cornerRadii: RectangleCornerRadii(bottomLeading: radius, bottomTrailing: radius),
            style: .continuous)
    }
}

private struct InsideShape: Shape {
    func path(in rect: CGRect) -> Path {
        BoxGeometry.polygon(
            [
                (BoxGeometry.left, BoxGeometry.rim), (BoxGeometry.backLeft, BoxGeometry.backRim),
                (BoxGeometry.backRight, BoxGeometry.backRim), (BoxGeometry.right, BoxGeometry.rim),
            ], in: rect)
    }
}

private struct FlapShape: Shape {
    enum Side { case left, right, back }

    let side: Side
    var openness: Double

    var animatableData: Double {
        get { openness }
        set { openness = newValue }
    }

    func path(in rect: CGRect) -> Path {
        func mix(_ closed: Double, _ open: Double) -> Double { closed + (open - closed) * openness }
        let g = BoxGeometry.self
        switch side {
        case .left:
            // Hinged on the left edge, meets the other flap in the middle.
            return g.polygon(
                [
                    (g.left, g.rim), (g.backLeft, g.backRim),
                    (mix(0.5, 0.10), mix(g.backRim, 0.14)), (mix(0.5, 0.00), mix(g.rim, 0.27)),
                ], in: rect)
        case .right:
            return g.polygon(
                [
                    (g.right, g.rim), (g.backRight, g.backRim),
                    (mix(0.5, 0.90), mix(g.backRim, 0.14)), (mix(0.5, 1.00), mix(g.rim, 0.27)),
                ], in: rect)
        case .back:
            return g.polygon(
                [
                    (g.backLeft, g.backRim), (g.backRight, g.backRim),
                    (mix(g.backRight, 0.72), mix(g.backRim, 0.09)), (mix(g.backLeft, 0.28), mix(g.backRim, 0.09)),
                ], in: rect)
        }
    }
}

/// Tape over the seam, folded down the front.
private struct TapeShape: Shape {
    func path(in rect: CGRect) -> Path {
        let g = BoxGeometry.self
        var path = g.polygon([(0.455, g.rim), (0.464, g.backRim), (0.536, g.backRim), (0.545, g.rim)], in: rect)
        path.addPath(g.polygon([(0.455, g.rim), (0.545, g.rim), (0.545, 0.54), (0.455, 0.54)], in: rect))
        return path
    }
}

private struct LabelShape: Shape {
    func path(in rect: CGRect) -> Path {
        let corner = BoxGeometry.point(0.60, 0.74, in: rect)
        let size = CGSize(width: 0.17 * rect.width, height: 0.12 * rect.height)
        return Path(roundedRect: CGRect(origin: corner, size: size), cornerRadius: rect.width * 0.012)
    }
}
